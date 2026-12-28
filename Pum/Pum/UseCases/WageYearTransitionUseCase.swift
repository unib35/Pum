import Foundation
import SwiftData

/// UI-IOS-19a · 19b · DEC-035 — 새 금액을 1월 1일부터 적용한다. 직원 분류는 `SoloWageTransition.plan`.
/// 기존 근로조건은 고치지 않고 1월 1일부터의 근로조건을 새로 더한다.
struct WageYearTransitionUseCase {
    enum Failure: Error, Equatable {
        case belowMinimum(employeeID: String)
    }

    let employees: EmployeeRepository
    let workDays: WorkDayRepository
    let payroll: PayrollRepository
    var now: () -> Date = { .now }

    /// `amounts`: 직원 id → 새 시급 또는 월급(원). 최저 미만이면 아무것도 저장하지 않는다
    func apply(_ workplace: Workplace, amounts: [String: Int], year: Int) throws {
        let minimum = MinimumWage.hourly(year: year)
        let changes = SoloWageTransition.targets(try employees.list(in: workplace, includeLeft: true), year: year)
            .compactMap { employee, terms -> (Employee, WorkTerms, Int)? in
                guard let amount = amounts["\(employee.persistentModelID)"], amount != terms.amount else { return nil }
                return (employee, terms, amount)
            }
        if let below = changes.first(where: { $0.2 < WageFloor.amount(minimumHourly: minimum, isMonthly: $0.1.wageType == .monthly) }) {
            throw Failure.belowMinimum(employeeID: "\(below.0.persistentModelID)")
        }
        try employees.inTransaction { // 모두 바뀌거나 아무도 바뀌지 않는다(#501)
            for (employee, old, amount) in changes {
                let start = SoloWageTransition.startDay(of: employee, year: year)
                // 뒤에 시작하기로 한 요일 · 시간(27h)도 옛 금액이면 같이 올린다 — 그날 옛 금액으로 돌아가지 않게
                let upcoming = ChangeWorkScheduleUseCase.upcomingTerms(of: employee, from: start)
                    .filter { $0.dayKey == start || ($0.terms.wageType == old.wageType && $0.terms.amount == old.amount) }
                for (dayKey, terms) in upcoming {
                    try employees.addTerms(WorkTerms(
                        effectiveFromDayKey: dayKey, wageType: terms.wageType, amount: amount,
                        workWeekdays: terms.workWeekdays, startMinute: terms.startMinute, endMinute: terms.endMinute,
                        breakMinutes: terms.breakMinutes, weeklyHolidayWeekday: terms.weeklyHolidayWeekday,
                        createdAt: now()), to: employee)
                }
            }
        }
    }

    /// 인건비 예상 전에 그 달 근무를 근로조건대로 한 번 채운다(화면을 열 때)
    func prepare(_ workplace: Workplace, year: Int, month: Int) throws {
        try monthly.prepare(workplace, year: year, month: month)
    }

    /// 그 달 근무를 새 금액으로 다시 계산했을 때 늘어나는 지급 합계(주휴 포함, 원). 저장소는 바꾸지 않는다
    func costDelta(_ workplace: Workplace, amounts: [String: Int], year: Int, month: Int) throws -> Int {
        let before = try monthly.calculate(workplace, year: year, month: month, fill: false)
        let after = try monthly.calculate(workplace, year: year, month: month, fill: false, amounts: amounts)
        return after.map(\.result.grossPay).reduce(0, +) - before.map(\.result.grossPay).reduce(0, +)
    }

    private var monthly: MonthlyPayrollUseCase {
        MonthlyPayrollUseCase(employees: employees, workDays: workDays, payroll: payroll, now: now)
    }
}
