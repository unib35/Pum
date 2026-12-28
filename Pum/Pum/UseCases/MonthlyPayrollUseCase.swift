import Foundation
import SwiftData

/// 직원 한 명의 그 달 계산.
struct EmployeePayroll {
    let employee: Employee
    let result: PayrollResult
    let wageType: WorkTerms.WageType
}

/// 그 달 급여 — 마감했으면 확정 명세서가 든 달, 아니면 지금 계산한 값
enum MonthPayroll {
    case closed(PayrollMonth)
    case open([EmployeePayroll])
}

/// 저장된 근로조건 · 근무 → 계산 모듈(Domain/Payroll) → 미리 보기 · 근무 마감(확정 명세서 저장).
/// 그 달과 앞 달을 근로조건대로 채운 뒤 계산한다(앞 달은 걸친 주의 주 40시간 · 주휴 판단용).
struct MonthlyPayrollUseCase {
    enum Failure: Error, Equatable {
        /// 등록한 직원이 없다
        case noEmployees
        /// 직원은 있지만 그 달에 재직한 사람이 없다
        case noneEmployed
        /// 이미 마감한 달 — 확정 명세서를 다시 만들지 않는다(#518)
        case alreadyClosed
        /// 재직자인데 근로조건이 없어 계산할 수 없다 — 빼고 확정하지 않는다(#519)
        case missingTerms
    }

    let employees: EmployeeRepository
    let workDays: WorkDayRepository
    let payroll: PayrollRepository
    var now: () -> Date = { .now }

    /// 그 달 계산 전에 그 달과 앞 달을 근로조건대로 채운다(화면을 그리기 전에 한 번).
    func prepare(_ workplace: Workplace, year: Int, month: Int) throws {
        let period = PayrollPeriod(year: year, month: month)
        for employee in try employees.list(in: workplace, includeLeft: true) {
            try fill(employee, period: period)
        }
    }

    /// `fill`이 false면 저장소를 바꾸지 않는다(화면 그리기 중 계산용).
    /// `amounts`(직원 id → 시급 또는 월급)가 있으면 그 금액으로 계산한다(연도 전환 인건비 예상).
    func calculate(_ workplace: Workplace, year: Int, month: Int, fill shouldFill: Bool = true,
                   amounts: [String: Int] = [:]) throws -> [EmployeePayroll] {
        let period = PayrollPeriod(year: year, month: month)
        return try employees.list(in: workplace, includeLeft: true)
            .filter { $0.isEmployed(year: year, month: month) }
            .map { employee in
                guard let terms = Self.terms(of: employee, year: year, month: month)
                else { throw Failure.missingTerms }
                if shouldFill { try fill(employee, period: period) }
                let input = PayrollInput(
                    workplace: PayrollWorkplace(isFiveOrMore: workplace.isFiveOrMore,
                                                deduction: workplace.deduction == .business3_3 ? .business3_3 : .none),
                    period: period, terms: Self.terms(terms, amount: amounts["\(employee.persistentModelID)"]),
                    records: try records(employee, period: period), employment: Self.employment(employee))
                return EmployeePayroll(employee: employee, result: PayrollCalculator.calculate(input), wageType: terms.wageType)
            }
    }

    /// 저장소를 바꾸지 않고 그 달 급여를 읽는다. 못 읽거나 계산할 수 없으면 던진다 — 0원과 섞이지 않게(#519).
    func current(_ workplace: Workplace, year: Int, month: Int) throws -> MonthPayroll {
        if let found = try payroll.findMonth(of: workplace, year: year, month: month), found.isClosed {
            return .closed(found)
        }
        return .open(try calculate(workplace, year: year, month: month, fill: false))
    }

    /// 근무 마감: 계산 결과를 명세서로 저장하고 그 달을 닫는다. 모두 저장되거나 아무것도 남지 않는다(#501).
    /// 급여 대상이 없는 달은 닫지 않는다(#517). 재직자가 있으면 지급액이 0원이어도 닫을 수 있다.
    func close(_ workplace: Workplace, year: Int, month: Int) throws {
        guard !workplace.isPayrollClosed(year: year, month: month) else { throw Failure.alreadyClosed }
        let everyone = try employees.list(in: workplace, includeLeft: true)
        guard !everyone.isEmpty else { throw Failure.noEmployees }
        guard everyone.contains(where: { $0.isEmployed(year: year, month: month) }) else { throw Failure.noneEmployed }
        try payroll.inTransaction {
            let payrollMonth = try payroll.month(of: workplace, year: year, month: month)
            for pay in try calculate(workplace, year: year, month: month) {
                try payroll.savePayslip(Self.draft(pay), for: pay.employee, in: payrollMonth, at: now())
            }
            try payroll.close(payrollMonth, at: now())
        }
    }

    static func draft(_ pay: EmployeePayroll) -> PayslipDraft {
        let r = pay.result
        let items: [(String, Int)] = [
            ("기본급", r.basePay), ("주휴수당", r.weeklyHolidayPay), ("연장근로수당", r.overtimePay),
            ("야간근로수당", r.nightPay), ("휴일근로수당", r.holidayPay),
        ]
        let deductions: [(String, Int)] = [("소득세", r.incomeTax), ("지방소득세", r.localIncomeTax)]
        return PayslipDraft(
            payItems: items.filter { $0.1 != 0 || $0.0 == "기본급" }.map { Payslip.Line(name: $0.0, amount: $0.1) },
            deductionItems: deductions.filter { $0.1 != 0 }.map { Payslip.Line(name: $0.0, amount: $0.1) },
            grossPay: r.grossPay, totalDeduction: r.totalDeduction, netPay: r.netPay, traceLines: r.traceText,
            workDays: r.workDays, workedMinutes: r.workedMinutes)
    }

    // MARK: 입력 만들기

    /// 그 달 계산에 쓰는 근로조건 — 말일(그 전에 퇴사했으면 퇴사일) 기준, 없으면 가장 나중 것.
    /// `closedAt`이 있으면 그때까지 있던 조건 중에서 고른다(확정한 달에 쓴 조건).
    static func terms(of employee: Employee, year: Int, month: Int, closedAt: Date? = nil) -> WorkTerms? {
        let last = SeoulDayKey.monthRange(year: year, month: month).upperBound
        let known = employee.termsInCreationOrder.filter { terms in closedAt.map { terms.createdAt <= $0 } ?? true }
        let pick = { (day: Int) in WorkTermsPicker.pick(known, on: day) { $0.effectiveFromDayKey } }
        return pick(min(last, employee.leaveDayKey ?? last)) ?? pick(.max)
    }

    private func fill(_ employee: Employee, period: PayrollPeriod) throws {
        let previous = period.month == 1 ? (period.year - 1, 12) : (period.year, period.month - 1)
        try workDays.fillScheduled(for: employee, year: previous.0, month: previous.1)
        try workDays.fillScheduled(for: employee, year: period.year, month: period.month)
    }

    /// 기간과 걸친 주 전체(앞 달 월요일 ~ 마지막 주 일요일)의 기록. 쉬는 날(0–0)은 기록 없음으로 넘긴다.
    private func records(_ employee: Employee, period: PayrollPeriod) throws -> [PayrollWorkRecord] {
        let from = Self.key(period.firstDay.weekMonday), to = Self.key(period.lastDay.weekMonday.adding(days: 6))
        var months: [(Int, Int)] = [(SeoulDayKey.year(from), SeoulDayKey.month(from))]
        if months.last! != (period.year, period.month) { months.append((period.year, period.month)) }
        if months.last! != (SeoulDayKey.year(to), SeoulDayKey.month(to)) { months.append((SeoulDayKey.year(to), SeoulDayKey.month(to))) }
        return try months.flatMap { try workDays.days(of: employee, year: $0.0, month: $0.1) }
            .filter { (from...to).contains($0.dayKey) }
            .compactMap { Self.record($0) }
    }

    static func record(_ day: WorkDay) -> PayrollWorkRecord? {
        let date = Self.date(day.dayKey)
        if day.status == .absent { return .absent(date) }
        if day.startMinute == 0 && day.endMinute == 0 { return nil }
        return PayrollWorkRecord(date: date, startMinute: day.startMinute, endMinute: day.endMinute,
                                 breakMinutes: day.breakMinutes, isHolidayWork: day.isHolidayWork)
    }

    static func terms(_ terms: WorkTerms, amount: Int? = nil) -> PayrollWorkTerms {
        let end = WorkDay.normalizedEnd(start: terms.startMinute, end: terms.endMinute)
        let amount = amount ?? terms.amount
        return PayrollWorkTerms(
            wage: terms.wageType == .monthly ? .monthly(amount) : .hourly(amount),
            scheduledWeekdays: Set(terms.workWeekdays.compactMap(PayrollWeekday.init(rawValue:))),
            dailyScheduledMinutes: max(end - terms.startMinute - terms.breakMinutes, 0))
    }

    static func employment(_ employee: Employee) -> PayrollEmployment {
        PayrollEmployment(hire: date(employee.hireDayKey), leave: employee.leaveDayKey.map { date($0) })
    }

    static func date(_ key: Int) -> PayrollDate {
        PayrollDate(SeoulDayKey.year(key), SeoulDayKey.month(key), SeoulDayKey.day(key))
    }

    static func key(_ date: PayrollDate) -> Int { SeoulDayKey.make(year: date.year, month: date.month, day: date.day) }
}
