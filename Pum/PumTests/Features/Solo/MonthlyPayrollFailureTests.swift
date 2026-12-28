// #519 · REQ-071 — 데이터 없음 · 계산 실패 · 조회 실패 · 정상 0원은 서로 다르다
import Foundation
import Testing
@testable import Pum

private struct ReadFailure: Error {}

/// 켜 둔 동안 근무 조회가 실패하는 저장소
private final class FlakyWorkDays: WorkDayRepository {
    let base: SwiftDataWorkDayRepository
    var fails = true
    init(_ base: SwiftDataWorkDayRepository) { self.base = base }

    func inTransaction<T>(_ work: () throws -> T) throws -> T { try base.inTransaction(work) }
    func days(of employee: Employee, year: Int, month: Int) throws -> [WorkDay] {
        if fails { throw ReadFailure() }
        return try base.days(of: employee, year: year, month: month)
    }
    func days(in workplace: Workplace, year: Int, month: Int) throws -> [WorkDay] {
        try base.days(in: workplace, year: year, month: month)
    }
    func day(of employee: Employee, on dayKey: Int) throws -> WorkDay? { try base.day(of: employee, on: dayKey) }
    func save(_ edit: WorkDayEdit, for employee: Employee, on dayKey: Int, at date: Date) throws -> WorkDay {
        try base.save(edit, for: employee, on: dayKey, at: date)
    }
    func markAbsent(_ employee: Employee, on dayKey: Int, reason: String, at date: Date) throws -> WorkDay {
        try base.markAbsent(employee, on: dayKey, reason: reason, at: date)
    }
    func fillScheduled(for employee: Employee, year: Int, month: Int) throws -> Int {
        try base.fillScheduled(for: employee, year: year, month: month)
    }
    func delete(_ day: WorkDay) throws { try base.delete(day) }
}

/// 마감 여부 조회가 실패하는 저장소
private final class FailingFind: PayrollRepository {
    let base: SwiftDataPayrollRepository
    init(_ base: SwiftDataPayrollRepository) { self.base = base }

    func inTransaction<T>(_ work: () throws -> T) throws -> T { try base.inTransaction(work) }
    func month(of workplace: Workplace, year: Int, month: Int) throws -> PayrollMonth {
        try base.month(of: workplace, year: year, month: month)
    }
    func findMonth(of workplace: Workplace, year: Int, month: Int) throws -> PayrollMonth? { throw ReadFailure() }
    func close(_ payrollMonth: PayrollMonth, at date: Date) throws { try base.close(payrollMonth, at: date) }
    func savePayslip(_ draft: PayslipDraft, for employee: Employee, in payrollMonth: PayrollMonth, at date: Date) throws -> Payslip {
        try base.savePayslip(draft, for: employee, in: payrollMonth, at: date)
    }
    func payslips(in payrollMonth: PayrollMonth) throws -> [Payslip] { try base.payslips(in: payrollMonth) }
}

@MainActor
struct MonthlyPayrollFailureTests {
    private func openPays(_ month: MonthPayroll) -> [EmployeePayroll]? {
        if case .open(let pays) = month { pays } else { nil }
    }

    @Test func 근로조건이_없는_재직자를_빼고_확정하지_않는다() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        try store.employees.create(in: workplace, name: "이두리", phone: nil, birthDayKey: nil,
                                   hireDayKey: 20260101, colorIndex: 1, memo: "")
        let useCase = MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays, payroll: store.payroll)

        #expect(throws: MonthlyPayrollUseCase.Failure.missingTerms) { try useCase.current(workplace, year: 2026, month: 9) }
        #expect(throws: MonthlyPayrollUseCase.Failure.missingTerms) { try useCase.close(workplace, year: 2026, month: 9) }
        #expect(try store.count(Payslip.self) == 0)
        #expect(try store.payroll.findMonth(of: workplace, year: 2026, month: 9)?.isClosed != true)
    }

    @Test func 근무_조회에_실패하면_던지고_다시_하면_읽는다() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        try store.workDays.fillScheduled(for: try #require(workplace.employees?.first), year: 2026, month: 9)
        let days = FlakyWorkDays(store.workDays)
        let useCase = MonthlyPayrollUseCase(employees: store.employees, workDays: days, payroll: store.payroll)

        #expect(throws: ReadFailure.self) { try useCase.current(workplace, year: 2026, month: 9) }
        #expect(throws: ReadFailure.self) { try useCase.close(workplace, year: 2026, month: 9) }
        #expect(try store.count(Payslip.self) == 0)

        days.fails = false
        let pay = try #require(openPays(try useCase.current(workplace, year: 2026, month: 9))?.first)
        #expect(pay.result.workDays == 22)
    }

    @Test func 마감_여부를_모르면_마감_전으로_보지_않는다() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        let useCase = MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays,
                                            payroll: FailingFind(store.payroll))
        #expect(throws: ReadFailure.self) { try useCase.current(workplace, year: 2026, month: 9) }
    }

    @Test func 직원_없음과_정상_0원은_오류가_아니다() throws {
        let store = try DataTestStore()
        let empty = try store.workplaces.create(name: "빈 카페", isFiveOrMore: false, deduction: .none, payday: 10)
        let useCase = MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays, payroll: store.payroll)
        #expect(openPays(try useCase.current(empty, year: 2026, month: 9))?.isEmpty == true)

        let (workplace, employee) = try store.makeEmployee()
        for day in SeoulDayKey.keys(year: 2026, month: 9) where (1...5).contains(SeoulDayKey.weekday(day)) {
            try store.workDays.markAbsent(employee, on: day, reason: "", at: .now)
        }
        #expect(openPays(try useCase.current(workplace, year: 2026, month: 9))?.map(\.result.netPay) == [0])
    }
}
