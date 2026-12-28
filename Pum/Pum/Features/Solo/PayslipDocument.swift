import SwiftUI
import UIKit

/// 명세서 PDF(A4). 근로기준법 제48조 기재 항목: 이름 · 지급일 · 근무일수 · 근무시간 · 항목별 금액 · 공제 · 계산 방법(근거).
/// 화면 디자인이 아니라 인쇄 문서라 시스템 글꼴 · 검정 글자로 그린다. 한 장을 넘치면 묶음 단위로 다음 장에 이어 그린다(#522).
@MainActor
enum PayslipDocument {
    static let pageSize = CGSize(width: 595, height: 842)
    private static let margin: CGFloat = 40
    private nonisolated static let blockSpacing: CGFloat = 14
    private static let traceSpacing: CGFloat = 3

    /// 장을 나눌 때 쪼개지 않는 한 묶음
    struct Block {
        let view: AnyView
        /// 같은 장에서 앞 묶음과의 간격
        let spacing: CGFloat

        init(spacing: CGFloat = PayslipDocument.blockSpacing, @ViewBuilder _ content: () -> some View) {
            self.view = AnyView(content())
            self.spacing = spacing
        }
    }

    /// 「2026년 9월 급여명세서 김민지.pdf」로 저장하고 주소를 돌려준다. 파일마다 폴더가 달라 이름이 같아도 섞이지 않는다.
    /// 급여가 든 파일이라 공유가 끝나면 `removeFile`로 지운다.
    static func makeFile(_ record: PayslipRecord, traceLines: [String],
                         in root: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let data = try makeData(record, traceLines: traceLines)
        let folder = root.appendingPathComponent("payslip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(fileName(record))
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch {
            removeFile(url)
            throw error
        }
        return url
    }

    static func removeFile(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) // 못 지워도 임시 폴더라 시스템이 비운다
    }

    /// 파일 이름에 쓸 수 없는 글자는 「-」로 바꾸고, 너무 긴 이름은 줄인다
    static func fileName(_ record: PayslipRecord) -> String {
        let name = record.employeeName
            .components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines).union(.controlCharacters))
            .joined(separator: "-")
            .prefix(40)
        return "\(record.monthTitle) 급여명세서 \(name).pdf"
    }

    private static func makeData(_ record: PayslipRecord, traceLines: [String]) throws -> Data {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: data),
              let pdf = CGContext(consumer: consumer, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
        for page in pages(blocks(record, traceLines: traceLines)) {
            ImageRenderer(content: PayslipPage(blocks: page, margin: margin)).render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        return data as Data
    }

    // MARK: 장 나누기

    /// 높이를 재서 A4에 들어가는 만큼씩 묶는다
    private static func pages(_ blocks: [Block]) -> [[Block]] {
        let limit = pageSize.height - margin * 2
        var pages: [[Block]] = [[]]
        var used: CGFloat = 0
        for block in blocks {
            let height = height(of: block)
            let needed = pages[pages.count - 1].isEmpty ? height : used + block.spacing + height
            if needed > limit, !pages[pages.count - 1].isEmpty {
                pages.append([block])
                used = height
            } else {
                pages[pages.count - 1].append(block)
                used = needed
            }
        }
        return pages
    }

    private static func height(of block: Block) -> CGFloat {
        var height: CGFloat = 0
        ImageRenderer(content: block.view.frame(width: pageSize.width - margin * 2, alignment: .leading))
            .render { size, _ in height = size.height }
        return height
    }

    // MARK: 내용

    private static func blocks(_ record: PayslipRecord, traceLines: [String]) -> [Block] {
        let summary = [
            Block { Text("급여명세서").font(.system(size: 22, weight: .bold)) },
            Block { row("사업장", record.workplaceName) },
            Block { row("성명", record.employeeName) },
            Block { row("대상 기간", record.monthTitle) },
            Block { row("지급일", record.payDateText) },
            Block { row("근무", record.workSummary) },
            Block { Divider() },
            Block { section("지급", record.earnings, total: ("지급 합계", record.grossTotal)) },
            Block { section("공제", record.deductions, total: ("공제 합계", record.deductionTotal)) },
            Block { Divider() },
            Block {
                HStack {
                    Text("실지급액").font(.system(size: 15, weight: .bold))
                    Spacer()
                    Text(PumFormat.amount(record.netPay) + "원").font(.system(size: 17, weight: .bold))
                }
            },
        ]
        guard !traceLines.isEmpty else { return summary }
        let trace = traceLines.enumerated().map { index, line in
            Block(spacing: index == 0 ? blockSpacing : traceSpacing) { Text(line).font(.system(size: 9)) }
        }
        return summary + [Block { Divider() }, Block { Text("계산 방법").font(.system(size: 12, weight: .semibold)) }] + trace
    }

    private static func row(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).foregroundStyle(.gray)
            Spacer()
            Text(value)
        }
        .font(.system(size: 12))
    }

    private static func section(_ title: String, _ lines: [PayslipLine], total: (String, Int)) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 12, weight: .semibold))
            if lines.isEmpty { row("없음", "0원") }
            ForEach(lines) { row($0.label, PumFormat.amount($0.amount) + "원") }
            HStack {
                Text(total.0).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(PumFormat.amount(total.1) + "원").font(.system(size: 12, weight: .semibold))
            }
        }
    }
}

/// PDF 한 장
private struct PayslipPage: View {
    let blocks: [PayslipDocument.Block]
    let margin: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                block.view.padding(.top, index == 0 ? 0 : block.spacing)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.black)
        .padding(margin)
        .frame(width: PayslipDocument.pageSize.width, height: PayslipDocument.pageSize.height, alignment: .topLeading)
        .background(.white)
    }
}

/// 시스템 공유 시트(파일 앱 저장 · 카카오톡 · 메일 · 인쇄)
struct SoloShareSheet: UIViewControllerRepresentable {
    let file: SharedFile
    /// 공유 · 취소 · 실패로 끝나면 한 번. 취소는 실패가 아니다
    let onFinish: (_ failed: Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file.url], applicationActivities: nil)
        controller.completionWithItemsHandler = { activity, completed, _, error in
            // 메일 등 고른 앱에서만 취소하면 시트는 남아 있다
            guard completed || activity == nil || error != nil else { return }
            onFinish(error != nil)
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// 공유할 파일(시트 열기용)
struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}
