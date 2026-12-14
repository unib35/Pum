// UI-IOS-1ba · 1bc · REQ-070 · REQ-071 · DEC-040 — 직원별 급여 계산 내역: 근무기록 → 지급 항목 → 공제 → 실지급액
// 색: 초록 = 확정, 빨강 = 공제, 흐림 = 대상 아님(0원). 금액 · 계산식은 받은 값 그대로.
import SwiftUI

struct PayrollBreakdownView: View {
    private static let linkHitPad = (PumTokens.Size.tapMin - PumTokens.FontToken.caption.size) / 2

    var state: PayrollBreakdownState = .sample
    var onBack: () -> Void = {}
    /// nil이면 근무기록 줄을 누를 수 없다(직원을 지운 확정 명세서)
    var onWorkRecords: (() -> Void)? = {}
    var onPreviewPayslip: () -> Void = {}
    var onMethod: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            PumNavHeader(title: state.title, onBack: onBack)
                .padding(.horizontal, PumTokens.Size.screenPad)
            ScrollView {
                VStack(spacing: PumTokens.Space.s12) { // 원문 블록 사이 12
                    summaryCard
                    section("근무에서 금액까지") { payCard }
                    if !state.deductionLines.isEmpty {
                        section("공제") { lines(state.deductionLines) }
                    }
                    if let cost = state.employerCost {
                        section("사장님 부담", note: "직원에게는 보이지 않아요") {
                            lines(cost.lines)
                            divider
                            totalRow(cost.total)
                        }
                    }
                    footer
                }
                .padding(.horizontal, PumTokens.Size.screenPad)
                .padding(.top, PumTokens.Space.s12)
                .padding(.bottom, PumTokens.Space.s12)
            }
        }
        .background(PumColor.bgApp)
    }

    // MARK: 실지급액

    private var summaryCard: some View {
        PumCard {
            VStack(alignment: .leading, spacing: PumTokens.Space.s2) { // 원문 줄 사이 2
                HStack(alignment: .firstTextBaseline) {
                    Text("실지급액").pumText(.caption, weight: .regular).foregroundStyle(PumColor.textSecondary)
                    Spacer(minLength: PumTokens.Space.s8)
                    Text(state.statusText).pumText(.caption2, weight: .semibold) // 11px 600
                        .foregroundStyle(state.isConfirmed ? PumColor.statusDone : PumColor.textSecondary)
                }
                // 26px 700 → title2(24): 28보다 가깝다(DEC-005)
                Text(state.netPayText).pumText(.title2, weight: .bold).foregroundStyle(PumColor.textPrimary)
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(state.summaryText).pumText(.caption, weight: .regular).foregroundStyle(PumColor.textSecondary)
            }
            .padding(.vertical, PumTokens.Space.s14) // 원문 padding 14 16
            .padding(.horizontal, PumTokens.Space.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(state.accessibilitySummary))
        }
    }

    // MARK: 근무에서 금액까지

    @ViewBuilder private var payCard: some View {
        workRow
        divider
        lines(state.payLines)
        divider
        totalRow(.init(title: "지급 합계", amountText: state.grossText))
    }

    @ViewBuilder private var workRow: some View {
        if let onWorkRecords {
            Button(action: onWorkRecords) { workLabel(showsChevron: true) }
                .buttonStyle(.plain)
                .accessibilityHint(Text("근무기록을 봐요"))
        } else {
            workLabel(showsChevron: false)
        }
    }

    private func workLabel(showsChevron: Bool) -> some View {
        HStack(spacing: PumTokens.Space.s12) {
            VStack(alignment: .leading, spacing: PumTokens.Space.s2) {
                Text(state.workTitle).pumText(.body, weight: .semibold).foregroundStyle(PumColor.textPrimary)
                if let detail = state.workDetail {
                    Text(detail).pumText(.caption, weight: .regular).foregroundStyle(PumColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(PumColor.textDisabled)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, PumTokens.Space.s10) // 원문 padding 10 16
        .padding(.horizontal, PumTokens.Space.s16)
        .frame(maxWidth: .infinity, minHeight: PumTokens.Size.tapMin, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: 줄

    private func lines(_ items: [PayrollBreakdownState.Line]) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { i, line in
            if i > 0 { divider }
            lineRow(line)
        }
    }

    private func lineRow(_ line: PayrollBreakdownState.Line) -> some View {
        row(line, titleStyle: (.regular, PumTokens.ColorToken.gray800), amountWeight: .semibold)
    }

    private func totalRow(_ line: PayrollBreakdownState.Line) -> some View {
        row(line, titleStyle: (.semibold, PumColor.textPrimary), amountWeight: .bold)
    }

    private func row(_ line: PayrollBreakdownState.Line, titleStyle: (weight: Font.Weight, color: Color),
                     amountWeight: Font.Weight) -> some View {
        HStack(spacing: PumTokens.Space.s12) {
            VStack(alignment: .leading, spacing: PumTokens.Space.s2) {
                Text(line.title).pumText(.body, weight: titleStyle.weight).foregroundStyle(titleStyle.color)
                if let detail = line.detail {
                    Text(detail).pumText(.caption, weight: .regular).foregroundStyle(PumColor.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(line.amountText).pumText(.body, weight: amountWeight).foregroundStyle(amountColor(line))
                .lineLimit(1).fixedSize()
        }
        .padding(.vertical, PumTokens.Space.s10)
        .padding(.horizontal, PumTokens.Space.s16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(spoken(line)))
    }

    private func amountColor(_ line: PayrollBreakdownState.Line) -> Color {
        if line.isDeduction { return PumColor.statusDanger }
        return line.isMuted ? PumColor.textTertiary : PumColor.textPrimary
    }

    private func spoken(_ line: PayrollBreakdownState.Line) -> String {
        let amount = line.amountText.replacingOccurrences(of: "\u{2212}", with: "")
        let value = line.isDeduction ? "공제 \(amount)원" : (amount.hasSuffix("원") ? amount : "\(amount)원")
        return [line.title, line.detail, value].compactMap { $0 }.joined(separator: ", ")
    }

    /// 원문 줄 아래 1px — 카드 끝까지
    private var divider: some View {
        Rectangle().fill(PumColor.borderHairline).frame(height: 1)
    }

    // MARK: 묶음 · 아래 줄

    private func section<Content: View>(_ title: String, note: String? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: PumTokens.Space.s6) { // 원문 제목과 카드 사이 6
            HStack(alignment: .firstTextBaseline) {
                Text(title).pumText(.caption, weight: .bold).foregroundStyle(PumColor.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: PumTokens.Space.s8)
                if let note {
                    Text(note).pumText(.caption2, weight: .regular).foregroundStyle(PumColor.textTertiary)
                }
            }
            .padding(.horizontal, PumTokens.Space.s4)
            PumCard { content() }
        }
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                basis
                Spacer(minLength: PumTokens.Space.s8)
                links
            }
            VStack(alignment: .leading, spacing: PumTokens.Space.s6) {
                basis
                links
            }
        }
        .padding(.horizontal, PumTokens.Space.s4)
    }

    private var basis: some View {
        Text(state.basisText).pumText(.caption, weight: .regular).foregroundStyle(PumColor.textSecondary)
    }

    private var links: some View {
        HStack(spacing: PumTokens.Space.s14) { // 원문 gap 14
            link("명세서 미리보기", action: onPreviewPayslip)
            if state.showsMethodLink { link("계산 방법", action: onMethod) }
        }
    }

    private func link(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).pumText(.caption, weight: .semibold).foregroundStyle(PumColor.accent)
                // 누름 44 유지, 배치는 글자 높이만
                .padding(.vertical, Self.linkHitPad)
                .contentShape(Rectangle())
                .padding(.vertical, -Self.linkHitPad)
        }
        .buttonStyle(.plain)
    }
}

#Preview("1ba") { PayrollBreakdownView() }
#Preview("1bc · 주휴 대상 아님") { PayrollBreakdownView(state: .sampleNotEligible) }
#Preview("1ba · 큰 글자") { PayrollBreakdownView().dynamicTypeSize(.accessibility2) }
