// #529 · REQ-071 — 달 · 연도 · 시간대 · 하루 경계
import Foundation
import Testing
@testable import Pum

@MainActor
@Suite(.serialized)
struct DateBoundaryTests {
    private func pay(_ store: DataTestStore, _ workplace: Workplace, year: Int, month: Int) throws -> PayrollResult {
        try #require(try MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays, payroll: store.payroll)
            .calculate(workplace, year: year, month: month).first).result
    }

    private func work(_ start: Int, _ end: Int, rest: Int = 0) -> WorkDayEdit {
        WorkDayEdit(status: .extra, startMinute: start, endMinute: end, breakMinutes: rest)
    }

    @Test(arguments: ["America/Los_Angeles", "Pacific/Kiritimati", "UTC"])
    func 다른_시간대에서_실행해도_날짜와_급여가_같다(zone: String) throws {
        let original = NSTimeZone.default
        defer { NSTimeZone.default = original }
        NSTimeZone.default = try #require(TimeZone(identifier: zone))

        #expect(SeoulDayKey.from(Date(timeIntervalSince1970: 1_798_729_200)) == 20270101) // 서울 2027-01-01 00:00
        #expect(SeoulDayKey.from(Date(timeIntervalSince1970: 1_798_729_199)) == 20261231)
        #expect(SeoulDayKey.weekday(20270101) == 5)
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        #expect(try pay(store, workplace, year: 2026, month: 9).basePay == 22 * 8 * 10_320)
    }

    @Test(arguments: [(20260930, 2026, 9, 2026, 10), (20261231, 2026, 12, 2027, 1)])
    func 말일_밤에_시작한_근무는_시작한_달_급여(day: Int, year: Int, month: Int, nextYear: Int, nextMonth: Int) throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee(weekdays: []) // 정해진 요일 없음
        try store.workDays.save(work(22 * 60, 6 * 60), for: employee, on: day, at: .now)
        #expect(try pay(store, workplace, year: year, month: month).workedMinutes == 480)
        #expect(try pay(store, workplace, year: nextYear, month: nextMonth).workedMinutes == 0)
    }

    @Test func 휴게가_더_길면_0분_시작과_끝이_같으면_24시간() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee(weekdays: [])
        try store.workDays.save(work(540, 600, rest: 120), for: employee, on: 20260901, at: .now)
        #expect(try pay(store, workplace, year: 2026, month: 9).workedMinutes == 0)
        try store.workDays.save(work(540, 540), for: employee, on: 20260902, at: .now)
        #expect(try pay(store, workplace, year: 2026, month: 9).workedMinutes == 1440)
    }

    @Test func 윤년_2월은_29일까지_계산한다() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        #expect(try pay(store, workplace, year: 2028, month: 2).workDays == 21) // 2/29 화요일 포함
        #expect(try pay(store, workplace, year: 2027, month: 2).workDays == 20)
    }
}
