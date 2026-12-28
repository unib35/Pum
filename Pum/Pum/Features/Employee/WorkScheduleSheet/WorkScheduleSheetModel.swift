// UI-IOS-27h · DEC-038 — 근무 요일 · 시간 시트 값(20c · 20e)
import Foundation

nonisolated struct WorkScheduleSheetState: Equatable, Sendable {
    enum TimeField: Equatable, Sendable { case start, end }

    static let title = "근무 요일 · 시간"
    static let weekdaysTitle = "근무 요일"
    static let startTitle = "출근"
    static let endTitle = "퇴근"
    static let breakTitle = "휴게"
    static let breakHint = "4시간 이상 근무하면 30분 이상"
    static let weeklyTitle = "주 소정근로시간"
    static let eligibleText = "주휴수당 대상"
    /// 원문에 없는 상태 — 1bc 「대상 아님」과 같은 말
    static let notEligibleText = "주휴수당 대상 아님"
    static let nextMonthNote = "다음 달 1일부터 적용돼요"

    var schedule: WorkSchedule
    /// 휠을 펼친 줄
    private(set) var openField: TimeField?

    init(schedule: WorkSchedule) { self.schedule = schedule }

    var canConfirm: Bool { schedule.weeklyMinutes > 0 }

    /// 「18시간 · 주휴수당 대상」
    var weeklyText: String {
        let minutes = schedule.weeklyMinutes
        guard minutes > 0 else { return "0시간" }
        let isEligible = minutes >= PayrollCalculator.weeklyHolidayThresholdMinutes
        return "\(PumTimeWheelMath.durationText(minutes: minutes)) · \(isEligible ? Self.eligibleText : Self.notEligibleText)"
    }

    var breakText: String {
        schedule.breakMinutes == 0 ? "없음" : PumTimeWheelMath.durationText(minutes: schedule.breakMinutes)
    }

    mutating func toggle(weekday: Int) {
        schedule.weekdays.formSymmetricDifference([weekday])
    }

    mutating func toggle(_ field: TimeField) {
        openField = openField == field ? nil : field
    }
}
