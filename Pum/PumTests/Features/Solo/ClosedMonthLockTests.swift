// #498 · REQ-070 — 근무 마감한 달의 근무 기록은 바꾸지 않는다(정정은 다음 업데이트)
import Foundation
import Testing
@testable import Pum

@MainActor
struct ClosedMonthLockTests {
    // makeEmployee: 월–금 09:00–18:00, 휴게 60분, 2026-01-01 입사, 시급 10,320
    private func closedSeptember() throws -> (DataTestStore, Workplace, Employee) {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        let payroll = MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays, payroll: store.payroll)
        try payroll.close(workplace, year: 2026, month: 9)
        return (store, workplace, employee)
    }

    /// 외부 검토 재현: 마감 뒤 하루를 결근으로 바꾸면 근무 기록과 확정 명세서 금액이 달라지던 일
    @Test func 마감한_달은_하루_고치기를_거부하고_기록은_그대로() throws {
        let (store, workplace, employee) = try closedSeptember()
        let fix = WorkDayFixUseCase(workDays: store.workDays)

        #expect(throws: WorkDayRepositoryError.closedMonth) {
            try fix.execute(.absent, reason: "", for: employee, on: 20260915)
        }
        #expect(throws: WorkDayRepositoryError.closedMonth) {
            try fix.execute(.worked(start: 540, end: 1200, breakMinutes: 60), reason: "", for: employee, on: 20260919)
        }
        #expect(try store.workDays.day(of: employee, on: 20260915)?.status == .scheduled)
        #expect(try store.workDays.day(of: employee, on: 20260919) == nil)

        let payroll = MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays, payroll: store.payroll)
        let month = try #require(try store.payroll.findMonth(of: workplace, year: 2026, month: 9))
        let slip = try #require(try store.payroll.payslips(in: month).first)
        let recalculated = try #require(try payroll.calculate(workplace, year: 2026, month: 9, fill: false).first)
        #expect(recalculated.result.netPay == slip.netPay)
    }

    @Test func 마감한_달은_자동으로_채우거나_지우지_않는다() throws {
        let (store, _, employee) = try closedSeptember()
        try store.employees.addTerms(WorkTerms(effectiveFromDayKey: 20260901, wageType: .hourly, amount: 10_320,
                                               workWeekdays: [1, 2, 3, 4, 5, 6], startMinute: 540, endMinute: 1080,
                                               breakMinutes: 60), to: employee)

        #expect(try store.workDays.fillScheduled(for: employee, year: 2026, month: 9) == 0)
        let day = try #require(try store.workDays.day(of: employee, on: 20260915))
        #expect(throws: WorkDayRepositoryError.closedMonth) { try store.workDays.delete(day) }
        #expect(try store.workDays.fillScheduled(for: employee, year: 2026, month: 10) > 0)
    }

    @Test func 마감_안_한_달은_그대로_고친다() throws {
        let (store, _, employee) = try closedSeptember()
        let fix = WorkDayFixUseCase(workDays: store.workDays)
        #expect(try fix.execute(.absent, reason: "", for: employee, on: 20261001).status == .absent)
    }

    @Test func 마감한_달의_시트는_잠기고_이유를_보인다() throws {
        let (store, _, employee) = try closedSeptember()
        defer { withExtendedLifetime(store) {} }
        let closed = SoloWorkMonth.sheetState(employee, dayKey: 20260915)
        #expect(closed.lockedNotice == "마감한 달이라 고칠 수 없어요")
        #expect(closed.isLocked)
        let open = SoloWorkMonth.sheetState(employee, dayKey: 20261001)
        #expect(open.lockedNotice == nil)
        #expect(!open.isLocked)
        #expect(closed.with(preview: nil).lockedNotice == closed.lockedNotice)
    }
}
