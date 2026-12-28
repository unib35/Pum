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
        PayslipDocument.removeFile(file.url)
        #expect(!FileManager.default.fileExists(atPath: file.url.deletingLastPathComponent().path))
    }

    @Test func 확정한_뒤_시급과_공제를_바꿔도_PDF는_저장한_명세서와_같다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try store.workplaces.update(workplace) { $0.deduction = .business3_3 }
        try SoloPayroll.useCase(store.context).close(workplace, year: 2026, month: 9)
        let month = try #require(try store.payroll.findMonth(of: workplace, year: 2026, month: 9))
        let slip = try #require(try store.payroll.payslips(in: month).first)

        try store.employees.addTerms(WorkTerms(effectiveFromDayKey: 20260201, wageType: .hourly, amount: 20_000,
                                               workWeekdays: [1, 2, 3, 4, 5], startMinute: 540, endMinute: 1080,
                                               breakMinutes: 60), to: employee)
        try store.workplaces.update(workplace) { $0.deduction = .none }
        let file = try #require(try SoloPayroll.pdfFile(workplace, employeeID: "\(employee.persistentModelID)",
                                                        year: 2026, month: 9, context: store.context))
        defer { PayslipDocument.removeFile(file.url) }
        let text = try #require(PDFDocument(url: file.url)?.string)

        #expect(!slip.payItems.isEmpty && !slip.deductionItems.isEmpty && !slip.traceLines.isEmpty)
        for line in slip.payItems + slip.deductionItems {
            #expect(text.contains(line.name) && text.contains(line.amount.formatted()), "\(line)")
        }
        for total in [slip.grossPay, slip.totalDeduction, slip.netPay] {
            #expect(text.contains(total.formatted()), "\(total)")
        }
        let flat = text.filter { !$0.isWhitespace } // 긴 근거는 줄이 나뉜다
        for trace in slip.traceLines {
            #expect(flat.contains(trace.filter { !$0.isWhitespace }), "\(trace)")
        }
    }

    @Test func 보내기_화면은_PDF만() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        try SoloPayroll.useCase(store.context).close(workplace, year: 2026, month: 9)

        let state = try SoloPayroll.sendState(workplace, year: 2026, month: 9, context: store.context)
        #expect(state.isSolo)
        #expect(state.monthText == "2026년 9월분 · 지급일 10월 8일")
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
        defer { PayslipDocument.removeFile(url) }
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

    // MARK: 파일(#523)

    @Test func 이름이_같은_직원의_파일이_섞이지_않는다() throws {
        let first = try PayslipDocument.makeFile(longRecord(name: "김민지"), traceLines: ["첫째"])
        let second = try PayslipDocument.makeFile(longRecord(name: "김민지"), traceLines: ["둘째"])
        defer { [first, second].forEach(PayslipDocument.removeFile) }
        #expect(first != second)
        #expect(first.lastPathComponent == second.lastPathComponent)
        #expect(PDFDocument(url: first)?.string?.contains("첫째") == true)
        #expect(PDFDocument(url: second)?.string?.contains("둘째") == true)
    }

    @Test func 파일_이름에_쓸_수_없는_글자가_있어도_만든다() throws {
        #expect(PayslipDocument.fileName(longRecord(name: "Kim/Lee:A")) == "2026년 9월 급여명세서 Kim-Lee-A.pdf")
        let url = try PayslipDocument.makeFile(longRecord(name: "가/" + String(repeating: "긴이름", count: 60)), traceLines: [])
        defer { PayslipDocument.removeFile(url) }
        #expect(PDFDocument(url: url)?.pageCount == 1)
    }

    /// 저장 공간이 없을 때처럼 쓸 수 없는 곳이면 던진다
    @Test func 쓸_수_없으면_던진다() {
        #expect(throws: (any Error).self) {
            try PayslipDocument.makeFile(longRecord(name: "김민지"), traceLines: [], in: URL(filePath: "/dev/null"))
        }
    }
}
