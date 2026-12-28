import SwiftData
import SwiftUI

/// MVP 앱(DEC-028 · DEC-033): 사업장이 없으면 사업장 만들기(2i), 있으면 직원 · 급여 · 설정 탭.
struct SoloAppRoot: View {
    var tab: AppTab?
    var start: [AppRoute] = []
    @State private var attempt = 0

    var body: some View {
        SoloAppContent(tab: tab, start: start, onRetry: { attempt += 1 })
            .id(attempt) // 다시 시도하면 사업장을 다시 읽는다
    }
}

private struct SoloAppContent: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Workplace.createdAt) private var workplaces: [Workplace]
    let tab: AppTab?
    let start: [AppRoute]
    let onRetry: () -> Void

    var body: some View {
        if _workplaces.fetchError != nil { // 빈 목록과 읽기 실패는 다르다(#525)
            StoreUnavailableView(onRetry: onRetry)
        } else if workplaces.isEmpty {
            WorkplaceCreateView(state: .soloEntry, onNext: { state, done in
                done(createWorkplace(state))
            })
        } else {
            AppShell(role: .soloOwner, tab: tab, start: start)
        }
    }

    private func createWorkplace(_ state: WorkplaceCreateState) -> Bool {
        let repository = SwiftDataWorkplaceRepository(context: context)
        do {
            try repository.inTransaction { // 색까지 저장되거나 사업장이 남지 않는다(#524)
                let workplace = try repository.create(
                    name: state.trimmedName, isFiveOrMore: state.isFiveOrMore,
                    deduction: state.withholds3_3 ? .business3_3 : .none, payday: state.payday)
                try repository.update(workplace) { $0.colorIndex = state.markColorIndex }
            }
            return true
        } catch {
            return false
        }
    }
}
