import ImageIO
import SwiftUI

/// 계약서 사진 보기 — 디자인 없음, 시스템 넘겨 보기
struct SoloContractPhotos: View {
    let photos: [ContractPhoto]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TabView {
            ForEach(photos) { SoloContractPhotoPage(data: $0.imageData) }
        }
        .tabViewStyle(.page)
        .background(PumColor.surfaceInverse)
        .overlay(alignment: .topTrailing) {
            PumIconButton(systemImage: "xmark", label: "닫기") { dismiss() }
                .foregroundStyle(.white)
                .padding(PumTokens.Space.s8)
        }
    }
}

private struct SoloContractPhotoPage: View {
    let data: Data?
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(image, scale: 1, label: Text("계약서 사진")).resizable().scaledToFit()
            } else if failed {
                Text(PumStateCopy.readFailed.title).pumText(.callout).foregroundStyle(.white)
            } else {
                Color.clear
            }
        }
        .task {
            image = await ContractPhotoImage.load(data)
            failed = image == nil
        }
    }
}

/// 저장된 원본은 두고 보기용으로만 줄여서 푼다 — 4,800만 화소 원본은 한 장에 약 195MB다(#533)
nonisolated enum ContractPhotoImage {
    static let maxPixels = 3_000

    @concurrent
    static func load(_ data: Data?) async -> CGImage? {
        data.flatMap(downsampled)
    }

    static func downsampled(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, // 찍은 방향대로
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
