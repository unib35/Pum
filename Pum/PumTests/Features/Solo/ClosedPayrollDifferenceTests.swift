// #503 — 마감한 달과 새 금액이 충돌하면 명세서는 그대로 두고 차이를 알아낸다
import Foundation
import SwiftData
import Testing
@testable import Pum

@MainActor
struct ClosedPayrollDifferenceTests {
    private func useCase(_ store: DataTestStore) -> MonthlyPayrollUseCase {
        MonthlyPayrollUseCase(employees: store.employees, workDays: store.workDays, payroll: store.payroll)
    }
    private func id(_ employee: Employee) -> String { "\(employee.persistentModelID)" }
    private func terms(_ amount: Int, from day: Int) -> WorkTerms {
        WorkTerms(effectiveFromDayKey: day, wageType: .hourly, amount: amount, workWeekdays: [1, 2, 3, 4, 5],
                  startMinute: 540, endMinute: 1080, breakMinutes: 60)
    }

    @Test func 마감한_1월은_명세서를_두고_차액만_알린다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try useCase(store).close(workplace, year: 2027, month: 1)
        #expect(try useCase(store).closedDifferences(workplace, year: 2027).isEmpty)

        let expected = ClosedPayrollDifference(employeeID: id(employee), year: 2027, month: 1,
                                               confirmedGross: 2_146_560, recalculatedGross: 2_225_600)
        // 저장하기 전에 미리
        #expect(try useCase(store).closedDifferences(workplace, year: 2027, amounts: [id(employee): 10_700]) == [expected])
        // 저장한 뒤에도 정정 전에는 계속
        try store.employees.addTerms(terms(10_700, from: 20270101), to: employee)
        #expect(try useCase(store).closedDifferences(workplace, year: 2027) == [expected])
        #expect(expected.amount == 79_040)

        let slips = try store.payroll.findMonth(of: workplace, year: 2027, month: 1)?.payslips
        #expect(slips?.map(\.grossPay) == [2_146_560])
    }

    @Test func 마감하지_않은_달과_작년은_충돌이_아니다() throws {
        let store = try DataTestStore()
        let (workplace, employee) = try store.makeEmployee()
        try useCase(store).close(workplace, year: 2026, month: 12)
        try useCase(store).prepare(workplace, year: 2027, month: 1)
        try store.employees.addTerms(terms(10_700, from: 20270101), to: employee)

        #expect(try useCase(store).closedDifferences(workplace, year: 2026).isEmpty)
        #expect(try useCase(store).closedDifferences(workplace, year: 2027).isEmpty)
        let january = try #require(try useCase(store).calculate(workplace, year: 2027, month: 1).first)
        #expect(january.result.grossPay == 2_225_600) // 열린 달은 새 금액으로 계산한다
    }

    @Test func 금액이_바뀐_직원만_그리고_명세서가_있는_직원만() throws {
        let store = try DataTestStore()
        let (workplace, raised) = try store.makeEmployee(name: "김하나")
        let kept = try store.employees.create(in: workplace, name: "이두리", phone: nil, birthDayKey: nil,
                                              hireDayKey: 20260101, colorIndex: 1, memo: "")
        try store.employees.addTerms(terms(12_000, from: 20260101), to: kept)
        try useCase(store).close(workplace, year: 2027, month: 1)
        let late = try store.employees.create(in: workplace, name: "박세나", phone: nil, birthDayKey: nil,
                                              hireDayKey: 20270104, colorIndex: 2, memo: "") // 마감한 뒤 등록
        try store.employees.addTerms(terms(10_700, from: 20270104), to: late)
        try store.employees.addTerms(terms(10_700, from: 20270101), to: raised)

        #expect(try useCase(store).closedDifferences(workplace, year: 2027).map(\.employeeID) == [id(raised)])
    }

    @Test func 사업장_설정만_바꾼_달은_차액이_아니다() throws {
        let store = try DataTestStore()
        let (workplace, _) = try store.makeEmployee()
        try store.employees.addTerms(WorkTerms(effectiveFromDayKey: 20260102, wageType: .hourly, amount: 10_320,
                                               workWeekdays: [1, 2, 3, 4, 5], startMinute: 540, endMinute: 1200,
                                               breakMinutes: 60), to: try #require(workplace.employees?.first))
        try useCase(store).close(workplace, year: 2027, month: 1)
        try store.workplaces.update(workplace) { $0.isFiveOrMore = true } // 연장 가산이 붙는 조건
        #expect(try useCase(store).closedDifferences(workplace, year: 2027).isEmpty)
    }
}
