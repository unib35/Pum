// #499 · DEC-037 — 하루 고치기(20f)의 「휴일 근무」 켜기 줄(상시 5인 이상 · 근무함일 때만)
// 달력: 2026-10-03 = 토요일(근로조건 월–금이라 추가 근무), 10-05 = 월요일.
import Foundation
import Testing
@testable import Pum

@MainActor
struct HolidayWorkTests {
    // makeEmployee: 월–금 09:00–18:00, 휴게 60분, 2026-01-01 입사, 시급 10,320
    private func setUp(fiveOrMore: Bool = true) throws -> (DataTestStore, Workplace, Employee) {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try store.workplaces.update(workplace) { $0.isFiveOrMore = fiveOrMore }
        return (store, workplace, employee)
    }

    @Test func 휴일_근무로_저장하면_휴일_가산으로_계산한다() throws {
        let (store, workplace, employee) = try setUp()
        let fix = WorkDayFixUseCase(workDays: store.workDays)

        let day = try fix.execute(.worked(start: 540, end: 1080, breakMinutes: 60, isHolidayWork: true),
                                  reason: "", for: employee, on: 20261003)
        #expect(day.isHolidayWork)
        #expect(day.status == .extra)

        let payroll = MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays, payroll: store.payroll)
        let pay = try #require(try payroll.calculate(workplace, year: 2026, month: 10).first)
        #expect(pay.result.holidayMinutes == 480)
        #expect(pay.result.holidayPay == 41_280) // 8시간 × 10,320원 × 50%
    }

    @Test func 휴일_근무를_끄고_저장하면_보통_근무() throws {
        let (store, _, employee) = try setUp()
        let fix = WorkDayFixUseCase(workDays: store.workDays)
        try fix.execute(.worked(start: 540, end: 1080, breakMinutes: 60, isHolidayWork: true), reason: "", for: employee, on: 20261003)
        let day = try fix.execute(.worked(start: 540, end: 1080, breakMinutes: 60), reason: "", for: employee, on: 20261003)
        #expect(!day.isHolidayWork)
    }

    @Test func 휴일_줄은_5인_이상_사업장의_근무함일_때만() throws {
        let (store, workplace, employee) = try setUp()
        defer { withExtendedLifetime(store) {} }
        let sheet = SoloWorkMonth.sheetState(employee, dayKey: 20261005)
        var draft = sheet.initialDraft
        #expect(sheet.showsHoliday(draft))
        draft.kind = .absent
        #expect(!sheet.showsHoliday(draft))

        try store.workplaces.update(workplace) { $0.isFiveOrMore = false }
        let small = SoloWorkMonth.sheetState(employee, dayKey: 20261005)
        #expect(!small.showsHoliday(small.initialDraft))
    }

    @Test func 시트는_저장된_휴일_근무로_시작하고_입력에_담는다() throws {
        let (store, _, employee) = try setUp()
        try WorkDayFixUseCase(workDays: store.workDays)
            .execute(.worked(start: 540, end: 1080, breakMinutes: 60, isHolidayWork: true), reason: "", for: employee, on: 20261003)

        let sheet = SoloWorkMonth.sheetState(employee, dayKey: 20261003)
        var draft = sheet.initialDraft
        #expect(draft.isHolidayWork)
        #expect(sheet.input(draft).isHolidayWork)

        draft.isHolidayWork = false
        #expect(!sheet.input(draft).isHolidayWork)
        #expect(sheet.input(draft).calcKey != sheet.input(sheet.initialDraft).calcKey)

        draft.isHolidayWork = true
        draft.kind = .absent
        #expect(!sheet.input(draft).isHolidayWork)
    }

    @Test func 근무_목록에_휴일_근무로_보인다() throws {
        let (store, _, employee) = try setUp()
        let day = try WorkDayFixUseCase(workDays: store.workDays)
            .execute(.worked(start: 540, end: 1080, breakMinutes: 60, isHolidayWork: true), reason: "", for: employee, on: 20261003)
        #expect(SoloWorkMonth.row(day, employee: employee, today: 20261213).noteText == "휴일 근무")
    }

    @Test func 미리보기를_받아도_휴일_설정은_그대로() throws {
        let (store, _, employee) = try setUp()
        defer { withExtendedLifetime(store) {} }
        let sheet = SoloWorkMonth.sheetState(employee, dayKey: 20261005)
        let updated = sheet.with(preview: nil)
        #expect(updated.offersHolidayWork == sheet.offersHolidayWork)
        #expect(updated.initialHolidayWork == sheet.initialHolidayWork)
    }
}
