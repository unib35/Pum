// #514 — 1ba 직원별 급여 계산 내역(DEC-040): 근무기록 → 지급 항목 → 공제 → 실지급액
import Foundation
import SwiftData
import Testing
@testable import Pum

@MainActor
struct SoloPayrollBreakdownTests {
    @Test func 계산식은_계산_근거에서_항목_이름과_결과를_뺀_것() {
        let trace = [
            "기본급 82시간 30분 × 12,000원 = 990,000원",
            "주 소정근로 10시간 — 15시간 미만이라 주휴수당 없음",
            "연장 가산 5시간(하루 8시간 초과 5시간 + 주 40시간 초과 0분) × 12,000원 × 50% = 30,000원",
            "야간 가산 2시간(22시–06시) × 12,000원 × 50% = 12,000원",
            "휴일 가산 8시간 이내 8시간 × 12,000원 × 50% + 8시간 초과 1시간 × 12,000원 × 100% = 60,000원",
        ]
        #expect(SoloPayrollBreakdown.formula(for: "기본급", in: trace) == "82시간 30분 × 12,000원")
        #expect(SoloPayrollBreakdown.formula(for: "연장근로수당", in: trace)
                == "5시간(하루 8시간 초과 5시간 + 주 40시간 초과 0분) × 12,000원 × 50%")
        #expect(SoloPayrollBreakdown.formula(for: "야간근로수당", in: trace) == "2시간(22시–06시) × 12,000원 × 50%")
        #expect(SoloPayrollBreakdown.formula(for: "휴일근로수당", in: trace)
                == "8시간 이내 8시간 × 12,000원 × 50% + 8시간 초과 1시간 × 12,000원 × 100%")
        #expect(SoloPayrollBreakdown.formula(for: "주휴수당", in: trace) == nil)
        #expect(SoloPayrollBreakdown.formula(for: "주휴수당", in: ["주휴수당 2주 · 재직 기간 안 주 소정근로 합 30시간 ÷ 40 × 8 × 12,000원 = 72,000원"])
                == "2주 · 재직 기간 안 주 소정근로 합 30시간 ÷ 40 × 8 × 12,000원")
        #expect(SoloPayrollBreakdown.formula(for: "기본급", in: ["기본급 월급 2,500,000원"]) == "월급 2,500,000원")
    }

    @Test func 마감_전_달은_지금_계산으로() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try SoloPayroll.useCase(store.context).prepare(workplace, year: 2026, month: 9)
        let pay = try #require(try SoloPayroll.useCase(store.context).calculate(workplace, year: 2026, month: 9, fill: false).first)

        let state = try #require(try SoloPayrollBreakdown.state(
            workplace, employeeID: "\(employee.persistentModelID)", year: 2026, month: 9, context: store.context))

        #expect(state.title == "김민지 · 9월 급여")
        #expect(state.statusText == "마감 전")
        #expect(!state.isConfirmed)
        #expect(state.netPayText == PumFormat.amount(pay.result.netPay) + "원")
        #expect(state.summaryText == "지급 합계 \(PumFormat.amount(pay.result.grossPay)) − 공제 0")
        #expect(state.accessibilitySummary
                == "실지급액 \(state.netPayText), 마감 전, 지급 합계 \(PumFormat.amount(pay.result.grossPay))원, 공제 0원")
        #expect(state.workTitle == "근무기록 \(pay.result.workDays)일 · \(PayrollText.duration(pay.result.workedMinutes))")
        #expect(state.workDetail == "시급 10,320원 · 월–금 09:00 – 18:00")
        #expect(state.payLines.first?.title == "기본급")
        #expect(state.payLines.first?.detail?.hasSuffix("× 10,320원") == true)
        #expect(state.payLines.first?.amountText == PumFormat.amount(pay.result.basePay))
        #expect(state.payLines.contains { $0.title == "주휴수당" && $0.detail?.contains("÷ 40 × 8") == true })
        #expect(state.grossText == PumFormat.amount(pay.result.grossPay))
        #expect(state.deductionLines.isEmpty)
        #expect(state.employerCost == nil)
        #expect(state.basisText == "계산 기준 2026년 · 최저임금 10,320원")
        #expect(!state.showsMethodLink)
    }

    @Test func 마감한_달은_저장한_명세서로() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try store.workplaces.update(workplace) { $0.deduction = .business3_3 }
        try SoloPayroll.useCase(store.context).close(workplace, year: 2026, month: 9)
        try store.workplaces.update(workplace) { $0.deduction = .none }

        let state = try #require(try SoloPayrollBreakdown.state(
            workplace, employeeID: "\(employee.persistentModelID)", year: 2026, month: 9, context: store.context))

        let month = try #require(try store.payroll.findMonth(of: workplace, year: 2026, month: 9))
        let saved = try #require(try store.payroll.payslips(in: month).first)
        #expect(saved.totalDeduction > 0)
        #expect(state.statusText == "확정")
        #expect(state.isConfirmed)
        #expect(state.netPayText == PumFormat.amount(saved.netPay) + "원")
        #expect(state.deductionLines == [
            .init(title: "소득세·지방소득세", detail: "원천징수",
                  amountText: "−" + PumFormat.amount(saved.totalDeduction), isDeduction: true),
        ])
    }

    @Test func 확정_뒤에_넣은_근로조건은_그_달_내역에_쓰지_않는다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try SoloPayroll.useCase(store.context).close(workplace, year: 2026, month: 9)
        try store.employees.addTerms(WorkTerms(effectiveFromDayKey: 20260901, wageType: .hourly, amount: 12_000,
                                               workWeekdays: [1, 3, 5], startMinute: 1020, endMinute: 1320,
                                               breakMinutes: 0), to: employee)

        let state = try #require(try SoloPayrollBreakdown.state(
            workplace, employeeID: "\(employee.persistentModelID)", year: 2026, month: 9, context: store.context))
        #expect(state.workDetail == "시급 10,320원 · 월–금 09:00 – 18:00")
    }

    @Test func 지운_직원의_확정_명세서는_근로조건_줄_없이_보인다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try SoloPayroll.useCase(store.context).close(workplace, year: 2026, month: 9)
        try store.employees.delete(employee)

        let state = try #require(try SoloPayrollBreakdown.state(
            workplace, employeeID: "김민지", year: 2026, month: 9, context: store.context))
        #expect(state.title == "김민지 · 9월 급여")
        #expect(state.workDetail == nil)
        #expect(SoloPayrollBreakdown.employee(workplace, id: "김민지") == nil)
    }

    @Test func 주_15시간_미만이면_주휴수당을_숨기지_않고_이유를_보인다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee(weekdays: [6])
        try SoloPayroll.useCase(store.context).prepare(workplace, year: 2026, month: 9)

        let state = try #require(try SoloPayrollBreakdown.state(
            workplace, employeeID: "\(employee.persistentModelID)", year: 2026, month: 9, context: store.context))

        let holiday = try #require(state.payLines.first { $0.title == "주휴수당" })
        #expect(holiday.detail == "주 15시간 미만 · 대상 아님")
        #expect(holiday.amountText == "0")
        #expect(holiday.isMuted)
        #expect(state.payLines.map(\.title).prefix(2) == ["기본급", "주휴수당"])
    }

    @Test func 월급제는_월급을_보이고_주휴수당_줄은_없다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try store.employees.addTerms(WorkTerms(effectiveFromDayKey: 20260801, wageType: .monthly, amount: 2_500_000,
                                               workWeekdays: [1, 2, 3, 4, 5], startMinute: 540, endMinute: 1080,
                                               breakMinutes: 60), to: employee)
        try SoloPayroll.useCase(store.context).prepare(workplace, year: 2026, month: 9)

        let state = try #require(try SoloPayrollBreakdown.state(
            workplace, employeeID: "\(employee.persistentModelID)", year: 2026, month: 9, context: store.context))

        #expect(state.workDetail == "월급 2,500,000원 · 월–금 09:00 – 18:00")
        #expect(state.payLines.first?.detail == "월급 2,500,000원")
        #expect(!state.payLines.contains { $0.title == "주휴수당" })
    }

    @Test func 없는_직원이면_화면_값이_없다() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        #expect(try SoloPayrollBreakdown.state(workplace, employeeID: "없음", year: 2026, month: 9, context: store.context) == nil)
    }
}
