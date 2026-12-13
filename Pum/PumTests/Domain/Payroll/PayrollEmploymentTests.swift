// #497 — 재직 기간(입사일 · 퇴사일) 밖의 근무 · 주휴수당
// 달력: 2026-10-01 = 목요일, 10-14 · 10-21 · 10-28 = 수요일, 10-31 = 토요일.
import Testing
@testable import Pum

private func d(_ month: Int, _ day: Int) -> PayrollDate { PayrollDate(2026, month, day) }

private let weekdays: Set<PayrollWeekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]

/// 월–금 9:00–18:00(휴게 1시간), 시급 10,000원
private func input(hire: PayrollDate, leave: PayrollDate? = nil, records: [PayrollWorkRecord]) -> PayrollInput {
    PayrollInput(workplace: PayrollWorkplace(isFiveOrMore: false, deduction: .none),
                 period: PayrollPeriod(year: 2026, month: 10),
                 terms: PayrollWorkTerms(wage: .hourly(10_000), scheduledWeekdays: weekdays, dailyScheduledMinutes: 480),
                 records: records,
                 employment: PayrollEmployment(hire: hire, leave: leave))
}

/// 10월 그 날짜들 중 평일 하루 8시간
private func octoberWorkDays(_ days: ClosedRange<Int>) -> [PayrollWorkRecord] {
    days.map { d(10, $0) }.filter { $0.weekday <= .friday }
        .map { PayrollWorkRecord(date: $0, startMinute: 540, endMinute: 1080, breakMinutes: 60) }
}

struct PayrollEmploymentTests {
    @Test func 입사_전_주는_주휴수당이_없다() {
        let r = PayrollCalculator.calculate(input(hire: d(10, 31), records: []))
        #expect(r.weeklyHolidayWeeks == 0)
        #expect(r.weeklyHolidayPay == 0)
        #expect(r.grossPay == 0)
        #expect(r.traceText.contains("10월 5일(월)–10월 11일(일) 주: 재직 기간 밖 — 주휴수당 없음"))
        #expect(r.traceText.contains("10월 26일(월)–11월 1일(일) 주: 재직 기간 밖 — 주휴수당 없음"))
    }

    @Test func 입사_전_근무_기록은_계산하지_않는다() {
        let r = PayrollCalculator.calculate(input(hire: d(10, 31), records: octoberWorkDays(1...1)))
        #expect(r.basePay == 0)
        #expect(r.workDays == 0)
        #expect(r.workedMinutes == 0)
        #expect(r.traceText.contains("재직 기간 밖 근무 1일 — 계산에서 뺌"))
    }

    @Test func 주_중간_입사는_재직한_소정근로만큼_주휴수당() {
        // 10/12–18 주: 수–금 24시간, 10/19–25 주: 40시간 → (24 + 40) ÷ 40 × 8 = 12.8시간
        let r = PayrollCalculator.calculate(input(hire: d(10, 14), records: octoberWorkDays(14...30)))
        #expect(r.weeklyHolidayWeeks == 2)
        #expect(r.weeklyHolidayPay == 128_000)
        #expect(r.basePay == 13 * 8 * 10_000)
        #expect(r.traceText.contains("10월 12일(월)–10월 18일(일) 주: 재직 기간 안 소정근로 24시간만 계산"))
        #expect(r.traceText.contains("주휴수당 2주 · 재직 기간 안 주 소정근로 합 64시간 ÷ 40 × 8 × 10,000원 = 128,000원"))
    }

    @Test func 주_중간_퇴사는_재직한_소정근로만큼_퇴사_뒤_결근은_보지_않는다() {
        // 9/28 · 10/5 · 10/12 주 40시간씩 + 10/19–25 주 월–수 24시간 = 144시간 → 28.8시간
        let records = octoberWorkDays(1...21) + [.absent(d(10, 22))]
        let r = PayrollCalculator.calculate(input(hire: d(1, 1), leave: d(10, 21), records: records))
        #expect(r.weeklyHolidayWeeks == 4)
        #expect(r.weeklyHolidayPay == 288_000)
    }

    @Test func 퇴사한_주는_일요일이_다음_달이어도_퇴사한_달에_준다() {
        // 10/26–11/1 주에 10/28(수) 퇴사: 월–수 24시간을 10월에. 4주 × 40 + 24 = 184시간 → 36.8시간
        let r = PayrollCalculator.calculate(input(hire: d(1, 1), leave: d(10, 28), records: octoberWorkDays(1...28)))
        #expect(r.weeklyHolidayWeeks == 5)
        #expect(r.weeklyHolidayPay == 368_000)
    }

    @Test func 재직_기간을_다_채운_주는_기존_근거_문장() {
        let r = PayrollCalculator.calculate(input(hire: d(1, 1), records: octoberWorkDays(1...30)))
        #expect(r.weeklyHolidayWeeks == 4)
        #expect(r.traceText.contains("주휴수당 4주 × 주 소정근로 40시간 ÷ 40 × 8 × 10,000원 = 320,000원"))
    }
}
