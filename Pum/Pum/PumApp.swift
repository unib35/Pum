//
//  PumApp.swift
//  Pum
//
//  Created by 이종민 on 10/11/26.
//

import OSLog
import SwiftData
import SwiftUI

@main
struct PumApp: App {
    /// nil이면 저장소를 열지 못한 상태
    @State private var container: ModelContainer?

    init() {
        PumFont.register() // Pretendard (F3)
        _container = State(initialValue: Self.openStore())
    }

    var body: some Scene {
        WindowGroup {
            if let container {
                ContentView().modelContainer(container)
            } else {
                StoreUnavailableView { container = Self.openStore() }
            }
        }
    }

    private static func openStore() -> ModelContainer? {
        do {
            #if DEBUG
            if UserDefaults.standard.string(forKey: "PumStore") == "memory" { return try PumModelContainer.makeInMemory() }
            #endif
            return try PumModelContainer.makeShared()
        } catch {
            let cause = error as NSError
            Logger(subsystem: "Pum", category: "store")
                .error("저장소 열기 실패 \(cause.domain, privacy: .public) \(cause.code, privacy: .public)")
            return nil
        }
    }
}

/// 저장소를 열거나 읽지 못했을 때 — 첫 실행으로 보이지 않게 하고 다시 시도만 받는다(#525)
struct StoreUnavailableView: View {
    let onRetry: () -> Void

    var body: some View {
        PumStateView(title: PumStateCopy.readFailed.title, reason: PumStateCopy.readFailed.reason,
                     actionTitle: PumStateCopy.readFailed.action, action: onRetry)
            .padding(PumTokens.Size.screenPad)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .background(PumColor.bgApp)
            .preferredColorScheme(.light)
    }
}
