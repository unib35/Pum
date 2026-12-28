import Foundation

/// UI-IOS-27h · DEC-038 — 바꾼 근무 요일 · 시간을 다음 달 1일부터 적용한다. 이번 달과 금액은 그대로 둔다.
struct ChangeWorkScheduleUseCase {
    let employees: EmployeeRepository
    let workDays: WorkDayRepository
    var today: () -> Int = { SeoulDayKey.from(.now) }
    var now: () -> Date = { .now }

    func execute(_ schedule: WorkSchedule, for employee: Employee) throws {
        let start = Self.startDay(today: today())
        let upcoming = Self.upcomingTerms(of: employee, from: start)
        guard upcoming.contains(where: { WorkSchedule($0.terms) != schedule }) else { return }

        try employees.inTransaction {
            for (dayKey, terms) in upcoming {
                try employees.addTerms(WorkTerms(
                    effectiveFromDayKey: dayKey, wageType: terms.wageType, amount: terms.amount,
                    workWeekdays: schedule.weekdays, startMinute: schedule.startMinute, endMinute: schedule.endMinute,
                    breakMinutes: schedule.breakMinutes, weeklyHolidayWeekday: terms.weeklyHolidayWeekday,
                    createdAt: now()), to: employee)
            }
            try removePrefilledDays(of: employee, from: start)
        }
    }

    /// 다음 달 1일
    static func startDay(today: Int) -> Int {
        let year = SeoulDayKey.year(today), month = SeoulDayKey.month(today)
        return month == 12
            ? SeoulDayKey.make(year: year + 1, month: 1, day: 1)
            : SeoulDayKey.make(year: year, month: month + 1, day: 1)
    }

    /// `start`에 적용되는 조건과 그 뒤에 시작하기로 한 조건(새해 시급 · 나중 입사). 뒤의 것도 바꿔야 그날 옛 시간으로 돌아가지 않는다.
    static func upcomingTerms(of employee: Employee, from start: Int) -> [(dayKey: Int, terms: WorkTerms)] {
        let later = employee.termsInCreationOrder.map(\.effectiveFromDayKey).filter { $0 > start }
        return Set(later + [start]).sorted().compactMap { dayKey in
            guard employee.isEmployed(on: dayKey), let terms = employee.terms(on: dayKey) else { return nil }
            return (dayKey, terms)
        }
    }

    /// 옛 조건으로 미리 채운 예정만 지운다. 그 달을 열면 새 조건으로 다시 채워지고, 사장님이 고친 날은 남는다.
    private func removePrefilledDays(of employee: Employee, from start: Int) throws {
        let prefilled = (employee.workDays ?? []).filter {
            $0.dayKey >= start && $0.status == .scheduled && !employee.isPayrollClosed(on: $0.dayKey)
        }
        for day in prefilled { try workDays.delete(day) }
    }
}
