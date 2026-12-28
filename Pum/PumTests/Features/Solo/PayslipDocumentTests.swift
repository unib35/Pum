// UI-IOS-20h · 1m — 명세서 PDF · 보내기 화면 값
import Foundation
import PDFKit
import SwiftData
import Testing
@testable import Pum

@MainActor
struct PayslipDocumentTests {
    @Test func 확정_명세서를_PDF_한_장으로() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try SoloPayroll.useCase(store.context).close(workplace, year: 2026, month: 9)

        let file = try #require(try SoloPayroll.pdfFile(workplace, employeeID: "\(employee.persistentModelID)",
                                                    year: 2026, month: 9, context: store.context))
        #expect(file.url.lastPathComponent == "2026년 9월 급여명세서 김민지.pdf")
        let pdf = try #require(PDFDocument(url: file.url))
        #expect(pdf.pageCount == 1)
        let text = pdf.string ?? ""
        #expect(text.contains("급여명세서"))
        #expect(text.contains("실지급액"))
        try? FileManager.default.removeItem(at: file.url)
    }

    @Test func 보내기_화면은_PDF만() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        try SoloPayroll.useCase(store.context).close(workplace, year: 2026, month: 9)

        let state = try SoloPayroll.sendState(workplace, year: 2026, month: 9, context: store.context)
        #expect(state.isSolo)
        #expect(state.monthText == "2026년 9월분 · 지급일 10월 10일")
        #expect(state.pdfRecipients.count == 1)
        #expect(state.recipients.first?.methodText == "PDF")
        #expect(try SoloPayroll.record(workplace, year: 2026, month: 9, context: store.context).showsSendButton)
    }

    // MARK: 긴 명세서(#522)

    private func longRecord(name: String) -> PayslipRecord {
        let earnings = ["기본급", "주휴수당", "연장근로수당", "야간근로수당", "휴일근로수당"].enumerated()
            .map { PayslipLine(id: "p\($0.offset)", label: $0.element, amount: 100_000) }
        let deductions = ["소득세", "지방소득세"].enumerated()
            .map { PayslipLine(id: "d\($0.offset)", label: $0.element, amount: 1_000) }
        return PayslipRecord(monthTitle: "2026년 9월", workplaceName: "품카페 서울숲역 2번 출구 앞 본점", employeeName: name,
                             payDateText: "2026.10.08", workSummary: "22일 · 176h", statusText: "확정",
                             earnings: earnings, deductions: deductions,
                             grossTotal: 500_000, deductionTotal: 2_000, netPay: 498_000, isSolo: true)
    }

    @Test(arguments: [3, 40, 160]) func 계산_방법이_길어도_빠지는_줄이_없다(lineCount: Int) throws {
        let trace = (1...lineCount).map { "근거\($0)번 연장 가산 5시간(하루 8시간 초과 5시간) × 12,000원 × 50% = 30,000원" }
        let url = try PayslipDocument.makeFile(longRecord(name: "긴이름\(lineCount)"), traceLines: trace)
        defer { try? FileManager.default.removeItem(at: url) }
        let pdf = try #require(PDFDocument(url: url))
        let text = try #require(pdf.string)

        #expect((1...lineCount).allSatisfy { text.contains("근거\($0)번") })
        #expect(["주휴수당", "연장근로수당", "야간근로수당", "휴일근로수당", "지방소득세", "실지급액"].allSatisfy(text.contains))
        #expect(lineCount < 10 ? pdf.pageCount == 1 : pdf.pageCount > 1)
        // 글자가 종이 밖에 그려지지 않는다
        for index in 0..<pdf.pageCount {
            let page = try #require(pdf.page(at: index))
            let drawn = try #require(page.selection(for: NSRange(location: 0, length: page.numberOfCharacters))).bounds(for: page)
            #expect(page.bounds(for: .mediaBox).contains(drawn))
        }
    }
}
