import Foundation

/// 관공서 공휴일(대체공휴일 · 선거일 포함) — 급여일을 앞 영업일로 당길 때 쓴다(DEC-039).
/// 출처: 한국천문연구원 월력요항(2026 · 2027), 우주항공청 「2027년 월력요항」(2026.6.29, 노동절 · 제헌절은 2026년부터).
/// 표에 없는 해는 양력 고정 공휴일만 안다 — 해마다 월력요항이 나오면 그 해를 더한다. 임시공휴일은 없다.
enum KoreanHolidays {
    static let table: [Int: Set<Int>] = [
        2026: [
            20260101, 20260216, 20260217, 20260218, 20260301, 20260302, 20260501, 20260505, 20260524, 20260525,
            20260603, 20260606, 20260717, 20260815, 20260817, 20260924, 20260925, 20260926, 20261003, 20261005,
            20261009, 20261225,
        ],
        2027: [
            20270101, 20270206, 20270207, 20270208, 20270209, 20270301, 20270501, 20270503, 20270505, 20270513,
            20270606, 20270717, 20270719, 20270815, 20270816, 20270914, 20270915, 20270916, 20271003, 20271004,
            20271009, 20271011, 20271225, 20271227,
        ],
    ]

    /// 신정 · 삼일절 · 노동절 · 어린이날 · 현충일 · 제헌절 · 광복절 · 개천절 · 한글날 · 성탄절(월 × 100 + 일)
    static let fixedMonthDays: Set<Int> = [101, 301, 501, 505, 606, 717, 815, 1003, 1009, 1225]

    static func isHoliday(_ dayKey: Int) -> Bool {
        if let days = table[SeoulDayKey.year(dayKey)] { return days.contains(dayKey) }
        return fixedMonthDays.contains(dayKey % 10_000)
    }

    static func isBusinessDay(_ dayKey: Int) -> Bool {
        SeoulDayKey.weekday(dayKey) <= 5 && !isHoliday(dayKey)
    }

    /// 그날이 영업일이면 그날, 아니면 그 앞 가장 가까운 영업일
    static func businessDay(onOrBefore dayKey: Int) -> Int {
        var key = dayKey
        while !isBusinessDay(key), let previous = previousDay(key) { key = previous }
        return key
    }

    private static func previousDay(_ dayKey: Int) -> Int? {
        guard let date = SeoulDayKey.date(dayKey),
              let previous = SeoulDayKey.calendar.date(byAdding: .day, value: -1, to: date) else { return nil }
        return SeoulDayKey.from(previous)
    }
}
