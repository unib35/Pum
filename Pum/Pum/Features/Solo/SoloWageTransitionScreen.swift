// UI-IOS-19a · 19b · REQ-082 · DEC-035 — MVP 연도 전환: 직원 탭 알림 줄에서 열고, 새 시급을 1월 1일부터 저장한다.
import SwiftData
import SwiftUI

struct SoloWageTransitionScreen: View {
    let router: AppRouter
    var opensSheet = false
    @Environment(\.modelContext) private var context
    @Query(sort: \Workplace.createdAt) private var workplaces: [Workplace]
    /// 연 순간의 분류 — 저장하는 동안 목록이 바뀌지 않게 한 번만 만든다
    @State private var plan: SoloWageTransition.Plan?
    /// 지난달 지급 합계(지금 금액). 읽지 못하면 nil — 인건비 예상을 보이지 않는다(#531)
    @State private var currentCost: Int?
    @State private var costDelta: Int?
    @State private var saveFailed = false

    private let today = SeoulDayKey.from(.now)

    var body: some View {
        Group {
            if let workplace = workplaces.first, let plan {
                WageYearTransitionView(
                    state: SoloWageTransition.screenState(plan, today: today),
                    sheet: SoloWageTransition.sheetState(plan, costDelta: costDelta, costMonth: lastMonth.month),
                    startsWithSheetOpen: opensSheet,
                    onBack: router.back,
                    onShowFine: router.back,
                    onDraftChange: { updateCost(workplace, amounts: $0) },
                    onSend: { inputs, done in
                        let ok = save(workplace, inputs, year: plan.year)
                        done(ok)
                        if ok { router.back() } else { saveFailed = true }
                    })
            } else {
                PumColor.bgApp.ignoresSafeArea()
            }
        }
        .onAppear(perform: load)
        .onChange(of: workplaces.count) { load() }
        .alert("저장하지 못했어요", isPresented: $saveFailed) {
            Button("확인", role: .cancel) {}
        } message: {
            Text("잠시 후 다시 눌러 주세요")
        }
    }

    private var useCase: WageYearTransitionUseCase {
        WageYearTransitionUseCase(employees: SwiftDataEmployeeRepository(context: context),
                                  workDays: SwiftDataWorkDayRepository(context: context),
                                  payroll: SwiftDataPayrollRepository(context: context))
    }

    /// 인건비 예상은 지난달 근무로 계산한다
    private var lastMonth: (year: Int, month: Int) {
        let year = SeoulDayKey.year(today), month = SeoulDayKey.month(today)
        return month == 1 ? (year - 1, 12) : (year, month - 1)
    }

    private func load() {
        guard plan == nil, let workplace = workplaces.first else { return }
        let employees = (workplace.employees ?? []).sorted { $0.createdAt < $1.createdAt }
        let loaded = SoloWageTransition.plan(employees, year: SoloWageTransition.targetYear(today: today))
        plan = loaded
        currentCost = try? readCurrentCost(workplace)
        updateCost(workplace, amounts: SoloWageTransition.initialAmounts(loaded))
    }

    private func readCurrentCost(_ workplace: Workplace) throws -> Int {
        try useCase.prepare(workplace, year: lastMonth.year, month: lastMonth.month)
        return try useCase.grossPay(workplace, year: lastMonth.year, month: lastMonth.month)
    }

    private func updateCost(_ workplace: Workplace, amounts: [String: Int]) {
        guard let currentCost else { return }
        let newCost = try? useCase.grossPay(workplace, amounts: amounts, year: lastMonth.year, month: lastMonth.month)
        costDelta = newCost.map { $0 - currentCost }
    }

    private func save(_ workplace: Workplace, _ inputs: [NewWageInput], year: Int) -> Bool {
        let amounts = Dictionary(uniqueKeysWithValues: inputs.map { ($0.employeeID, $0.wage) })
        return (try? useCase.apply(workplace, amounts: amounts, year: year)) != nil
    }
}
