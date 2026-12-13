import Foundation
import SwiftData

/// UI-IOS-19a · 19b · DEC-035 — 새해 최저임금에 맞춰 직원을 나누고, 새 금액을 1월 1일부터 적용한다.
/// 기존 근로조건은 고치지 않고 1월 1일부터의 근로조건을 새로 더한다.
struct WageYearTransitionUseCase {
    let employees: EmployeeRepository
    let workDays: WorkDayRepository
    let payroll: PayrollRepository
    var now: () -> Date = { .now }

    func plan(_ workplace: Workplace, today: Int) throws -> SoloWageTransition.Plan {
        let year = SoloWageTransition.targetYear(today: today)
        return SoloWageTransition.plan(try employees.list(in: workplace, includeLeft: true), year: year)
    }

    /// `amounts`: 직원 id → 새 시급 또는 월급(원)
    func apply(_ workplace: Workplace, amounts: [String: Int], year: Int) throws {
        let all = try employees.list(in: workplace, includeLeft: true)
        for (employee, terms) in SoloWageTransition.targets(all, year: year) {
            guard let amount = amounts["\(employee.persistentModelID)"], amount != terms.amount else { continue }
            try employees.addTerms(WorkTerms(
                effectiveFromDayKey: SoloWageTransition.startDay(of: employee, year: year),
                wageType: terms.wageType, amount: amount,
                workWeekdays: terms.workWeekdays, startMinute: terms.startMinute, endMinute: terms.endMinute,
                breakMinutes: terms.breakMinutes, weeklyHolidayWeekday: terms.weeklyHolidayWeekday,
                createdAt: now()), to: employee)
        }
    }

    /// 그 달 근무를 새 금액으로 다시 계산했을 때 늘어나는 지급 합계(주휴 포함, 원)
    func costDelta(_ workplace: Workplace, amounts: [String: Int], year: Int, month: Int) throws -> Int {
        let monthly = MonthlyPayrollUseCase(employees: employees, workDays: workDays, payroll: payroll, now: now)
        let before = try monthly.calculate(workplace, year: year, month: month)
        let after = try monthly.calculate(workplace, year: year, month: month, fill: false, amounts: amounts)
        return after.map(\.result.grossPay).reduce(0, +) - before.map(\.result.grossPay).reduce(0, +)
    }
}
