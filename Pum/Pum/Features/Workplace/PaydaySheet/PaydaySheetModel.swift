// UI-IOS-24g · DEC-039 — 급여일 선택 시트 값. 급여일은 다음 달 그날(31 = 말일), 주말 · 공휴일이면 앞 영업일.
import Foundation

nonisolated struct PaydaySheetState: Equatable, Sendable {
    static let lastDay = 31
    /// 원문 자주 쓰는 날짜: 매월 10일 · 25일 · 말일
    static let quickDays = [10, 25, lastDay]
    /// 「다른 날짜 고르기」 휠 — 말일은 위 줄에 있다
    static let otherDays = Array(1..<lastDay)

    static let title = "급여일"
    static let subtitle = "매달 이 날짜에 지급해요 \u{00B7} 휴일이면 앞 영업일"
    /// 모든 급여일이 다음 달에 주는 날이라 설명은 하나(사용자 결정 2026-12-19)
    static let periodText = "전월 1일 \u{2013} 말일 근무분"
    static let otherTitle = "다른 날짜 고르기"
    static let note = "급여일을 바꾸면 아직 확정하지 않은 급여부터 적용돼요. 이미 확정된 급여는 그대로예요."

    var payday: Int
    var isPickingOther: Bool

    init(payday: Int) {
        self.payday = min(max(payday, 1), Self.lastDay)
        isPickingOther = !Self.quickDays.contains(self.payday)
    }

    /// 「매월 10일」 · 「매월 말일」
    static func text(_ day: Int) -> String { day >= lastDay ? "매월 말일" : "매월 \(day)일" }

    func isSelected(_ day: Int) -> Bool { !isPickingOther && payday == day }

    mutating func select(_ day: Int) {
        payday = day
        isPickingOther = false
    }

    mutating func pickOther() {
        isPickingOther = true
        payday = min(payday, Self.otherDays.last ?? payday)
    }
}
