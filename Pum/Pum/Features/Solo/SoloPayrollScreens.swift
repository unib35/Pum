import SwiftData
import SwiftUI

// MVP 급여 탭(DEC-032 · DEC-033 · DEC-040): 1u 그 달 월급 → 1ba 계산 내역 → 1m 명세서, 1u → 20g 근무 마감.
// 마감 전에는 저장된 근무로 바로 계산해 보여 주고, 마감하면 확정 명세서(스냅숏)를 보여 준다.

/// 급여 탭이 보고 있는 달 — 탭 안 화면들이 함께 쓴다
@MainActor @Observable
final class SoloPayrollMonth {
    var year: Int
    var month: Int

    init(today: Int = SeoulDayKey.from(.now)) {
        // 기본은 지난달(지난달을 이번 달 급여일에 준다는 가정 — payroll-rules)
        let y = SeoulDayKey.year(today), m = SeoulDayKey.month(today)
        (year, month) = m == 1 ? (y - 1, 12) : (y, m - 1)
    }

    var title: String { "\(year)년 \(month)월" }

    /// 고를 수 있는 달: 이번 달부터 12개월 전까지
    static func recentMonths(today: Int = SeoulDayKey.from(.now)) -> [(year: Int, month: Int)] {
        var y = SeoulDayKey.year(today), m = SeoulDayKey.month(today)
        var result: [(Int, Int)] = []
        for _ in 0..<12 {
            result.append((y, m))
            (y, m) = m == 1 ? (y - 1, 12) : (y, m - 1)
        }
        return result
    }
}

/// 1u
struct SoloPayrollScreen: View {
    let router: AppRouter
    @Environment(SoloPayrollMonth.self) private var selected
    @Environment(\.modelContext) private var context
    @Query(sort: \Workplace.createdAt) private var workplaces: [Workplace]
    @Query private var months: [PayrollMonth]
    @State private var pickingMonth = false

    var body: some View {
        OwnerPayrollView(
            record: record,
            onPickMonth: { pickingMonth = true },
            onEmployee: { e in router.navigate(.solo(.payrollBreakdown(e.id))) },
            onConfirm: { router.navigate(.solo(.workClosing)) },
            onSendPayslips: { router.navigate(.solo(.payslipSend)) })
        .task(id: "\(selected.year)-\(selected.month)") {
            guard let workplace = workplaces.first else { return }
            try? SoloPayroll.useCase(context).prepare(workplace, year: selected.year, month: selected.month)
        }
        .confirmationDialog("월 고르기", isPresented: $pickingMonth) {
            ForEach(SoloPayrollMonth.recentMonths(), id: \.month) { y, m in
                Button("\(y)년 \(m)월") { selected.year = y; selected.month = m }
            }
        }
    }

    private var record: OwnerPayrollRecord {
        guard let workplace = workplaces.first else { return SoloPayroll.empty(selected) }
        _ = months // 마감 · 명세서가 바뀌면 다시 그린다
        return SoloPayroll.record(workplace, year: selected.year, month: selected.month, context: context)
    }
}

/// 20g
struct SoloWorkClosingScreen: View {
    let router: AppRouter
    @Environment(SoloPayrollMonth.self) private var selected
    @Environment(\.modelContext) private var context
    @Query(sort: \Workplace.createdAt) private var workplaces: [Workplace]
    @State private var confirmed: Set<String> = []

    var body: some View {
        if let workplace = workplaces.first {
            WorkClosingDirectView(
                state: SoloPayroll.closingState(workplace, year: selected.year, month: selected.month, confirmed: confirmed),
                onBack: router.back,
                onConfirm: { id, done in confirmed.insert(id); done(true) },
                onOpenDay: { personID, dayID in
                    if let employee = workplace.employees?.first(where: { "\($0.persistentModelID)" == personID }),
                       let key = SoloWorkMonth.dayKey(dayID) {
                        router.navigate(.solo(.staffDay(employee.persistentModelID, key)))
                    }
                },
                onClose: { done in
                    let ok = (try? SoloPayroll.useCase(context).close(workplace, year: selected.year, month: selected.month)) != nil
                    done(ok)
                    if ok { router.backToRoot() }
                })
        }
    }
}

/// 1m
struct SoloPayslipScreen: View {
    let router: AppRouter
    let employeeID: String
    @State private var sharing: SharedFile?
    @Environment(SoloPayrollMonth.self) private var selected
    @Environment(\.modelContext) private var context
    @Query(sort: \Workplace.createdAt) private var workplaces: [Workplace]

    var body: some View {
        if let workplace = workplaces.first,
           let record = SoloPayroll.payslip(workplace, employeeID: employeeID, year: selected.year, month: selected.month, context: context) {
            PayslipView(record: record, onBack: router.back, onShare: {
                sharing = SoloPayroll.pdfFile(workplace, employeeID: employeeID, year: selected.year, month: selected.month, context: context)
            })
            .sheet(item: $sharing) { SoloShareSheet(items: [$0.url]) }
        }
    }
}

/// 20h — 확정 명세서를 PDF로 공유(서버 보내기 없음)
struct SoloPayslipSendScreen: View {
    let router: AppRouter
    @Environment(SoloPayrollMonth.self) private var selected
    @Environment(\.modelContext) private var context
    @Query(sort: \Workplace.createdAt) private var workplaces: [Workplace]
    @State private var sharing: SharedFile?

    var body: some View {
        if let workplace = workplaces.first {
            PayslipSendDirectView(
                state: SoloPayroll.sendState(workplace, year: selected.year, month: selected.month, context: context),
                onBack: router.back,
                onSharePDF: { id in
                    sharing = SoloPayroll.pdfFile(workplace, employeeID: id, year: selected.year, month: selected.month, context: context)
                })
            .sheet(item: $sharing) { SoloShareSheet(items: [$0.url]) }
        }
    }
}

// MARK: - 저장소 값 → 화면 값

enum SoloPayroll {
    static func useCase(_ context: ModelContext) -> MonthlyPayrollUseCase {
        MonthlyPayrollUseCase(employees: SwiftDataEmployeeRepository(context: context),
                              workDays: SwiftDataWorkDayRepository(context: context),
                              payroll: SwiftDataPayrollRepository(context: context))
    }

    static func closedMonth(_ workplace: Workplace, year: Int, month: Int, context: ModelContext) -> PayrollMonth? {
        guard let found = try? SwiftDataPayrollRepository(context: context).findMonth(of: workplace, year: year, month: month),
              found.isClosed else { return nil }
        return found
    }

    /// 한 사람 한 줄: 이름 · 색 · 근무 · 금액
    struct Row {
        let id: String
        let name: String
        let colorIndex: Int
        let workMinutes: Int
        let workDays: Int
        let wageKindText: String
        let netPay: Int
    }

    static func rows(_ workplace: Workplace, year: Int, month: Int, context: ModelContext) -> (rows: [Row], closed: Bool) {
        if let closed = closedMonth(workplace, year: year, month: month, context: context) {
            let rows = (closed.payslips ?? []).sorted { $0.createdAt < $1.createdAt }.map { slip in
                Row(id: slip.employee.map { "\($0.persistentModelID)" } ?? slip.employeeName, name: slip.employeeName,
                    colorIndex: slip.employee?.colorIndex ?? 0, workMinutes: slip.workedMinutes, workDays: slip.workDays,
                    wageKindText: slip.employee?.terms(on: .max)?.wageType == .monthly ? "월급" : "시급", netPay: slip.netPay)
            }
            return (rows, true)
        }
        let pays = (try? useCase(context).calculate(workplace, year: year, month: month, fill: false)) ?? []
        let rows = pays.map { pay in
            Row(id: "\(pay.employee.persistentModelID)", name: pay.employee.name, colorIndex: pay.employee.colorIndex,
                workMinutes: pay.result.workedMinutes, workDays: pay.result.workDays,
                wageKindText: pay.wageType == .monthly ? "월급" : "시급", netPay: pay.result.netPay)
        }
        return (rows, false)
    }

    static func record(_ workplace: Workplace, year: Int, month: Int, context: ModelContext) -> OwnerPayrollRecord {
        let (rows, closed) = Self.rows(workplace, year: year, month: month, context: context)
        let previous = month == 1 ? (year - 1, 12) : (year, month - 1)
        let before = Self.rows(workplace, year: previous.0, month: previous.1, context: context).rows
        let total = rows.reduce(0) { $0 + $1.netPay }
        let payDay = payDayKey(workplace, year: year, month: month, context: context)
        return OwnerPayrollRecord(
            monthTitle: "\(year)년 \(month)월", stage: closed ? .confirmed : .needsReview, pendingCount: 0,
            totalAmount: total, payDayText: monthDayText(payDay), employeeCount: rows.count,
            totalMinutes: rows.reduce(0) { $0 + $1.workMinutes },
            deltaAmount: total - before.reduce(0) { $0 + $1.netPay },
            employees: rows.map { row in
                OwnerPayrollEmployee(id: row.id, name: row.name, colorIndex: row.colorIndex, workMinutes: row.workMinutes,
                                     workDays: row.workDays, wageKindText: row.wageKindText,
                                     amount: row.netPay, pendingCount: 0, statusTextOverride: closed ? "확정" : "마감 전")
            },
            isSolo: true, showsDelta: !before.isEmpty)
    }

    static func empty(_ selected: SoloPayrollMonth) -> OwnerPayrollRecord {
        OwnerPayrollRecord(monthTitle: selected.title, stage: .needsReview, pendingCount: 0, totalAmount: 0, payDayText: "",
                           employeeCount: 0, totalMinutes: 0, deltaAmount: 0, employees: [], isSolo: true, showsDelta: false)
    }

    /// 20g — 고친 날이 있는 직원만 한 번 확인한다
    static func closingState(_ workplace: Workplace, year: Int, month: Int, confirmed: Set<String>) -> WorkClosingDirectState {
        let range = SeoulDayKey.monthRange(year: year, month: month)
        var checked: [WorkClosingDirectState.CheckedPerson] = []
        let people: [WorkClosingDirectState.Person] = (workplace.employees ?? [])
            .sorted { $0.createdAt < $1.createdAt }
            .compactMap { employee in
                let id = "\(employee.persistentModelID)"
                let days = (employee.workDays ?? []).filter { range.contains($0.dayKey) }.sorted { $0.dayKey > $1.dayKey }
                let edited = days.filter { $0.status != .scheduled }
                guard !edited.isEmpty, !confirmed.contains(id) else {
                    if !days.isEmpty {
                        let counts = edited.isEmpty ? "예정대로 \(days.count)일" : "예정대로 \(days.count - edited.count)일 \u{00B7} 고친 날 \(edited.count)일"
                        checked.append(.init(id: id, name: employee.name, subtitle: counts))
                    }
                    return nil
                }
                let terms = employee.terms(on: range.upperBound) ?? employee.terms(on: .max)
                return .init(
                    id: id, name: employee.name, scheduledDayCount: days.count - edited.count,
                    scheduledPattern: terms.map { "\(SoloFormat.weekdays($0.workWeekdays)) \(SoloFormat.hours(start: $0.startMinute, end: $0.endMinute))" } ?? "",
                    editedDayCount: edited.count,
                    editedDays: edited.map { day in
                        let row = SoloWorkMonth.row(day, employee: employee, today: .max)
                        return .init(id: SoloWorkMonth.dayID(day.dayKey), dateText: row.dateText,
                                     detailText: [row.timeText, row.extraText ?? row.noteText].compactMap { $0 }.joined(separator: " \u{00B7} "))
                    },
                    isSolo: true)
            }
        let last = SeoulDayKey.daysInMonth(year: year, month: month)
        let hasTarget = (workplace.employees ?? []).contains { $0.isEmployed(year: year, month: month) }
        return WorkClosingDirectState(
            month: month, periodText: "\(month)월 1일 \u{2013} \(last)일", appStaffCount: 0, appPendingCount: 0,
            people: people, remainingCount: people.count, canClose: people.isEmpty && hasTarget, isSolo: true, checked: checked)
    }

    /// 1m — 마감했으면 확정 명세서, 아니면 지금 계산
    static func payslip(_ workplace: Workplace, employeeID: String, year: Int, month: Int, context: ModelContext) -> PayslipRecord? {
        payslipWithTrace(workplace, employeeID: employeeID, year: year, month: month, context: context)?.record
    }

    /// 그 달 한 사람의 명세서 값 — 마감했으면 확정 명세서(스냅숏), 아니면 지금 계산
    struct Slip {
        let name: String
        let draft: PayslipDraft
        let isClosed: Bool
        /// 확정할 때 저장한 사업장 이름 · 지급일(#500). 마감 전이나 예전 명세서는 nil
        var workplaceName: String?
        var payDayKey: Int?
        var closedAt: Date?
    }

    static func slip(_ workplace: Workplace, employeeID: String, year: Int, month: Int, context: ModelContext) -> Slip? {
        if let closed = closedMonth(workplace, year: year, month: month, context: context) {
            return (closed.payslips ?? [])
                .first { ($0.employee.map { "\($0.persistentModelID)" } ?? $0.employeeName) == employeeID }
                .map { slip in
                    Slip(name: slip.employeeName,
                         draft: PayslipDraft(payItems: slip.payItems, deductionItems: slip.deductionItems,
                                             grossPay: slip.grossPay, totalDeduction: slip.totalDeduction,
                                             netPay: slip.netPay, traceLines: slip.traceLines,
                                             workDays: slip.workDays, workedMinutes: slip.workedMinutes),
                         isClosed: true,
                         workplaceName: slip.workplaceName.isEmpty ? nil : slip.workplaceName,
                         payDayKey: slip.payDayKey == 0 ? nil : slip.payDayKey,
                         closedAt: closed.closedAt)
                }
        }
        return ((try? useCase(context).calculate(workplace, year: year, month: month, fill: false)) ?? [])
            .first { "\($0.employee.persistentModelID)" == employeeID }
            .map { Slip(name: $0.employee.name, draft: MonthlyPayrollUseCase.draft($0), isClosed: false) }
    }

    /// 명세서 + 계산 근거(PDF용)
    static func payslipWithTrace(_ workplace: Workplace, employeeID: String, year: Int, month: Int,
                                 context: ModelContext) -> (record: PayslipRecord, trace: [String])? {
        guard let slip = slip(workplace, employeeID: employeeID, year: year, month: month, context: context) else { return nil }
        let payDay = slip.payDayKey ?? workplace.payDayKey(year: year, month: month)
        let d = slip.draft
        return (PayslipRecord(
            monthTitle: "\(year)년 \(month)월", workplaceName: slip.workplaceName ?? workplace.name, employeeName: slip.name,
            payDateText: String(format: "%d.%02d.%02d", SeoulDayKey.year(payDay), SeoulDayKey.month(payDay), SeoulDayKey.day(payDay)),
            workSummary: "\(d.workDays)일 \u{00B7} \(hoursText(d.workedMinutes))",
            statusText: slip.isClosed ? "확정" : "마감 전",
            earnings: d.payItems.enumerated().map { PayslipLine(id: "p\($0.offset)", label: $0.element.name, amount: $0.element.amount) },
            deductions: d.deductionItems.enumerated().map { PayslipLine(id: "d\($0.offset)", label: $0.element.name, amount: $0.element.amount) },
            grossTotal: d.grossPay, deductionTotal: d.totalDeduction, netPay: d.netPay, isSolo: true), d.traceLines)
    }

    /// PDF 파일을 만든다(실패하면 nil)
    @MainActor
    static func pdfFile(_ workplace: Workplace, employeeID: String, year: Int, month: Int, context: ModelContext) -> SharedFile? {
        guard let slip = payslipWithTrace(workplace, employeeID: employeeID, year: year, month: month, context: context),
              let url = try? PayslipDocument.makeFile(slip.record, traceLines: slip.trace) else { return nil }
        return SharedFile(url: url)
    }

    /// 20h — 확정한 달의 받는 사람 · PDF
    static func sendState(_ workplace: Workplace, year: Int, month: Int, context: ModelContext) -> PayslipSendDirectState {
        let (rows, _) = Self.rows(workplace, year: year, month: month, context: context)
        let payDay = payDayKey(workplace, year: year, month: month, context: context)
        return PayslipSendDirectState(
            monthText: "\(year)년 \(month)월분 \u{00B7} 지급일 \(monthDayText(payDay))",
            recipients: rows.map {
                .init(id: $0.id, name: $0.name, initial: PumAvatar.initial(for: $0.name), methodText: "PDF",
                      netPay: $0.netPay, hasApp: false)
            },
            sendCount: rows.count, isSolo: true)
    }

    /// 지급일 — 확정한 달은 확정할 때 저장한 날, 아니면(예전 명세서 포함) 지금 급여일 설정
    static func payDayKey(_ workplace: Workplace, year: Int, month: Int, context: ModelContext) -> Int {
        let saved = closedMonth(workplace, year: year, month: month, context: context)?.payslips?
            .map(\.payDayKey).first { $0 != 0 }
        return saved ?? workplace.payDayKey(year: year, month: month)
    }

    /// 20261010 → 「10월 10일」
    static func monthDayText(_ dayKey: Int) -> String { "\(SeoulDayKey.month(dayKey))월 \(SeoulDayKey.day(dayKey))일" }

    /// 4950 → 「82h 30m」(원문 표기)
    static func hoursText(_ minutes: Int) -> String {
        minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}
