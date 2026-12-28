// #500 — 확정 명세서는 확정할 때의 사업장 이름 · 지급일을 남긴다(설정을 바꿔도 과거 명세서는 그대로)
import Foundation
import SwiftData
import Testing
@testable import Pum

@MainActor
struct PayslipSnapshotTests {
    // makeEmployee: 사업장 「품카페」, 급여일 10일 — 9월분은 10월 8일(10일 토요일 · 9일 한글날)
    private func closedSeptemberThenRenamed() throws -> (DataTestStore, Workplace, Employee) {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try SoloPayroll.useCase(store.context).close(workplace, year: 2026, month: 9)
        try store.workplaces.update(workplace) {
            $0.name = "품베이커리"
            $0.payday = 25
        }
        return (store, workplace, employee)
    }

    @Test func 마감하면_사업장_이름과_지급일을_함께_저장한다() throws {
        let (store, workplace, _) = try closedSeptemberThenRenamed()
        let month = try #require(try store.payroll.findMonth(of: workplace, year: 2026, month: 9))
        let slip = try #require(try store.payroll.payslips(in: month).first)
        #expect(slip.workplaceName == "품카페")
        #expect(slip.payDayKey == 20261008)
    }

    @Test func 설정을_바꿔도_확정_명세서는_그때_값() throws {
        let (store, workplace, employee) = try closedSeptemberThenRenamed()
        let slip = try #require(try SoloPayroll.payslipWithTrace(workplace, employeeID: "\(employee.persistentModelID)",
                                                             year: 2026, month: 9, context: store.context))
        #expect(slip.record.workplaceName == "품카페")
        #expect(slip.record.payDateText == "2026.10.08")
        #expect(try SoloPayroll.record(workplace, year: 2026, month: 9, context: store.context).payDayText == "10월 8일")
        #expect(try SoloPayroll.sendState(workplace, year: 2026, month: 9, context: store.context).monthText
                == "2026년 9월분 · 지급일 10월 8일")
    }

    @Test func 마감_전_달은_지금_설정을_따른다() throws {
        let (store, workplace, employee) = try closedSeptemberThenRenamed()
        let slip = try #require(try SoloPayroll.payslipWithTrace(workplace, employeeID: "\(employee.persistentModelID)",
                                                             year: 2026, month: 10, context: store.context))
        #expect(slip.record.workplaceName == "품베이커리")
        #expect(slip.record.payDateText == "2026.11.25")
    }

    @Test func 값이_없는_예전_명세서는_지금_설정() throws {
        let (store, workplace, employee) = try closedSeptemberThenRenamed()
        let month = try #require(try store.payroll.findMonth(of: workplace, year: 2026, month: 9))
        let saved = try #require(try store.payroll.payslips(in: month).first)
        saved.workplaceName = ""
        saved.payDayKey = 0

        let slip = try #require(try SoloPayroll.payslipWithTrace(workplace, employeeID: "\(employee.persistentModelID)",
                                                             year: 2026, month: 9, context: store.context))
        #expect(slip.record.workplaceName == "품베이커리")
        #expect(slip.record.payDateText == "2026.10.23") // 25일 일요일
    }

    @Test func 지급일은_다음_달_그_날_말일을_넘지_않는다() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        try store.workplaces.update(workplace) { $0.payday = 31 }
        #expect(workplace.payDayKey(year: 2026, month: 3) == 20260430)
        #expect(workplace.payDayKey(year: 2026, month: 11) == 20261231)
    }
}
