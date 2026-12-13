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
    @State private var costDelta = 0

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
                        if ok { router.back() }
                    })
            } else {
                PumColor.bgApp.ignoresSafeArea()
            }
        }
        .onAppear(perform: load)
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
        guard plan == nil, let workplace = workplaces.first,
              let loaded = try? useCase.plan(workplace, today: today) else { return }
        plan = loaded
        updateCost(workplace, amounts: SoloWageTransition.initialAmounts(loaded))
    }

    private func updateCost(_ workplace: Workplace, amounts: [String: Int]) {
        costDelta = (try? useCase.costDelta(workplace, amounts: amounts, year: lastMonth.year, month: lastMonth.month)) ?? 0
    }

    private func save(_ workplace: Workplace, _ inputs: [NewWageInput], year: Int) -> Bool {
        let amounts = Dictionary(uniqueKeysWithValues: inputs.map { ($0.employeeID, $0.wage) })
        return (try? useCase.apply(workplace, amounts: amounts, year: year)) != nil
    }
}
