// REQ-070 · REQ-107 · UI-IOS-1u · UI-IOS-20g — 마감하면 안 되는 달을 막는다
import Foundation
import SwiftData
import Testing
@testable import Pum

@MainActor
struct PayrollCloseGuardTests {
    private func close(_ store: DataTestStore, _ workplace: Workplace, year: Int = 2026, month: Int = 9) throws {
        try MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays, payroll: store.payroll)
            .close(workplace, year: year, month: month)
    }

    // MARK: 급여 대상 직원이 없는 달(#517)

    @Test func 직원이_없으면_마감하지_않는다() throws {
        let store = try DataTestStore()
        let workplace = try store.workplaces.create(name: "품카페", isFiveOrMore: false, deduction: .none, payday: 10)
        #expect(throws: MonthlyPayrollUseCase.Failure.noEmployees) { try close(store, workplace) }
        #expect(try store.payroll.findMonth(of: workplace, year: 2026, month: 9) == nil)
    }

    @Test func 그_달_재직자가_없으면_마감하지_않는다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee(hireDayKey: 20261001)
        #expect(throws: MonthlyPayrollUseCase.Failure.noneEmployed) { try close(store, workplace, month: 9) } // 입사 전
        try store.employees.update(employee) { $0.leaveDayKey = 20261031 }
        #expect(throws: MonthlyPayrollUseCase.Failure.noneEmployed) { try close(store, workplace, month: 11) } // 퇴사 뒤
        #expect(try store.count(PayrollMonth.self) == 0)
    }

    @Test func 하루만_재직한_달은_마감할_수_있다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee(hireDayKey: 20260930)
        try store.employees.update(employee) { $0.leaveDayKey = 20261001 }
        try close(store, workplace, month: 9)
        try close(store, workplace, month: 10)
        #expect(try store.count(Payslip.self) == 2)
    }

    @Test func 재직자가_있으면_지급액이_0원이어도_마감한다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        for day in SeoulDayKey.keys(year: 2026, month: 9) where (1...5).contains(SeoulDayKey.weekday(day)) {
            try store.workDays.markAbsent(employee, on: day, reason: "", at: .now)
        }
        try close(store, workplace)
        let slip = try #require(try store.payroll.findMonth(of: workplace, year: 2026, month: 9)?.payslips?.first)
        #expect(slip.netPay == 0)
    }

    // MARK: 이미 마감한 달(#518)

    @Test func 연달아_두_번_마감하면_두_번째는_거부한다() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        try close(store, workplace)
        let month = try #require(try store.payroll.findMonth(of: workplace, year: 2026, month: 9))
        let closedAt = month.closedAt, slips = month.payslips?.map(\.persistentModelID)

        #expect(throws: MonthlyPayrollUseCase.Failure.alreadyClosed) { try close(store, workplace) }
        #expect(month.closedAt == closedAt)
        #expect(month.payslips?.map(\.persistentModelID) == slips)
        try close(store, workplace, month: 10) // 다른 달은 그대로 마감할 수 있다
    }

    /// 외부 검토 재현: 1월을 옛 시급으로 확정한 뒤 새해 시급을 저장하고 다시 마감하면 명세서가 79,040원 늘던 일
    @Test func 새해_시급을_저장한_뒤_다시_마감해도_확정_명세서는_그대로() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try close(store, workplace, year: 2027, month: 1)
        let month = try #require(try store.payroll.findMonth(of: workplace, year: 2027, month: 1))
        #expect(month.payslips?.map(\.grossPay) == [2_146_560])

        try store.employees.addTerms(WorkTerms(effectiveFromDayKey: 20270101, wageType: .hourly, amount: 10_700,
                                               workWeekdays: [1, 2, 3, 4, 5], startMinute: 540, endMinute: 1080,
                                               breakMinutes: 60), to: employee)
        let recalculated = try MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays, payroll: store.payroll)
            .calculate(workplace, year: 2027, month: 1)
        #expect(recalculated.map(\.result.grossPay) == [2_225_600])

        #expect(throws: MonthlyPayrollUseCase.Failure.alreadyClosed) { try close(store, workplace, year: 2027, month: 1) }
        #expect(month.payslips?.map(\.grossPay) == [2_146_560])
    }
}
