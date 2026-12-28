// UI-IOS-27h · DEC-038 — 근무 요일 · 시간 시트 값
import Testing
@testable import Pum

struct WorkScheduleSheetTests {
    private let sample = WorkSchedule(weekdays: [1, 3, 5, 6], startMinute: 1020, endMinute: 1320, breakMinutes: 30)

    @Test func 원문_예시는_주_18시간_주휴수당_대상() {
        let state = WorkScheduleSheetState(schedule: sample)
        #expect(state.weeklyText == "18시간 · 주휴수당 대상")
        #expect(state.breakText == "30분")
        #expect(state.canConfirm)
    }

    @Test func 주_15시간이_경계() {
        var schedule = WorkSchedule(weekdays: [1, 2, 3], startMinute: 540, endMinute: 840, breakMinutes: 0)
        #expect(WorkScheduleSheetState(schedule: schedule).weeklyText == "15시간 · 주휴수당 대상")
        schedule.breakMinutes = 30
        #expect(WorkScheduleSheetState(schedule: schedule).weeklyText == "13시간 30분 · 주휴수당 대상 아님")
    }

    @Test func 자정을_넘기는_근무() {
        let night = WorkSchedule(weekdays: [5, 6], startMinute: 1320, endMinute: 120, breakMinutes: 0)
        #expect(night.dailyMinutes == 240)
        #expect(night.weeklyMinutes == 480)
    }

    @Test func 근무시간이_없으면_확인을_잠근다() {
        var state = WorkScheduleSheetState(schedule: sample)
        for day in [1, 3, 5, 6] { state.toggle(weekday: day) }
        #expect(state.schedule.weekdays.isEmpty)
        #expect(state.weeklyText == "0시간")
        #expect(!state.canConfirm)

        state.toggle(weekday: 2)
        #expect(state.canConfirm)
        state.schedule.endMinute = state.schedule.startMinute
        #expect(!state.canConfirm)
    }

    @Test func 휠은_한_줄만_펼친다() {
        var state = WorkScheduleSheetState(schedule: sample)
        #expect(state.openField == nil)
        state.toggle(.start)
        #expect(state.openField == .start)
        state.toggle(.end)
        #expect(state.openField == .end)
        state.toggle(.end)
        #expect(state.openField == nil)
    }
}
