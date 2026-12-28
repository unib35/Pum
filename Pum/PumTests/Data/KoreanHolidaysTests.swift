// #516 — 급여일은 다음 달 그날, 주말 · 공휴일이면 앞 영업일(DEC-039)
import Foundation
import Testing
@testable import Pum

@MainActor
struct KoreanHolidaysTests {
    @Test func 월력요항_공휴일() {
        #expect(KoreanHolidays.isHoliday(20261009))   // 한글날
        #expect(KoreanHolidays.isHoliday(20260501))   // 노동절(2026년부터)
        #expect(KoreanHolidays.isHoliday(20260603))   // 전국동시지방선거
        #expect(KoreanHolidays.isHoliday(20260817))   // 광복절 대체공휴일
        #expect(KoreanHolidays.isHoliday(20270209))   // 설날 대체공휴일
        #expect(KoreanHolidays.isHoliday(20270513))   // 부처님오신날
        #expect(!KoreanHolidays.isHoliday(20261008))
        #expect(!KoreanHolidays.isHoliday(20260929))
    }

    @Test func 표에_없는_해는_양력_고정_공휴일만() {
        #expect(KoreanHolidays.isHoliday(20281225))
        #expect(KoreanHolidays.isHoliday(20280301))
        #expect(!KoreanHolidays.isHoliday(20280302))
    }

    @Test func 주말과_공휴일이면_앞_영업일() {
        #expect(KoreanHolidays.businessDay(onOrBefore: 20261008) == 20261008)
        #expect(KoreanHolidays.businessDay(onOrBefore: 20261010) == 20261008) // 토 → 한글날(금) → 목
        #expect(KoreanHolidays.businessDay(onOrBefore: 20270209) == 20270205) // 설 연휴 · 대체공휴일 → 금
        #expect(KoreanHolidays.businessDay(onOrBefore: 20270301) == 20270226) // 3·1절(월) → 금
    }

    @Test func 지급일은_다음_달_그날에서_앞_영업일() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        #expect(workplace.payDayKey(year: 2026, month: 9) == 20261008)
        try store.workplaces.update(workplace) { $0.payday = 25 }
        #expect(workplace.payDayKey(year: 2026, month: 10) == 20261125)
        #expect(workplace.payDayKey(year: 2026, month: 9) == 20261023)   // 10월 25일 일요일
        try store.workplaces.update(workplace) { $0.payday = 31 }
        #expect(workplace.payDayKey(year: 2026, month: 1) == 20260227)   // 2월 28일 토요일
        #expect(workplace.payDayKey(year: 2026, month: 12) == 20270129)  // 1월 31일 일요일
    }
}
