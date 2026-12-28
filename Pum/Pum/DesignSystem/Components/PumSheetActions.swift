import SwiftUI

/// 시트 아래 「취소 · 확인」 — 원문 1 : 2, 사이 10(24g · 27h). 큰 글자에서는 위아래로 쌓는다.
struct PumSheetActions: View {
    var isConfirmEnabled = true
    var onCancel: () -> Void
    var onConfirm: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: PumTokens.Space.s8) {
                confirmButton
                cancelButton
            }
        } else {
            GeometryReader { geo in
                let gap = PumTokens.Space.s10
                let unit = (geo.size.width - gap) / 3
                HStack(spacing: gap) {
                    cancelButton.frame(width: unit)
                    confirmButton.frame(width: unit * 2)
                }
            }
            .frame(height: PumTokens.Size.buttonH)
        }
    }

    private var cancelButton: some View {
        PumButton(title: "취소", kind: .outlineLight, action: onCancel)
    }

    private var confirmButton: some View {
        PumButton(title: "확인", kind: .primary, action: onConfirm)
            .disabled(!isConfirmEnabled)
    }
}
