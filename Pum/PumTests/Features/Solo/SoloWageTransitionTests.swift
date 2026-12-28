// UI-IOS-19a · UI-IOS-19b · REQ-082 · DEC-035 — MVP 연도 전환: 새해 최저임금으로 직원 나누기 · 1월 1일부터 새 시급
import Foundation
import SwiftData
import Testing
@testable import Pum

struct SoloWageTransitionTests {
    private func person(_ id: String, _ amount: Int, monthly: Bool = false) -> SoloWageTransition.Person {
        SoloWageTransition.Person(id: id, name: id, colorIndex: 0, isMonthly: monthly, amount: amount)
    }

    @Test func 새해_최저임금이_고시되면_그_해를_본다() {
        #expect(SoloWageTransition.targetYear(today: 20261213) == 2027)
        #expect(SoloWageTransition.targetYear(today: 20270105) == 2027) // 2028년 고시 전
    }

    @Test func 미달_여유_적음_괜찮음() {
        let plan = SoloWageTransition.plan([
            person("미달", 10_320), person("100원 위", 10_800), person("380원 위", 11_080), person("괜찮음", 11_500),
        ], year: 2027)
        #expect(plan.minimum == 10_700)
        #expect(plan.previousMinimum == 10_320)
        #expect(plan.below.map(\.id) == ["미달"])
        #expect(plan.thin.map(\.id) == ["100원 위", "380원 위"]) // 여유 기준 = 올해 인상폭(380원)
        #expect(plan.fine.map(\.id) == ["괜찮음"])
    }

    @Test func 월급제는_최저시급_곱하기_209() {
        let plan = SoloWageTransition.plan([
            person("월 미달", 2_236_299, monthly: true),
            person("월 딱 최저", 2_236_300, monthly: true),
            person("월 괜찮음", 2_236_300 + 380 * 209 + 1, monthly: true),
        ], year: 2027)
        #expect(plan.below.map(\.id) == ["월 미달"])
        #expect(plan.thin.map(\.id) == ["월 딱 최저"])
        #expect(plan.fine.map(\.id) == ["월 괜찮음"])
    }

    @Test func 화면_값은_MVP로() {
        let plan = SoloWageTransition.plan([person("a", 10_320), person("m", 2_000_000, monthly: true), person("b", 10_800)],
                                           year: 2027)
        let state = SoloWageTransition.screenState(plan, today: 20261213)
        #expect(state.effectiveDateText == "2027년 1월 1일부터")
        #expect(state.increaseLine == "올해 10,320원 · 380원 인상")
        #expect(state.backTitle == "직원" && !state.showsHolidayRow && state.footerNotice == nil)
        #expect(SoloWageTransition.screenState(plan, today: 20270105).increaseLine == "작년 10,320원 · 380원 인상")

        let sheet = SoloWageTransition.sheetState(plan, costDelta: 36_290, costMonth: 11)
        #expect(sheet.rows.map(\.id) == ["a", "m", "b"])
        #expect(sheet.initialWages == ["a": 10_700, "m": 2_236_300, "b": 10_800]) // 모자라면 새 최저, 여유 적으면 그대로
        #expect(sheet.inputs(sheet.initialWages).map(\.employeeID) == ["a", "m"])
        #expect(sheet.sendTitle == "새 시급 저장" && !sheet.showsContract)
        #expect(sheet.costDetail == "11월 근무 기준 · 주휴 포함")
    }

    @Test func 모자란_직원이_없으면_알림_줄_없음() {
        let plan = SoloWageTransition.plan([person("b", 10_800)], year: 2027)
        #expect(SoloWageTransition.notice(plan) == nil)
        let below = SoloWageTransition.plan([person("a", 10_320)], year: 2027)
        #expect(SoloWageTransition.notice(below) == StaffListNotice(count: 1, title: "2027년 최저임금 10,700원",
                                                                     detail: "시급 바꿀 직원 1명"))
    }

    @Test func 알림_줄_문구() {
        let plan = SoloWageTransition.plan([person("a", 10_320), person("b", 10_000)], year: 2027)
        #expect(plan.noticeTitle == "2027년 최저임금 10,700원")
        #expect(plan.noticeDetail == "시급 바꿀 직원 2명")
    }
}

@MainActor
struct WageYearTransitionUseCaseTests {
    private func useCase(_ store: DataTestStore, now: Date = Date(timeIntervalSince1970: 0)) -> WageYearTransitionUseCase {
        WageYearTransitionUseCase(employees: store.employees, workDays: store.workDays, payroll: store.payroll, now: { now })
    }
    private func id(_ employee: Employee) -> String { "\(employee.persistentModelID)" }
    private func plan(_ store: DataTestStore, _ workplace: Workplace) throws -> SoloWageTransition.Plan {
        SoloWageTransition.plan(try store.employees.list(in: workplace, includeLeft: true), year: 2027)
    }

    @Test func 일월_일일_기준으로_나눈다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee() // 시급 10,320
        #expect(try plan(store, workplace).below.map(\.id) == [id(employee)])
    }

    @Test func 일월_일일_전_퇴사는_빼고_뒤_퇴사는_넣는다() throws {
        let store = try DataTestStore()
        let (workplace, leaving) = try store.makeEmployee(name: "12월 퇴사")
        try store.employees.update(leaving) { $0.leaveDayKey = 20261231 }
        let staying = try store.employees.create(in: workplace, name: "1월 퇴사", phone: nil, birthDayKey: nil,
                                                 hireDayKey: 20260101, colorIndex: 1, memo: "")
        try store.employees.addTerms(WorkTerms(effectiveFromDayKey: 20260101, wageType: .hourly, amount: 10_320,
                                               workWeekdays: [1, 2, 3, 4, 5], startMinute: 540, endMinute: 1080,
                                               breakMinutes: 60), to: staying)
        try store.employees.update(staying) { $0.leaveDayKey = 20270115 } // 1월 15일까지 새 최저임금을 받는다
        #expect(try plan(store, workplace).below.map(\.id) == [id(staying)])
    }

    @Test func 새_시급은_일월_일일부터_다른_조건은_그대로() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try useCase(store).apply(workplace, amounts: [id(employee): 10_700], year: 2027)

        #expect(employee.terms(on: 20261231)?.amount == 10_320)
        let new = try #require(employee.terms(on: 20270101))
        #expect(new.amount == 10_700)
        #expect(new.effectiveFromDayKey == 20270101)
        #expect(new.workWeekdays == [1, 2, 3, 4, 5])
        #expect((new.startMinute, new.endMinute, new.breakMinutes) == (540, 1080, 60))
        #expect(try plan(store, workplace).below.isEmpty)
    }

    /// 2월부터 요일을 바꿔 둔 뒤 새 시급을 저장해도 2월에 옛 시급으로 돌아가지 않는다(#530)
    @Test func 미리_바꿔_둔_근무_시간에도_새_시급이_이어진다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try ChangeWorkScheduleUseCase(employees: store.employees, workDays: store.workDays, today: { 20270110 })
            .execute(WorkSchedule(weekdays: [1, 3], startMinute: 600, endMinute: 900, breakMinutes: 0), for: employee)
        try useCase(store, now: .now).apply(workplace, amounts: [id(employee): 10_700], year: 2027)

        #expect(employee.terms(on: 20270115)?.amount == 10_700)
        #expect(employee.terms(on: 20270115)?.workWeekdays == [1, 2, 3, 4, 5])
        #expect(employee.terms(on: 20270201)?.amount == 10_700)
        #expect(employee.terms(on: 20270201)?.workWeekdays == [1, 3])
    }

    @Test func 일월_일일_뒤_입사는_입사일부터() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee(hireDayKey: 20270201)
        try useCase(store, now: .now).apply(workplace, amounts: [id(employee): 11_000], year: 2027) // 등록한 조건보다 나중에 만든다
        #expect(employee.terms(on: 20270201)?.amount == 11_000)
        #expect(employee.terms(on: 20270201)?.effectiveFromDayKey == 20270201)
    }

    @Test func 바뀌지_않은_금액은_더하지_않는다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try useCase(store).apply(workplace, amounts: [id(employee): 10_320], year: 2027)
        #expect(try store.employees.termsHistory(of: employee).count == 1)
    }

    @Test func 최저_미만이면_아무것도_저장하지_않는다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        #expect(throws: WageYearTransitionUseCase.Failure.belowMinimum(employeeID: id(employee))) {
            try useCase(store).apply(workplace, amounts: [id(employee): 10_699], year: 2027)
        }
        #expect(try store.employees.termsHistory(of: employee).count == 1)
    }

    @Test func 같은_날로_다시_저장하면_나중_것() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try useCase(store, now: Date(timeIntervalSince1970: 100)).apply(workplace, amounts: [id(employee): 10_700], year: 2027)
        try useCase(store, now: Date(timeIntervalSince1970: 200)).apply(workplace, amounts: [id(employee): 10_900], year: 2027)
        #expect(employee.terms(on: 20270101)?.amount == 10_900)
    }

    @Test func 월_인건비_예상은_지난달_근무를_새_금액으로_다시_계산() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee() // 월–금 8시간
        try useCase(store).prepare(workplace, year: 2026, month: 11)
        let days = try store.count(WorkDay.self)
        // 2026년 11월: 평일 21일 × 8시간 + 주휴 5주 × 8시간 = 208시간
        let before = try useCase(store).grossPay(workplace, year: 2026, month: 11)
        let after = try useCase(store).grossPay(workplace, amounts: [id(employee): 10_700], year: 2026, month: 11)
        #expect(after - before == (10_700 - 10_320) * 208)
        #expect(try store.count(WorkDay.self) == days) // 입력마다 다시 계산해도 저장소는 그대로
    }

    @Test func 월급제_인건비_차이는_월급_차이() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try store.employees.addTerms(WorkTerms(effectiveFromDayKey: 20260601, wageType: .monthly, amount: 2_200_000,
                                               workWeekdays: [1, 2, 3, 4, 5], startMinute: 540, endMinute: 1080,
                                               breakMinutes: 60), to: employee)
        try useCase(store).prepare(workplace, year: 2026, month: 11)
        let before = try useCase(store).grossPay(workplace, year: 2026, month: 11)
        let after = try useCase(store).grossPay(workplace, amounts: [id(employee): 2_236_300], year: 2026, month: 11)
        #expect(after - before == 36_300)
    }

    /// 0원으로 보이면 「오르지 않는다」로 읽힌다(#531)
    @Test func 인건비를_계산할_수_없으면_예상_줄을_보이지_않는다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        _ = try store.employees.create(in: workplace, name: "이두리", phone: nil, birthDayKey: nil,
                                       hireDayKey: 20260101, colorIndex: 1, memo: "") // 근로조건 없음
        #expect(throws: MonthlyPayrollUseCase.Failure.missingTerms) {
            try useCase(store).grossPay(workplace, year: 2026, month: 11)
        }
        let plan = SoloWageTransition.plan([employee], year: 2027)
        #expect(SoloWageTransition.sheetState(plan, costDelta: nil, costMonth: 11).costValue == nil)
        #expect(SoloWageTransition.sheetState(plan, costDelta: 0, costMonth: 11).costValue == "0원")
    }
}
