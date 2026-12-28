import SwiftData
import SwiftUI

/// 1ba — 직원별 급여 계산 내역(DEC-040). 1u 직원 줄에서 열고, 「명세서 미리보기」로 1m.
struct SoloPayrollBreakdownScreen: View {
    let router: AppRouter
    let employeeID: String
    @Environment(SoloPayrollMonth.self) private var selected
    @Environment(\.modelContext) private var context
    @Query(sort: \Workplace.createdAt) private var workplaces: [Workplace]
    @State private var attempt = 0

    var body: some View {
        if let workplace = workplaces.first {
            switch loaded(workplace) {
            case .success(let state?):
                PayrollBreakdownView(
                    state: state,
                    onBack: router.back,
                    onWorkRecords: SoloPayrollBreakdown.employee(workplace, id: employeeID).map { employee in
                        let monthKey = SeoulDayKey.make(year: selected.year, month: selected.month, day: 1)
                        return { router.navigate(.solo(.staffDetail(employee.persistentModelID, monthKey: monthKey))) }
                    },
                    onPreviewPayslip: { router.navigate(.solo(.payslip(employeeID))) })
            case .success(nil): // 그 달 계산 대상이 아니다(입사 전 달 · 확정 명세서에 없음)
                SoloPayrollUnavailable(title: SoloRoute.payrollBreakdown(employeeID).title, onBack: router.back)
            case .failure:
                SoloPayrollUnavailable(title: SoloRoute.payrollBreakdown(employeeID).title, onBack: router.back) { attempt += 1 }
            }
        }
    }

    private func loaded(_ workplace: Workplace) -> Result<PayrollBreakdownState?, Error> {
        _ = attempt // 다시 시도하면 다시 읽는다
        return Result {
            try SoloPayrollBreakdown.state(workplace, employeeID: employeeID, year: selected.year, month: selected.month,
                                           context: context)
        }
    }
}

// MARK: - 저장소 값 → 화면 값

enum SoloPayrollBreakdown {
    static let notEligibleDetail = "주 15시간 미만 \u{00B7} 대상 아님"
    /// 원문 1ba 공제 줄 — 소득세 · 지방소득세를 한 줄로
    static let withholdingTitle = "소득세\u{00B7}지방소득세"
    static let withholdingDetail = "원천징수"
    /// 명세서 항목 이름 → 그 항목 계산 근거의 앞머리(PayrollCalculator)
    private static let tracePrefixes = [
        "기본급": "기본급 ", "주휴수당": "주휴수당 ", "연장근로수당": "연장 가산 ", "야간근로수당": "야간 가산 ",
        "휴일근로수당": "휴일 가산 ",
    ]

    static func employee(_ workplace: Workplace, id: String) -> Employee? {
        workplace.employees?.first { "\($0.persistentModelID)" == id }
    }

    static func state(_ workplace: Workplace, employeeID: String, year: Int, month: Int,
                      context: ModelContext) throws -> PayrollBreakdownState? {
        guard let slip = try SoloPayroll.slip(workplace, employeeID: employeeID, year: year, month: month, context: context)
        else { return nil }
        let terms = employee(workplace, id: employeeID).flatMap {
            Self.terms(of: $0, year: year, month: month, closedAt: slip.closedAt)
        }
        return state(slip, year: year, month: month, terms: terms)
    }

    /// 계산에 쓴 근로조건(MonthlyPayrollUseCase.calculate와 같은 날 기준). 확정한 달은 확정 뒤에 넣은 조건을 빼고 고른다.
    static func terms(of employee: Employee, year: Int, month: Int, closedAt: Date?) -> WorkTerms? {
        let monthEnd = SeoulDayKey.make(year: year, month: month, day: SeoulDayKey.daysInMonth(year: year, month: month))
        let known = employee.termsInCreationOrder.filter { terms in closedAt.map { terms.createdAt <= $0 } ?? true }
        let pick = { (day: Int) in WorkTermsPicker.pick(known, on: day) { $0.effectiveFromDayKey } }
        return pick(min(monthEnd, employee.leaveDayKey ?? monthEnd)) ?? pick(.max)
    }

    static func state(_ slip: SoloPayroll.Slip, year: Int, month: Int, terms: WorkTerms?) -> PayrollBreakdownState {
        let draft = slip.draft
        return PayrollBreakdownState(
            title: "\(slip.name) \u{00B7} \(month)월 급여",
            netPayText: PumFormat.amount(draft.netPay) + "원",
            statusText: slip.isClosed ? "확정" : "마감 전",
            isConfirmed: slip.isClosed,
            workTitle: "근무기록 \(draft.workDays)일 \u{00B7} \(PayrollText.duration(draft.workedMinutes))",
            workDetail: terms.map { termsText($0) },
            payLines: payLines(draft),
            grossText: PumFormat.amount(draft.grossPay),
            deductionTotalText: PumFormat.amount(draft.totalDeduction),
            deductionLines: draft.deductionItems.isEmpty ? [] : [
                .init(title: withholdingTitle, detail: withholdingDetail,
                      amountText: PumFormat.deduction(draft.totalDeduction), isDeduction: true),
            ],
            basisText: "계산 기준 \(year)년 \u{00B7} 최저임금 \(PumFormat.amount(MinimumWage.hourly(year: year)))원",
            showsMethodLink: false)
    }

    /// 주휴수당이 없는 이유가 「주 15시간 미만」이면 숨기지 않고 기본급 다음에 보인다(1bc)
    private static func payLines(_ draft: PayslipDraft) -> [PayrollBreakdownState.Line] {
        var lines = draft.payItems.map {
            PayrollBreakdownState.Line(title: $0.name, detail: formula(for: $0.name, in: draft.traceLines),
                                       amountText: PumFormat.amount($0.amount))
        }
        let hasHolidayPay = draft.payItems.contains { $0.name == "주휴수당" }
        if !hasHolidayPay, draft.traceLines.contains(where: { $0.contains(PayrollCalculator.underWeeklyThresholdNote) }) {
            let notEligible = PayrollBreakdownState.Line(title: "주휴수당", detail: notEligibleDetail,
                                                         amountText: PumFormat.amount(0), isMuted: true)
            lines.insert(notEligible, at: min(1, lines.count))
        }
        return lines
    }

    /// 「기본급 82시간 30분 × 12,000원 = 990,000원」 → 「82시간 30분 × 12,000원」
    static func formula(for item: String, in trace: [String]) -> String? {
        guard let prefix = tracePrefixes[item], let line = trace.first(where: { $0.hasPrefix(prefix) }) else { return nil }
        let body = line.dropFirst(prefix.count)
        guard let result = body.range(of: " = ", options: .backwards) else { return String(body) }
        return String(body[..<result.lowerBound])
    }

    /// 「시급 10,320원 · 월–금 09:00 – 18:00」
    static func termsText(_ terms: WorkTerms) -> String {
        let wage = terms.wageType == .monthly ? "월급" : "시급"
        let hours = PumFormat.timeRange(SoloFormat.clock(terms.startMinute), SoloFormat.clock(terms.endMinute))
        return "\(wage) \(PumFormat.amount(terms.amount))원 \u{00B7} \(SoloFormat.weekdays(terms.workWeekdays)) \(hours)"
    }
}
