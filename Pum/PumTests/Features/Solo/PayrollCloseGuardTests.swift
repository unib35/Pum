// REQ-070 · REQ-107 · UI-IOS-1u · UI-IOS-20g — 마감하면 안 되는 달을 막는다
import Foundation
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
}
