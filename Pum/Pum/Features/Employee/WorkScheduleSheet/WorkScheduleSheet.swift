// UI-IOS-27h · DEC-038 — 근무 요일 · 시간 시트 내용(20c · 20e). 시트 판 · 막 · 모션은 공통 C9(`pumBottomSheet`).
// 시각 고르기는 원문에 화면이 없어 줄 아래에 공통 시간 휠(C13)을, 휴게는 20f와 같은 시스템 메뉴를 쓴다.
import SwiftUI

struct WorkScheduleSheet: View {
    let name: String
    /// 시트 아래 한 줄(20e 「다음 달 1일부터 적용돼요」)
    let note: String?
    @State private var state: WorkScheduleSheetState
    var onCancel: () -> Void
    var onConfirm: (WorkSchedule) -> Void

    /// 요일 동그라미 지름(원문 42)
    @ScaledMetric(relativeTo: .callout) private var chipSize: CGFloat = 42

    init(name: String, schedule: WorkSchedule, note: String? = nil,
         onCancel: @escaping () -> Void = {}, onConfirm: @escaping (WorkSchedule) -> Void = { _ in }) {
        self.name = name
        self.note = note
        _state = State(initialValue: WorkScheduleSheetState(schedule: schedule))
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PumTokens.Space.s14) { // 원문 gap 14
            header
            weekdayChips
            timeCard
            weeklyCard
            if let note {
                Text(note).pumText(.caption).foregroundStyle(PumColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, PumTokens.Space.s2)
            }
            PumSheetActions(isConfirmEnabled: state.canConfirm, onCancel: onCancel) { onConfirm(state.schedule) }
        }
        .padding(.horizontal, PumTokens.Size.screenPad)
        .padding(.bottom, PumTokens.Space.s16)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: PumTokens.Space.s2) {
            Text(WorkScheduleSheetState.title).pumText(.title3, weight: .bold).foregroundStyle(PumColor.textPrimary) // 20px 700
                .accessibilityAddTraits(.isHeader)
            if !name.isEmpty {
                Text(name).pumText(.footnote).foregroundStyle(PumColor.textSecondary) // 13px
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, PumTokens.Space.s2)
    }

    // MARK: 요일

    private var weekdayChips: some View {
        let days = PumTimePickerStyle.weekdays
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { // 원문 space-between
                ForEach(days, id: \.id) { day in
                    if day.id != days.first?.id { Spacer(minLength: PumTokens.Space.s4) }
                    weekdayChip(day)
                }
            }
            VStack(alignment: .leading, spacing: PumTokens.Space.s8) { // 넘치면 4 + 3 두 줄
                HStack(spacing: PumTokens.Space.s8) { ForEach(days.prefix(4), id: \.id) { weekdayChip($0) } }
                HStack(spacing: PumTokens.Space.s8) { ForEach(days.dropFirst(4), id: \.id) { weekdayChip($0) } }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(WorkScheduleSheetState.weekdaysTitle))
    }

    private func weekdayChip(_ day: (id: Int, short: String, long: String)) -> some View {
        let isOn = state.schedule.weekdays.contains(day.id)
        return Button { state.toggle(weekday: day.id) } label: {
            Text(day.short).pumText(.callout, weight: .semibold) // 15px 600
                .foregroundStyle(isOn ? Color.white : PumTokens.ColorToken.gray800)
                .frame(width: chipSize, height: chipSize)
                .background(isOn ? PumColor.surfaceInverse : PumColor.surfaceCard, in: Circle())
                .overlay { if !isOn { Circle().strokeBorder(PumColor.borderHairline, lineWidth: 1) } }
                .frame(minHeight: PumTokens.Size.tapMin)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(day.long))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: 출근 · 퇴근 · 휴게

    private var timeCard: some View {
        PumCard {
            timeRow(WorkScheduleSheetState.startTitle, field: .start, minutes: $state.schedule.startMinute)
            divider
            timeRow(WorkScheduleSheetState.endTitle, field: .end, minutes: $state.schedule.endMinute)
            divider
            breakRow
        }
    }

    @ViewBuilder
    private func timeRow(_ title: String, field: WorkScheduleSheetState.TimeField, minutes: Binding<Int>) -> some View {
        Button { state.toggle(field) } label: {
            rowLabel(title, value: PumTimeWheelMath.clockText(minutes.wrappedValue))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(title), \(PumTimeWheelMath.spokenText(minutes.wrappedValue))"))
        .accessibilityAddTraits(.isButton)
        if state.openField == field {
            PumTimeWheel(title: title, minutes: minutes)
                .padding(.horizontal, PumTokens.Space.s16)
                .padding(.bottom, PumTokens.Space.s12)
        }
    }

    private var breakRow: some View {
        Menu {
            Picker(WorkScheduleSheetState.breakTitle, selection: $state.schedule.breakMinutes) {
                ForEach(PumTimePickerStyle.breakChoices, id: \.minutes) { Text($0.title).tag($0.minutes) }
            }
        } label: {
            rowLabel(WorkScheduleSheetState.breakTitle, detail: WorkScheduleSheetState.breakHint, value: state.breakText)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([WorkScheduleSheetState.breakTitle, state.breakText, WorkScheduleSheetState.breakHint]
            .joined(separator: ", ")))
        .accessibilityAddTraits(.isButton)
    }

    private func rowLabel(_ title: String, detail: String? = nil, value: String) -> some View {
        HStack(spacing: PumTokens.Space.s12) {
            VStack(alignment: .leading, spacing: PumTokens.Space.s2) {
                Text(title).pumText(.callout, weight: .semibold).foregroundStyle(PumColor.textPrimary) // 15px 600
                if let detail {
                    Text(detail).pumText(.caption).foregroundStyle(PumColor.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(value).pumText(.callout, weight: .semibold).foregroundStyle(PumColor.textPrimary)
                .monospacedDigit()
            Image(systemName: "chevron.right").pumText(.callout, weight: .semibold)
                .foregroundStyle(PumColor.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, PumTokens.Size.rowPadX)
        .padding(.vertical, PumTokens.Size.rowPadY)
        .frame(minHeight: PumTokens.Size.tapMin)
        .contentShape(Rectangle())
    }

    /// 원문 줄 아래 1px — 카드 끝까지
    private var divider: some View {
        Rectangle().fill(PumColor.borderHairline).frame(height: 1)
    }

    // MARK: 주 소정근로시간

    private var weeklyCard: some View {
        let title = Text(WorkScheduleSheetState.weeklyTitle).pumText(.callout, weight: .regular) // 14px 400
            .foregroundStyle(PumColor.textSecondary)
        let value = Text(state.weeklyText).pumText(.callout, weight: .semibold).foregroundStyle(PumColor.textPrimary)
        return PumCard {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: PumTokens.Space.s8) { title; Spacer(minLength: 0); value }
                VStack(alignment: .leading, spacing: PumTokens.Space.s2) { title; value }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, PumTokens.Space.s12) // 원문 padding 12 16
            .padding(.horizontal, PumTokens.Space.s16)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("27h") {
    Color.clear.pumBottomSheet(isPresented: .constant(true)) {
        WorkScheduleSheet(name: "김하늘", schedule: .init(weekdays: [1, 3, 5, 6], startMinute: 1020, endMinute: 1320, breakMinutes: 30),
                          note: WorkScheduleSheetState.nextMonthNote)
    }
}
