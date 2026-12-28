import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Pum

/// 계약서 사진 보기용 크기(#533)
struct ContractPhotoImageTests {
    @Test func 큰_사진은_3000픽셀까지만_풀고_방향을_지킨다() throws {
        let image = try #require(ContractPhotoImage.downsampled(try jpeg(width: 6_000, height: 4_000, orientation: .right)))
        #expect(image.width == 2_000)
        #expect(image.height == 3_000)
    }

    @Test func 작은_사진은_키우지_않는다() throws {
        let image = try #require(ContractPhotoImage.downsampled(try jpeg(width: 400, height: 300, orientation: .up)))
        #expect(image.width == 400)
        #expect(image.height == 300)
    }

    @Test func 사진이_아니면_nil() async {
        #expect(ContractPhotoImage.downsampled(Data("계약서".utf8)) == nil)
        #expect(await ContractPhotoImage.load(nil) == nil)
    }

    private func jpeg(width: Int, height: Int, orientation: CGImagePropertyOrientation) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation.rawValue] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
