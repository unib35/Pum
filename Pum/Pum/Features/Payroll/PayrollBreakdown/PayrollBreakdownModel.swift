// UI-IOS-1ba · 1bc — 직원별 급여 계산 내역 화면 값. 금액 · 계산식은 계산 결과(Trace) 그대로 보여 준다.
import Foundation

nonisolated struct PayrollBreakdownState: Equatable, Sendable {
    nonisolated struct Line: Equatable, Sendable {
        let title: String
        var detail: String?
        let amountText: String
        /// 대상 아님(0원) — 흐린 금액(1bc)
        var isMuted = false
        /// 공제 — 빨간 금액
        var isDeduction = false
    }

    /// 사장님만 보는 부담분(원문 1ba). MVP는 4대보험이 없어 nil(DEC-040)
    nonisolated struct EmployerCost: Equatable, Sendable {
        let lines: [Line]
        let total: Line
    }

    /// 「이종민 · 10월 급여」
    let title: String
    let netPayText: String
    /// 「기록 모두 확정」 · MVP 「확정」 · 「마감 전」
    let statusText: String
    let isConfirmed: Bool
    /// 「근무기록 17일 · 82시간 30분」
    let workTitle: String
    /// 「시급 12,000원 · 월·수·금 17:00 – 22:00」 — 근로조건이 없으면(지운 직원) nil
    var workDetail: String?
    let payLines: [Line]
    let grossText: String
    let deductionTotalText: String
    let deductionLines: [Line]
    var employerCost: EmployerCost?
    /// 「계산 기준 2026년 · 최저임금 10,320원」
    let basisText: String
    /// 「계산 방법」(6m) — MVP에는 그 화면이 없어 숨긴다
    var showsMethodLink = true

    /// 「지급 합계 1,218,000 − 공제 30,000」
    var summaryText: String { "지급 합계 \(grossText) \u{2212} 공제 \(deductionTotalText)" }

    var accessibilitySummary: String {
        "실지급액 \(netPayText), \(statusText), 지급 합계 \(grossText)원, 공제 \(deductionTotalText)원"
    }
}

extension PayrollBreakdownState {
    /// 원문 1ba 이종민 10월
    static let sample = PayrollBreakdownState(
        title: "이종민 \u{00B7} 10월 급여", netPayText: "1,188,000원", statusText: "기록 모두 확정", isConfirmed: true,
        workTitle: "근무기록 17일 \u{00B7} 82시간 30분", workDetail: "시급 12,000원 \u{00B7} 월\u{00B7}수\u{00B7}금 17:00 \u{2013} 22:00",
        payLines: [
            .init(title: "기본급", detail: "82시간 30분 × 12,000원", amountText: "990,000"),
            .init(title: "주휴수당", detail: "주 15시간 이상 충족 \u{00B7} 3시간 × 12,000원 × 5.5주", amountText: "198,000"),
            .init(title: "연장근로수당", detail: "소정근로 초과 5시간 × 12,000원 × 50%", amountText: "30,000"),
        ],
        grossText: "1,218,000", deductionTotalText: "30,000",
        deductionLines: [
            .init(title: "고용보험", detail: "지급 합계 × 0.9%", amountText: "\u{2212}11,000", isDeduction: true),
            .init(title: "소득세\u{00B7}지방소득세", detail: "원천징수", amountText: "\u{2212}19,000", isDeduction: true),
        ],
        employerCost: .init(
            lines: [.init(title: "사업주 부담 고용보험", detail: "지급 합계 × 0.9% \u{00B7} 약", amountText: "11,000")],
            total: .init(title: "이번 달 인건비", detail: "지급 합계 + 사업주 부담 \u{00B7} 약", amountText: "1,229,000원")),
        basisText: "계산 기준 2026년 \u{00B7} 최저임금 10,320원")

    /// 원문 1bc 박서준 — 주휴수당 대상 아님은 숨기지 않고 이유를 보인다
    static let sampleNotEligible = PayrollBreakdownState(
        title: "박서준 \u{00B7} 10월 급여", netPayText: "880,000원", statusText: "확정", isConfirmed: true,
        workTitle: "근무기록 15일 \u{00B7} 78시간 30분", workDetail: "시급 11,000원 \u{00B7} 토\u{00B7}일 10:00 \u{2013} 16:00",
        payLines: [
            .init(title: "기본급", detail: "78시간 30분 × 11,000원", amountText: "863,500"),
            .init(title: "주휴수당", detail: "주 15시간 미만 \u{00B7} 대상 아님", amountText: "0", isMuted: true),
            .init(title: "연장근로수당", detail: "소정근로 초과 5시간 × 11,000원 × 50%", amountText: "27,500"),
        ],
        grossText: "891,000", deductionTotalText: "11,000",
        deductionLines: [.init(title: "고용보험", detail: "지급 합계 × 0.9%", amountText: "\u{2212}11,000", isDeduction: true)],
        basisText: "계산 기준 2026년 \u{00B7} 최저임금 10,320원", showsMethodLink: false)
}
