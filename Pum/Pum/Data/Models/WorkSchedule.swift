import Foundation

/// 근무 요일 · 시간 한 벌. 시각은 그날 0시부터의 분이고, 퇴근이 출근보다 이르면 다음 날이다.
nonisolated struct WorkSchedule: Equatable, Sendable {
    /// 1 = 월 … 7 = 일
    var weekdays: Set<Int>
    var startMinute: Int
    var endMinute: Int
    var breakMinutes: Int

    var dailyMinutes: Int {
        let minutesPerDay = 24 * 60
        let span = (endMinute - startMinute + minutesPerDay) % minutesPerDay
        return max(0, span - breakMinutes)
    }

    /// 주 소정근로시간
    var weeklyMinutes: Int { weekdays.count * dailyMinutes }
}

extension WorkSchedule {
    @MainActor init(_ terms: WorkTerms) {
        self.init(weekdays: terms.workWeekdays, startMinute: terms.startMinute,
                  endMinute: terms.endMinute % (24 * 60), breakMinutes: terms.breakMinutes)
    }
}
