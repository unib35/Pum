// #501 — 한 업무 단위(직원 등록 · 근무 마감 · 새 시급 저장)는 모두 성공했을 때만 저장한다
import Foundation
import SwiftData
import Testing
@testable import Pum

private struct Boom: Error {}

/// 정해진 쓰기에서 실패하는 직원 저장소 — 나머지는 SwiftData 저장소에 맡긴다
private final class FailingEmployees: EmployeeRepository {
    let base: SwiftDataEmployeeRepository
    var failsOnPhoto = false
    /// 이 횟수만큼 근로조건을 더한 다음부터 실패
    var termsBeforeFailure = Int.max
    private var termsAdded = 0

    init(_ base: SwiftDataEmployeeRepository) { self.base = base }

    func inTransaction<T>(_ work: () throws -> T) throws -> T { try base.inTransaction(work) }
    func create(in workplace: Workplace, name: String, phone: String?, birthDayKey: Int?,
                hireDayKey: Int, colorIndex: Int, memo: String) throws -> Employee {
        try base.create(in: workplace, name: name, phone: phone, birthDayKey: birthDayKey,
                        hireDayKey: hireDayKey, colorIndex: colorIndex, memo: memo)
    }
    func list(in workplace: Workplace, includeLeft: Bool) throws -> [Employee] {
        try base.list(in: workplace, includeLeft: includeLeft)
    }
    func update(_ employee: Employee, _ change: (Employee) -> Void) throws { try base.update(employee, change) }
    func delete(_ employee: Employee) throws { try base.delete(employee) }
    func addTerms(_ terms: WorkTerms, to employee: Employee) throws -> WorkTerms {
        guard termsAdded < termsBeforeFailure else { throw Boom() }
        termsAdded += 1
        return try base.addTerms(terms, to: employee)
    }
    func termsHistory(of employee: Employee) throws -> [WorkTerms] { try base.termsHistory(of: employee) }
    func addContractPhoto(_ imageData: Data, to employee: Employee) throws -> ContractPhoto {
        if failsOnPhoto { throw Boom() }
        return try base.addContractPhoto(imageData, to: employee)
    }
    func deleteContractPhoto(_ photo: ContractPhoto) throws { try base.deleteContractPhoto(photo) }
}

/// 마감 표시에서 실패하는 급여 저장소
private final class FailingClose: PayrollRepository {
    let base: SwiftDataPayrollRepository
    init(_ base: SwiftDataPayrollRepository) { self.base = base }

    func inTransaction<T>(_ work: () throws -> T) throws -> T { try base.inTransaction(work) }
    func month(of workplace: Workplace, year: Int, month: Int) throws -> PayrollMonth {
        try base.month(of: workplace, year: year, month: month)
    }
    func findMonth(of workplace: Workplace, year: Int, month: Int) throws -> PayrollMonth? {
        try base.findMonth(of: workplace, year: year, month: month)
    }
    func close(_ payrollMonth: PayrollMonth, at date: Date) throws { throw Boom() }
    func savePayslip(_ draft: PayslipDraft, for employee: Employee, in payrollMonth: PayrollMonth,
                     at date: Date) throws -> Payslip {
        try base.savePayslip(draft, for: employee, in: payrollMonth, at: date)
    }
    func payslips(in payrollMonth: PayrollMonth) throws -> [Payslip] { try base.payslips(in: payrollMonth) }
}

@MainActor
struct UnitOfWorkTests {
    private let registration = EmployeeRegistration(
        name: "김하나", phone: nil, hireDayKey: 20261001, wageType: .hourly, amount: 10_320,
        weekdays: [1, 2, 3, 4, 5], startMinute: 540, endMinute: 1080, breakMinutes: 60, contractPhotos: [Data([1])])

    @Test func 직원_등록이_중간에_실패하면_아무것도_남지_않고_다시_해도_한_명() throws {
        let store = try DataTestStore()
        let workplace = try store.workplaces.create(name: "품카페", isFiveOrMore: false, deduction: .none, payday: 10)
        let failing = FailingEmployees(store.employees)
        failing.failsOnPhoto = true

        #expect(throws: Boom.self) {
            try RegisterEmployeeUseCase(employees: failing, workDays: store.workDays, today: { 20261019 })
                .execute(registration, in: workplace)
        }
        #expect(try store.count(Employee.self) == 0)
        #expect(try store.count(WorkTerms.self) == 0)
        #expect(try store.count(WorkDay.self) == 0)
        #expect(workplace.employees?.count == 0)
        #expect(store.context.insertedModelsArray.count == 0)

        try RegisterEmployeeUseCase(employees: store.employees, workDays: store.workDays, today: { 20261019 })
            .execute(registration, in: workplace)
        let count = try store.count(Employee.self)
        #expect(count == 1)
        #expect(try store.count(ContractPhoto.self) == 1)
    }

    @Test func 근무_마감이_중간에_실패하면_명세서도_마감도_없다() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        let useCase = MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays,
                                            payroll: FailingClose(store.payroll))

        #expect(throws: Boom.self) { try useCase.close(workplace, year: 2026, month: 9) }
        #expect(try store.count(Payslip.self) == 0)
        #expect(try store.payroll.findMonth(of: workplace, year: 2026, month: 9)?.isClosed != true)
    }

    @Test func 다시_마감하다_실패하면_예전_명세서가_그대로_남는다() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        try MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays, payroll: store.payroll)
            .close(workplace, year: 2026, month: 9)
        let payrollMonth = try #require(try store.payroll.findMonth(of: workplace, year: 2026, month: 9))
        let original = try #require(payrollMonth.payslips?.first).persistentModelID

        #expect(throws: Boom.self) {
            try MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays,
                                      payroll: FailingClose(store.payroll))
                .close(workplace, year: 2026, month: 9)
        }
        #expect(try store.count(Payslip.self) == 1)
        #expect(payrollMonth.payslips?.map(\.persistentModelID) == [original])
    }

    @Test func 새_시급_저장이_중간에_실패하면_아무도_바뀌지_않는다() throws {
        let store = try DataTestStore()
        let (workplace, first) = try store.makeEmployee(name: "김하나")
        let second = try store.employees.create(in: workplace, name: "이두리", phone: nil, birthDayKey: nil,
                                                hireDayKey: 20260101, colorIndex: 1, memo: "")
        try store.employees.addTerms(WorkTerms(effectiveFromDayKey: 20260101, wageType: .hourly, amount: 10_320,
                                               workWeekdays: [6, 7], startMinute: 600, endMinute: 1200,
                                               breakMinutes: 60), to: second)
        let failing = FailingEmployees(store.employees)
        failing.termsBeforeFailure = 1
        let amounts = ["\(first.persistentModelID)": 10_700, "\(second.persistentModelID)": 10_700]

        #expect(throws: Boom.self) {
            try WageYearTransitionUseCase(employees: failing, workDays: store.workDays, payroll: store.payroll)
                .apply(workplace, amounts: amounts, year: 2027)
        }
        #expect(try store.count(WorkTerms.self) == 2)
        #expect(first.terms?.count == 1)
        #expect(first.terms(on: 20270101)?.amount == 10_320)
    }

    @Test func 묶음_밖의_쓰기는_바로_저장된다() throws {
        let store = try DataTestStore()
        let (_, employee) = try store.makeEmployee()
        #expect(!store.context.hasChanges)
        try store.workDays.fillScheduled(for: employee, year: 2026, month: 10)
        #expect(!store.context.hasChanges)
    }
}
