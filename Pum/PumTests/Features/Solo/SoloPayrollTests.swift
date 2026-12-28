// UI-IOS-1u · 20g · 1m — MVP 급여 탭 값
import Foundation
import SwiftData
import Testing
@testable import Pum

@MainActor
struct SoloPayrollTests {
    @Test func 기본은_지난달() {
        let month = SoloPayrollMonth(today: 20260115)
        #expect(month.year == 2025 && month.month == 12)
        #expect(SoloPayrollMonth.recentMonths(today: 20261019).first! == (2026, 10))
        #expect(SoloPayrollMonth.recentMonths(today: 20261019).count == 12)
    }

    /// 12개월이 지난 확정 명세서도 열 수 있다(#534)
    @Test func 오래된_확정_월은_최근_열두_달_아래에_이어진다() {
        let closed = [(2025, 3), (2026, 9), (2025, 10), (2025, 11)].map { (year: $0.0, month: $0.1) }
        let months = SoloPayrollMonth.selectableMonths(closed: closed, today: 20261019) // 최근: 2026.10 – 2025.11
        #expect(months.count == 14)
        #expect(months[11] == (2025, 11))
        #expect(months[12] == (2025, 10))
        #expect(months[13] == (2025, 3))
    }

    @Test func 마감_전_목록과_마감_뒤_목록() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try SoloPayroll.useCase(store.context).prepare(workplace, year: 2026, month: 9)

        let open = try SoloPayroll.record(workplace, year: 2026, month: 9, context: store.context)
        #expect(open.isSolo)
        #expect(open.stage == .needsReview)
        #expect(open.canConfirm)
        #expect(open.employees.first?.statusText == "마감 전")
        #expect(open.employees.first?.wageKindText == "시급")
        #expect(open.payDayText == "10월 8일") // 10일 토요일 · 9일 한글날
        let openSlip = try #require(try SoloPayroll.payslip(workplace, employeeID: "\(employee.persistentModelID)",
                                                        year: 2026, month: 9, context: store.context))
        #expect(openSlip.statusText == "마감 전")
        #expect(openSlip.isConsistent)

        try SoloPayroll.useCase(store.context).close(workplace, year: 2026, month: 9)
        let closed = try SoloPayroll.record(workplace, year: 2026, month: 9, context: store.context)
        #expect(closed.stage == .confirmed)
        #expect(!closed.showsConfirmButton)
        #expect(closed.employees.first?.statusText == "확정")
        #expect(closed.totalAmount == open.totalAmount)
        let slip = try #require(try SoloPayroll.payslip(workplace, employeeID: "\(employee.persistentModelID)",
                                                    year: 2026, month: 9, context: store.context))
        #expect(slip.statusText == "확정")
        #expect(slip.payDateText == "2026.10.08")
        #expect(slip.workSummary == "22일 · 176h")
        #expect(slip.netPay == closed.totalAmount)
    }

    @Test func 고친_날이_있는_직원만_확인() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try store.workDays.fillScheduled(for: employee, year: 2026, month: 9)
        let none = SoloPayroll.closingState(workplace, year: 2026, month: 9, confirmed: [])
        #expect(none.canClose)
        #expect(none.people.isEmpty)
        #expect(none.periodText == "9월 1일 – 30일")
        #expect(none.checked.map(\.subtitle) == ["예정대로 22일"])

        try WorkDayFixUseCase(workDays: store.workDays).execute(.absent, reason: "", for: employee, on: 20260915)
        let one = SoloPayroll.closingState(workplace, year: 2026, month: 9, confirmed: [])
        #expect(!one.canClose)
        let person = try #require(one.people.first)
        #expect(person.editedDayCount == 1)
        #expect(person.scheduledDayCount == 21)
        #expect(person.confirmSubtitle == "예정대로 21일 · 고친 날 1일")
        #expect(person.editedDays.first?.detailText == "결근")
        #expect(one.checked.isEmpty)

        let done = SoloPayroll.closingState(workplace, year: 2026, month: 9, confirmed: [person.id])
        #expect(done.canClose)
        #expect(done.checked.map(\.subtitle) == ["예정대로 21일 · 고친 날 1일"])
    }

    /// #517
    @Test func 화면의_확정_버튼도_같은_기준으로_꺼진다() throws {
        let store = try DataTestStore()
        let workplace = try store.workplaces.create(name: "품카페", isFiveOrMore: false, deduction: .none, payday: 10)
        let empty = try SoloPayroll.record(workplace, year: 2026, month: 9, context: store.context)
        #expect(!empty.canConfirm)
        #expect(empty.confirmTitle == "급여 확정하기") // 「미처리 0건 남음」이라고 하지 않는다
        let closing = SoloPayroll.closingState(workplace, year: 2026, month: 9, confirmed: [])
        #expect(!closing.canClose)
        #expect(closing.closeTitle == "9월 근무 마감")
        #expect(closing.closeHint == nil)

        let (cafe, _) = try store.makeEmployee(hireDayKey: 20261001)
        #expect(!SoloPayroll.closingState(cafe, year: 2026, month: 9, confirmed: []).canClose)
        #expect(SoloPayroll.closingState(cafe, year: 2026, month: 10, confirmed: []).canClose)
        #expect(try SoloPayroll.record(cafe, year: 2026, month: 10, context: store.context).canConfirm)
    }

    /// #519 — 전에는 근로조건 없는 직원이 빠진 채 0원 · 0명으로 보이고 확정도 할 수 있었다
    @Test func 계산할_수_없는_달은_0원이_아니라_오류() throws {
        let store = try DataTestStore()
        let workplace = try store.workplaces.create(name: "품카페", isFiveOrMore: false, deduction: .none, payday: 10)
        let employee = try store.employees.create(in: workplace, name: "이두리", phone: nil, birthDayKey: nil,
                                                  hireDayKey: 20260101, colorIndex: 1, memo: "")
        let id = "\(employee.persistentModelID)"
        let missing = MonthlyPayrollUseCase.Failure.missingTerms
        #expect(throws: missing) { try SoloPayroll.record(workplace, year: 2026, month: 9, context: store.context) }
        #expect(throws: missing) { try SoloPayroll.sendState(workplace, year: 2026, month: 9, context: store.context) }
        #expect(throws: missing) { try SoloPayroll.payslip(workplace, employeeID: id, year: 2026, month: 9, context: store.context) }
        #expect(throws: missing) { try SoloPayroll.pdfFile(workplace, employeeID: id, year: 2026, month: 9, context: store.context) }
        #expect(throws: missing) {
            try SoloPayrollBreakdown.state(workplace, employeeID: id, year: 2026, month: 9, context: store.context)
        }
    }
}
