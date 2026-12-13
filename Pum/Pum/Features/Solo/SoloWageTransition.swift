// UI-IOS-19a · REQ-082 · DEC-035 — MVP 연도 전환: 새해 최저임금으로 직원을 미달 · 여유 적음 · 괜찮음으로 나눈다.
import Foundation
import SwiftData

enum SoloWageTransition {
    struct Person: Equatable {
        let id: String
        let name: String
        let colorIndex: Int
        let isMonthly: Bool
        /// 시급 또는 월급(원)
        let amount: Int
    }

    struct Plan: Equatable {
        let year: Int
        /// 새해 최저시급(원)
        let minimum: Int
        /// 그 전 해 최저시급(원)
        let previousMinimum: Int
        let below: [Person]
        /// 최저 이상이지만 올해 인상폭 안쪽(DEC-035)
        let thin: [Person]
        let fine: [Person]

        var noticeTitle: String { "\(year)년 최저임금 \(PumFormat.amount(minimum))원" }
        var noticeDetail: String { "시급 바꿀 직원 \(below.count)명" }
    }

    /// 다음 해 최저임금이 표에 있으면 그 해, 없으면 올해
    static func targetYear(today: Int) -> Int {
        let year = SeoulDayKey.year(today)
        return MinimumWage.table[year + 1] == nil ? year : year + 1
    }

    /// 1월 1일(또는 그 뒤 입사일)에 재직하는 직원과 그날의 근로조건
    static func targets(_ employees: [Employee], year: Int) -> [(employee: Employee, terms: WorkTerms)] {
        employees.compactMap { employee in
            let day = startDay(of: employee, year: year)
            guard employee.isEmployed(on: day), let terms = employee.terms(on: day) else { return nil }
            return (employee, terms)
        }
    }

    /// 새 금액이 시작되는 날 — 1월 1일, 그 뒤에 입사하면 입사일
    static func startDay(of employee: Employee, year: Int) -> Int {
        max(SeoulDayKey.make(year: year, month: 1, day: 1), employee.hireDayKey)
    }

    static func plan(_ employees: [Employee], year: Int) -> Plan {
        plan(targets(employees, year: year).map { employee, terms in
            Person(id: "\(employee.persistentModelID)", name: employee.name, colorIndex: employee.colorIndex,
                   isMonthly: terms.wageType == .monthly, amount: terms.amount)
        }, year: year)
    }

    /// 월급제는 최저시급 × 209시간과 비교한다
    nonisolated static func required(_ minimumHourly: Int, isMonthly: Bool) -> Int {
        isMonthly ? minimumHourly * PayrollCalculator.monthlyStandardHours : minimumHourly
    }

    enum Kind { case below, thin, fine }

    static func kind(_ person: Person, minimum: Int, increase: Int) -> Kind {
        let floor = required(minimum, isMonthly: person.isMonthly)
        if person.amount < floor { return .below }
        return person.amount - floor <= required(increase, isMonthly: person.isMonthly) ? .thin : .fine
    }

    static func plan(_ people: [Person], year: Int) -> Plan {
        let minimum = MinimumWage.hourly(year: year)
        let previous = MinimumWage.hourly(year: year - 1)
        let increase = max(minimum - previous, 0)
        let people = { (k: Kind) in people.filter { kind($0, minimum: minimum, increase: increase) == k } }
        return Plan(year: year, minimum: minimum, previousMinimum: previous,
                    below: people(.below), thin: people(.thin), fine: people(.fine))
    }
}

// MARK: 화면 값

extension SoloWageTransition {
    static func screenState(_ plan: Plan, today: Int) -> WageYearTransitionState {
        WageYearTransitionState(
            effectiveDateText: "\(plan.year)년 1월 1일부터", minimumWage: plan.minimum,
            currentMinimumWage: plan.previousMinimum,
            below: plan.below.map { row($0) }, thin: plan.thin.map { row($0) }, fine: plan.fine.map { row($0) }, excluded: [],
            isSolo: true, previousYearWord: SeoulDayKey.year(today) < plan.year ? "올해" : "작년")
    }

    /// 모자란 직원은 새 최저로, 여유가 적은 직원은 지금 금액으로 시작한다
    static func sheetState(_ plan: Plan, costDelta: Int, costMonth: Int) -> NewWageSheetState {
        NewWageSheetState(
            minimumWage: plan.minimum, rows: (plan.below + plan.thin).map { row($0) }, initialWages: initialAmounts(plan),
            monthlyCostDelta: costDelta, contractCount: 0, isSolo: true, costBasisMonth: costMonth)
    }

    static func initialAmounts(_ plan: Plan) -> [String: Int] {
        let below = plan.below.map { ($0.id, required(plan.minimum, isMonthly: $0.isMonthly)) }
        let thin = plan.thin.map { ($0.id, $0.amount) }
        return Dictionary(uniqueKeysWithValues: below + thin)
    }

    static func notice(_ plan: Plan) -> StaffListNotice? {
        plan.below.isEmpty ? nil : StaffListNotice(count: plan.below.count, title: plan.noticeTitle, detail: plan.noticeDetail)
    }

    private static func row(_ person: Person) -> WageEmployee {
        WageEmployee(id: person.id, name: person.name, colorIndex: person.colorIndex,
                     currentWage: person.amount, isMonthly: person.isMonthly)
    }
}
