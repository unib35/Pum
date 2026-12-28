// UI-IOS-27h · UI-IOS-20e · DEC-038 — 근무 요일 · 시간을 다음 달 1일부터 바꾸기
import Foundation
import SwiftData
import Testing
@testable import Pum

@MainActor
struct ChangeWorkScheduleUseCaseTests {
    private let evening = WorkSchedule(weekdays: [1, 3, 5], startMinute: 1020, endMinute: 1320, breakMinutes: 30)

    private func useCase(_ store: DataTestStore, today: Int = 20261019) -> ChangeWorkScheduleUseCase {
        ChangeWorkScheduleUseCase(employees: store.employees, workDays: store.workDays, today: { today })
    }

    @Test func 다음_달_1일() {
        #expect(ChangeWorkScheduleUseCase.startDay(today: 20261019) == 20261101)
        #expect(ChangeWorkScheduleUseCase.startDay(today: 20261231) == 20270101)
    }

    @Test func 이번_달은_그대로_다음_달부터_새_시간() throws {
        let store = try DataTestStore()
        let (_, employee) = try store.makeEmployee()
        try useCase(store).execute(evening, for: employee)

        let old = try #require(employee.terms(on: 20261031))
        #expect(WorkSchedule(old) == WorkSchedule(weekdays: [1, 2, 3, 4, 5], startMinute: 540, endMinute: 1080, breakMinutes: 60))
        let new = try #require(employee.terms(on: 20261101))
        #expect(WorkSchedule(new) == evening)
        #expect(new.amount == 10_320 && new.wageType == .hourly) // 금액은 그대로
    }

    @Test func 예약된_새해_시급을_지키고_시간만_바꾼다() throws {
        let store = try DataTestStore()
        let (_, employee) = try store.makeEmployee()
        try store.employees.addTerms(WorkTerms(effectiveFromDayKey: 20270101, wageType: .hourly, amount: 10_700,
                                               workWeekdays: [1, 2, 3, 4, 5], startMinute: 540, endMinute: 1080,
                                               breakMinutes: 60), to: employee)
        try useCase(store).execute(evening, for: employee)

        let november = try #require(employee.terms(on: 20261101))
        let january = try #require(employee.terms(on: 20270101))
        #expect(WorkSchedule(november) == evening && november.amount == 10_320)
        #expect(WorkSchedule(january) == evening && january.amount == 10_700)
    }

    @Test func 나중에_입사하는_직원은_입사일부터() throws {
        let store = try DataTestStore()
        let (_, employee) = try store.makeEmployee(hireDayKey: 20261215)
        try useCase(store).execute(evening, for: employee)
        #expect(employee.terms(on: 20261101) == nil)
        #expect(employee.terms(on: 20261215).map { WorkSchedule($0) } == evening)
    }

    @Test func 미리_채운_예정만_새_시간으로_다시_채운다() throws {
        let store = try DataTestStore()
        let (_, employee) = try store.makeEmployee()
        try store.workDays.fillScheduled(for: employee, year: 2026, month: 10)
        try store.workDays.fillScheduled(for: employee, year: 2026, month: 11)
        try store.workDays.markAbsent(employee, on: 20261103, reason: "병원", at: .now) // 화요일
        let october = try store.workDays.days(of: employee, year: 2026, month: 10).map(\.dayKey)

        try useCase(store).execute(evening, for: employee)
        #expect(try store.workDays.days(of: employee, year: 2026, month: 10).map(\.dayKey) == october)
        #expect(try store.workDays.days(of: employee, year: 2026, month: 11).map(\.dayKey) == [20261103])

        try store.workDays.fillScheduled(for: employee, year: 2026, month: 11)
        let november = try store.workDays.days(of: employee, year: 2026, month: 11)
        #expect(november.first { $0.dayKey == 20261103 }?.status == .absent)
        #expect(november.first { $0.dayKey == 20261102 }?.startMinute == 1020) // 월요일
        #expect(!november.contains { $0.dayKey == 20261105 }) // 목요일은 이제 쉬는 날
    }

    @Test func 바뀐_것이_없으면_저장하지_않는다() throws {
        let store = try DataTestStore()
        let (_, employee) = try store.makeEmployee()
        let current = try #require(employee.terms(on: 20261019))
        try useCase(store).execute(WorkSchedule(current), for: employee)
        #expect(try store.employees.termsHistory(of: employee).count == 1)
    }

    @Test func 한_달에_두_번_바꾸면_나중_것() throws {
        let store = try DataTestStore()
        let (_, employee) = try store.makeEmployee()
        var useCase = useCase(store)
        try useCase.execute(evening, for: employee)
        var weekend = evening
        weekend.weekdays = [6, 7]
        useCase.now = { Date.now.addingTimeInterval(1) }
        try useCase.execute(weekend, for: employee)
        #expect(employee.terms(on: 20261101).map { WorkSchedule($0) } == weekend)
    }

    @Test func 상세_줄은_다음_달부터_바뀌는_시간을_알린다() throws {
        let store = try DataTestStore()
        let (_, employee) = try store.makeEmployee()
        #expect(SoloWorkMonth.scheduleText(employee, today: 20261019) == "월–금 09–18 · 휴게 1시간")

        try useCase(store).execute(evening, for: employee)
        #expect(SoloWorkMonth.scheduleText(employee, today: 20261019) == "11월 1일부터 월·수·금 17–22 · 휴게 30분")
        #expect(SoloWorkMonth.nextSchedule(employee, today: 20261019) == evening)
        #expect(SoloWorkMonth.scheduleText(employee, today: 20261101) == "월·수·금 17–22 · 휴게 30분")
    }

    @Test func 이번_달_퇴사하는_직원은_줄이_없다() throws {
        let store = try DataTestStore()
        let (_, employee) = try store.makeEmployee()
        try store.employees.update(employee) { $0.leaveDayKey = 20261031 }
        #expect(SoloWorkMonth.scheduleText(employee, today: 20261019) == nil)
    }
}
