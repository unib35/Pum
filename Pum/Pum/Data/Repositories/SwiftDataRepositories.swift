import Foundation
import SwiftData

// SwiftData 구현. 바꿀 때마다 바로 저장한다(앱이 꺼져도 기록이 남게). 업무 단위로 묶은 쓰기는 끝에서 한 번 저장한다.
// 직원 한 명의 근무는 직원 조건으로 읽는다(전체를 읽고 거르면 직원 수의 제곱으로 느려진다, #527).
// 그 밖의 관계 조건은 날짜 범위로 가져온 뒤 메모리에서 거른다.

/// 저장소들은 같은 context를 나눠 쓰므로, 묶음 중인지는 context마다 기억한다(#501).
enum SwiftDataTransaction {
    private static var open: Set<ObjectIdentifier> = []

    /// 안쪽 쓰기의 저장을 미뤘다가 끝에서 한 번 저장한다. 오류가 나면 저장하지 않은 변경을 모두 되돌린다.
    /// 이미 묶음 안이면 바깥 묶음에 맡긴다.
    static func perform<T>(_ context: ModelContext, _ work: () throws -> T) throws -> T {
        let id = ObjectIdentifier(context)
        guard !open.contains(id) else { return try work() }
        open.insert(id)
        defer { open.remove(id) }
        do {
            let result = try work()
            try context.save()
            return result
        } catch {
            discardChanges(context)
            throw error
        }
    }

    /// rollback()만으로는 이미 저장된 쪽의 관계 배열(사업장의 직원 목록 등)에 새 객체가 남아 다음 저장 때 되살아난다.
    /// 새로 넣은 객체의 주인 연결을 끊어 배열에서 뺀 뒤 되돌린다.
    private static func discardChanges(_ context: ModelContext) {
        let touchedTypes = (context.changedModelsArray + context.insertedModelsArray).map { type(of: $0) as any PersistentModel.Type }
        for model in context.insertedModelsArray {
            switch model {
            case let employee as Employee: employee.workplace = nil
            case let terms as WorkTerms: terms.employee = nil
            case let photo as ContractPhoto: photo.employee = nil
            case let day as WorkDay: day.employee = nil
            case let month as PayrollMonth: month.workplace = nil
            case let slip as Payslip:
                slip.employee = nil
                slip.payrollMonth = nil
            default: break
            }
        }
        context.rollback()
        var done: Set<ObjectIdentifier> = []
        for type in touchedTypes where done.insert(ObjectIdentifier(type)).inserted { reread(type, context) }
    }

    /// 저장이 실패한 뒤에는 되돌려도 첫 조회까지 바꾸다 만 값이 나온다. 두 번 읽어 화면이 든 객체까지 저장된 값으로 맞춘다.
    private static func reread<T: PersistentModel>(_ type: T.Type, _ context: ModelContext) {
        for _ in 0..<2 { _ = try? context.fetch(FetchDescriptor<T>()) }
    }

    /// 묶음 밖의 쓰기 하나를 저장한다. 실패하면 그 변경을 되돌린다 — 남겨 두면 다음 저장 때 함께 들어간다(#524).
    static func save(_ context: ModelContext) throws {
        guard !open.contains(ObjectIdentifier(context)) else { return }
        do {
            try context.save()
        } catch {
            discardChanges(context)
            throw error
        }
    }
}

final class SwiftDataWorkplaceRepository: WorkplaceRepository {
    private let context: ModelContext

    init(context: ModelContext) { self.context = context }

    func inTransaction<T>(_ work: () throws -> T) throws -> T {
        try SwiftDataTransaction.perform(context, work)
    }

    @discardableResult
    func create(name: String, isFiveOrMore: Bool, deduction: Workplace.Deduction, payday: Int) throws -> Workplace {
        let workplace = Workplace(name: name, isFiveOrMore: isFiveOrMore, deduction: deduction, payday: payday)
        context.insert(workplace)
        try SwiftDataTransaction.save(context)
        return workplace
    }

    func all() throws -> [Workplace] {
        try context.fetch(FetchDescriptor<Workplace>(sortBy: [SortDescriptor(\.createdAt)]))
    }

    func update(_ workplace: Workplace, _ change: (Workplace) -> Void) throws {
        change(workplace)
        workplace.payday = Workplace.clampedPayday(workplace.payday)
        try SwiftDataTransaction.save(context)
    }

    func delete(_ workplace: Workplace) throws {
        context.delete(workplace)
        try SwiftDataTransaction.save(context)
    }
}

final class SwiftDataEmployeeRepository: EmployeeRepository {
    private let context: ModelContext
    private let today: () -> Int

    init(context: ModelContext, today: @escaping () -> Int = { SeoulDayKey.from(.now) }) {
        self.context = context
        self.today = today
    }

    func inTransaction<T>(_ work: () throws -> T) throws -> T {
        try SwiftDataTransaction.perform(context, work)
    }

    @discardableResult
    func create(in workplace: Workplace, name: String, phone: String?, birthDayKey: Int?,
                hireDayKey: Int, colorIndex: Int, memo: String) throws -> Employee {
        let employee = Employee(name: name, phone: phone, birthDayKey: birthDayKey, hireDayKey: hireDayKey,
                                colorIndex: colorIndex, memo: memo)
        context.insert(employee)
        employee.workplace = workplace
        try SwiftDataTransaction.save(context)
        return employee
    }

    func list(in workplace: Workplace, includeLeft: Bool) throws -> [Employee] {
        let id = workplace.persistentModelID
        let todayKey = today()
        return try context.fetch(FetchDescriptor<Employee>(sortBy: [SortDescriptor(\.createdAt)]))
            .filter { $0.workplace?.persistentModelID == id }
            .filter { includeLeft || ($0.leaveDayKey.map { $0 >= todayKey } ?? true) }
    }

    func update(_ employee: Employee, _ change: (Employee) -> Void) throws {
        change(employee)
        try SwiftDataTransaction.save(context)
    }

    func delete(_ employee: Employee) throws {
        context.delete(employee)
        try SwiftDataTransaction.save(context)
    }

    @discardableResult
    func addTerms(_ terms: WorkTerms, to employee: Employee) throws -> WorkTerms {
        context.insert(terms)
        terms.employee = employee
        try SwiftDataTransaction.save(context)
        return terms
    }

    func termsHistory(of employee: Employee) throws -> [WorkTerms] {
        (employee.terms ?? []).sorted {
            ($0.effectiveFromDayKey, $0.createdAt) < ($1.effectiveFromDayKey, $1.createdAt)
        }
    }

    @discardableResult
    func addContractPhoto(_ imageData: Data, to employee: Employee) throws -> ContractPhoto {
        let photo = ContractPhoto(imageData: imageData)
        context.insert(photo)
        photo.employee = employee
        try SwiftDataTransaction.save(context)
        return photo
    }

    func deleteContractPhoto(_ photo: ContractPhoto) throws {
        context.delete(photo)
        try SwiftDataTransaction.save(context)
    }
}

final class SwiftDataWorkDayRepository: WorkDayRepository {
    private let context: ModelContext

    init(context: ModelContext) { self.context = context }

    func inTransaction<T>(_ work: () throws -> T) throws -> T {
        try SwiftDataTransaction.perform(context, work)
    }

    private func fetch(in range: ClosedRange<Int>) throws -> [WorkDay] {
        let lower = range.lowerBound
        let upper = range.upperBound
        let descriptor = FetchDescriptor<WorkDay>(
            predicate: #Predicate { $0.dayKey >= lower && $0.dayKey <= upper },
            sortBy: [SortDescriptor(\.dayKey)]
        )
        return try context.fetch(descriptor)
    }

    private func fetch(of employee: Employee, in range: ClosedRange<Int>) throws -> [WorkDay] {
        let id = employee.persistentModelID
        let lower = range.lowerBound
        let upper = range.upperBound
        let descriptor = FetchDescriptor<WorkDay>(
            predicate: #Predicate { $0.dayKey >= lower && $0.dayKey <= upper && $0.employee?.persistentModelID == id },
            sortBy: [SortDescriptor(\.dayKey)]
        )
        return try context.fetch(descriptor)
    }

    func days(of employee: Employee, year: Int, month: Int) throws -> [WorkDay] {
        try fetch(of: employee, in: SeoulDayKey.monthRange(year: year, month: month))
    }

    func days(in workplace: Workplace, year: Int, month: Int) throws -> [WorkDay] {
        let id = workplace.persistentModelID
        return try fetch(in: SeoulDayKey.monthRange(year: year, month: month))
            .filter { $0.employee?.workplace?.persistentModelID == id }
    }

    func day(of employee: Employee, on dayKey: Int) throws -> WorkDay? {
        try fetch(of: employee, in: dayKey...dayKey).first
    }

    @discardableResult
    func save(_ edit: WorkDayEdit, for employee: Employee, on dayKey: Int, at date: Date) throws -> WorkDay {
        guard !employee.isPayrollClosed(on: dayKey) else { throw WorkDayRepositoryError.closedMonth }
        let target: WorkDay
        if let existing = try day(of: employee, on: dayKey) {
            target = existing
        } else {
            target = WorkDay(dayKey: dayKey, status: edit.status, startMinute: 0, endMinute: 0, breakMinutes: 0)
            context.insert(target)
            target.employee = employee
        }
        target.status = edit.status
        target.startMinute = edit.startMinute
        target.endMinute = WorkDay.normalizedEnd(start: edit.startMinute, end: edit.endMinute)
        target.breakMinutes = edit.breakMinutes
        target.isHolidayWork = edit.isHolidayWork
        target.reason = edit.reason
        target.editedAt = date
        try SwiftDataTransaction.save(context)
        return target
    }

    @discardableResult
    func markAbsent(_ employee: Employee, on dayKey: Int, reason: String, at date: Date) throws -> WorkDay {
        try save(WorkDayEdit(status: .absent, startMinute: 0, endMinute: 0, breakMinutes: 0, reason: reason),
                 for: employee, on: dayKey, at: date)
    }

    @discardableResult
    func fillScheduled(for employee: Employee, year: Int, month: Int) throws -> Int {
        guard employee.workplace?.isPayrollClosed(year: year, month: month) != true else { return 0 }
        let existing = Set(try days(of: employee, year: year, month: month).map(\.dayKey))
        let terms = employee.termsInCreationOrder.map {
            WorkScheduleFiller.Terms(effectiveFromDayKey: $0.effectiveFromDayKey, workWeekdays: $0.workWeekdays,
                                     startMinute: $0.startMinute, endMinute: $0.endMinute,
                                     breakMinutes: $0.breakMinutes)
        }
        let planned = WorkScheduleFiller.plannedDays(year: year, month: month, terms: terms,
                                                     hireDayKey: employee.hireDayKey,
                                                     leaveDayKey: employee.leaveDayKey,
                                                     existingDayKeys: existing)
        for plan in planned {
            let day = WorkDay(dayKey: plan.dayKey, status: .scheduled, startMinute: plan.startMinute,
                              endMinute: plan.endMinute, breakMinutes: plan.breakMinutes)
            context.insert(day)
            day.employee = employee
        }
        if !planned.isEmpty { try SwiftDataTransaction.save(context) }
        return planned.count
    }

    func delete(_ day: WorkDay) throws {
        guard day.employee?.isPayrollClosed(on: day.dayKey) != true else { throw WorkDayRepositoryError.closedMonth }
        context.delete(day)
        try SwiftDataTransaction.save(context)
    }
}

final class SwiftDataPayrollRepository: PayrollRepository {
    private let context: ModelContext

    init(context: ModelContext) { self.context = context }

    func inTransaction<T>(_ work: () throws -> T) throws -> T {
        try SwiftDataTransaction.perform(context, work)
    }

    func findMonth(of workplace: Workplace, year: Int, month: Int) throws -> PayrollMonth? {
        let id = workplace.persistentModelID
        let descriptor = FetchDescriptor<PayrollMonth>(
            predicate: #Predicate { $0.year == year && $0.month == month },
            sortBy: [SortDescriptor(\.year)]
        )
        return try context.fetch(descriptor).first { $0.workplace?.persistentModelID == id }
    }

    func month(of workplace: Workplace, year: Int, month: Int) throws -> PayrollMonth {
        if let found = try findMonth(of: workplace, year: year, month: month) { return found }
        let created = PayrollMonth(year: year, month: month)
        context.insert(created)
        created.workplace = workplace
        try SwiftDataTransaction.save(context)
        return created
    }

    func close(_ payrollMonth: PayrollMonth, at date: Date) throws {
        guard !payrollMonth.isClosed else { throw PayrollRepositoryError.closedMonth }
        payrollMonth.isClosed = true
        payrollMonth.closedAt = date
        try SwiftDataTransaction.save(context)
    }

    @discardableResult
    func savePayslip(_ draft: PayslipDraft, for employee: Employee, in payrollMonth: PayrollMonth,
                     at date: Date) throws -> Payslip {
        guard !payrollMonth.isClosed else { throw PayrollRepositoryError.closedMonth }
        let employeeID = employee.persistentModelID
        for old in (payrollMonth.payslips ?? []) where old.employee?.persistentModelID == employeeID {
            context.delete(old)
        }
        let payslip = Payslip(year: payrollMonth.year, month: payrollMonth.month, employeeName: employee.name,
                              payItems: draft.payItems, deductionItems: draft.deductionItems,
                              grossPay: draft.grossPay, totalDeduction: draft.totalDeduction,
                              netPay: draft.netPay, traceLines: draft.traceLines, createdAt: date)
        payslip.workDays = draft.workDays
        payslip.workedMinutes = draft.workedMinutes
        if let workplace = payrollMonth.workplace {
            payslip.workplaceName = workplace.name
            payslip.payDayKey = workplace.payDayKey(year: payrollMonth.year, month: payrollMonth.month)
        }
        context.insert(payslip)
        payslip.employee = employee
        payslip.payrollMonth = payrollMonth
        try SwiftDataTransaction.save(context)
        return payslip
    }

    func payslips(in payrollMonth: PayrollMonth) throws -> [Payslip] {
        (payrollMonth.payslips ?? []).sorted { $0.employeeName < $1.employeeName }
    }
}
