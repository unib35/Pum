// UI-IOS-24g · DEC-039 — 급여일 선택 시트 내용(2i · 4c). 시트 판 · 막 · 모션은 공통 C9(`pumBottomSheet`).
import SwiftUI

struct PaydaySheet: View {
    @State private var state: PaydaySheetState
    var onCancel: () -> Void
    var onConfirm: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    init(payday: Int, onCancel: @escaping () -> Void = {}, onConfirm: @escaping (Int) -> Void = { _ in }) {
        _state = State(initialValue: PaydaySheetState(payday: payday))
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PumTokens.Space.s14) { // 원문 gap 14
            header
            PumCard { options }
            Text(PaydaySheetState.note).pumText(.caption).foregroundStyle(PumColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, PumTokens.Space.s2)
            buttons
        }
        .padding(.horizontal, PumTokens.Size.screenPad)
        .padding(.bottom, PumTokens.Space.s16)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: PumTokens.Space.s2) {
            Text(PaydaySheetState.title).pumText(.title3, weight: .bold).foregroundStyle(PumColor.textPrimary) // 20px 700
                .accessibilityAddTraits(.isHeader)
            Text(PaydaySheetState.subtitle).pumText(.footnote).foregroundStyle(PumColor.textSecondary) // 13px
        }
        .padding(.horizontal, PumTokens.Space.s2)
    }

    // MARK: 고르기

    @ViewBuilder private var options: some View {
        let count = PaydaySheetState.quickDays.count + 1
        ForEach(Array(PaydaySheetState.quickDays.enumerated()), id: \.element) { i, day in
            optionRow(PaydaySheetState.text(day), detail: PaydaySheetState.periodText, isOn: state.isSelected(day),
                      index: i, count: count) { state.select(day) }
            divider
        }
        optionRow(PaydaySheetState.otherTitle, detail: nil, isOn: state.isPickingOther,
                  index: count - 1, count: count) { state.pickOther() }
        if state.isPickingOther {
            divider
            Picker(PaydaySheetState.title, selection: $state.payday) {
                ForEach(PaydaySheetState.otherDays, id: \.self) { Text(PaydaySheetState.text($0)).tag($0) }
            }
            .pickerStyle(.wheel)
        }
    }

    private func optionRow(_ title: String, detail: String?, isOn: Bool, index: Int, count: Int,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: PumTokens.Space.s12) {
                PumRadioMark(isOn: isOn)
                VStack(alignment: .leading, spacing: PumTokens.Space.s2) {
                    // 16px 600 → headline(17) 굵기 600
                    Text(title).pumText(.headline, weight: .semibold).foregroundStyle(PumColor.textPrimary)
                    if let detail {
                        Text(detail).pumText(.caption).foregroundStyle(PumColor.textSecondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, PumTokens.Space.s12) // 원문 padding 12 16
            .padding(.horizontal, PumTokens.Space.s16)
            .frame(minHeight: PumTokens.Size.tapMin)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([title, detail, "\(count)개 중 \(index + 1)번째"].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    /// 원문 줄 아래 1px — 카드 끝까지
    private var divider: some View {
        Rectangle().fill(PumColor.borderHairline).frame(height: 1)
    }

    // MARK: 취소 · 확인 (원문 1 : 2, 사이 10)

    @ViewBuilder private var buttons: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: PumTokens.Space.s8) {
                confirmButton
                cancelButton
            }
        } else {
            GeometryReader { geo in
                let gap = PumTokens.Space.s10
                let unit = (geo.size.width - gap) / 3
                HStack(spacing: gap) {
                    cancelButton.frame(width: unit)
                    confirmButton.frame(width: unit * 2)
                }
            }
            .frame(height: PumTokens.Size.buttonH)
        }
    }

    private var cancelButton: some View {
        PumButton(title: "취소", kind: .outlineLight, action: onCancel)
    }

    private var confirmButton: some View {
        PumButton(title: "확인", kind: .primary) { onConfirm(state.payday) }
    }
}

#Preview("24g") {
    Color.clear.pumBottomSheet(isPresented: .constant(true)) { PaydaySheet(payday: 10) }
}

#Preview("24g · 다른 날짜") {
    Color.clear.pumBottomSheet(isPresented: .constant(true)) { PaydaySheet(payday: 5) }
}
