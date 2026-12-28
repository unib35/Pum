// #524 — 저장이 실패하면 바꾼 값이 남지 않고, 다시 해도 두 개가 되지 않는다
import Foundation
import SwiftData
import Testing
@testable import Pum

@MainActor
struct SaveFailureTests {
    /// 읽기 전용으로 다시 연 저장소 — 모든 저장이 실패한다
    private func readOnlyStore(at url: URL) throws -> ModelContainer {
        try ModelContainer(for: PumModelContainer.schema, configurations: [
            ModelConfiguration(schema: PumModelContainer.schema, url: url, allowsSave: false, cloudKitDatabase: .none),
        ])
    }

    private func withSavedStore(_ body: (ModelContext) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.store")
        do {
            let writable = try ModelContainer(for: PumModelContainer.schema, configurations: [
                ModelConfiguration(schema: PumModelContainer.schema, url: url, cloudKitDatabase: .none),
            ])
            let workplace = try SwiftDataWorkplaceRepository(context: writable.mainContext)
                .create(name: "품카페", isFiveOrMore: false, deduction: .none, payday: 10)
            let employees = SwiftDataEmployeeRepository(context: writable.mainContext)
            let employee = try employees.create(in: workplace, name: "김민지", phone: nil, birthDayKey: nil,
                                                hireDayKey: 20260101, colorIndex: 0, memo: "")
            try employees.addTerms(WorkTerms(effectiveFromDayKey: 20260101, wageType: .hourly, amount: 10_320,
                                             workWeekdays: [1, 2, 3, 4, 5], startMinute: 540, endMinute: 1080,
                                             breakMinutes: 60), to: employee)
        }
        let container = try readOnlyStore(at: url)
        try withExtendedLifetime(container) { try body(container.mainContext) }
    }

    @Test func 만들기가_실패하면_남지_않는다() throws {
        try withSavedStore { context in
            let workplaces = SwiftDataWorkplaceRepository(context: context)
            #expect(throws: (any Error).self) {
                try workplaces.create(name: "둘째 카페", isFiveOrMore: false, deduction: .none, payday: 10)
            }
            #expect(!context.hasChanges)
            let names = try workplaces.all().map(\.name)
            #expect(names == ["품카페"])
        }
    }

    @Test func 고치기가_실패하면_예전_값으로_돌아간다() throws {
        try withSavedStore { context in
            let workplaces = SwiftDataWorkplaceRepository(context: context)
            let workplace = try #require(try workplaces.all().first)
            #expect(throws: (any Error).self) {
                try workplaces.update(workplace) { $0.name = "바뀐 이름" }
            }
            #expect(workplace.name == "품카페")
            #expect(!context.hasChanges)
        }
    }

    @Test func 근무_고치기가_실패하면_그날_기록이_남지_않는다() throws {
        try withSavedStore { context in
            let employee = try #require(try context.fetch(FetchDescriptor<Employee>()).first)
            let workDays = SwiftDataWorkDayRepository(context: context)
            for _ in 0..<2 { // 다시 눌러도 같다
                #expect(throws: (any Error).self) { try workDays.markAbsent(employee, on: 20260901, reason: "", at: .now) }
            }
            #expect(employee.workDays?.isEmpty == true)
            #expect(!context.hasChanges)
        }
    }

    /// 묶음 끝의 저장이 실패하는 경우 — 마감 · 직원 등록
    @Test func 마감_저장이_실패하면_명세서도_마감도_없다() throws {
        try withSavedStore { context in
            let workplace = try #require(try SwiftDataWorkplaceRepository(context: context).all().first)
            let payroll = SwiftDataPayrollRepository(context: context)
            let useCase = MonthlyPayrollUseCase(employees: SwiftDataEmployeeRepository(context: context),
                                                workDays: SwiftDataWorkDayRepository(context: context), payroll: payroll)
            #expect(throws: (any Error).self) { try useCase.close(workplace, year: 2026, month: 9) }
            let slips = try context.fetch(FetchDescriptor<Payslip>())
            #expect(slips.isEmpty)
            #expect(!workplace.isPayrollClosed(year: 2026, month: 9))
            #expect(!context.hasChanges)
        }
    }

    @Test func 직원_등록_저장이_실패하면_다시_눌러도_남지_않는다() throws {
        try withSavedStore { context in
            let workplace = try #require(try SwiftDataWorkplaceRepository(context: context).all().first)
            let useCase = RegisterEmployeeUseCase(employees: SwiftDataEmployeeRepository(context: context),
                                                  workDays: SwiftDataWorkDayRepository(context: context), today: { 20261019 })
            let input = EmployeeRegistration(name: "이두리", phone: nil, hireDayKey: 20261001, wageType: .hourly, amount: 10_320,
                                             weekdays: [1, 2], startMinute: 540, endMinute: 1080, breakMinutes: 60)
            for _ in 0..<2 {
                #expect(throws: (any Error).self) { try useCase.execute(input, in: workplace) }
            }
            let names = try context.fetch(FetchDescriptor<Employee>()).map(\.name)
            #expect(names == ["김민지"])
            #expect(workplace.employees?.count == 1)
            #expect(!context.hasChanges)
        }
    }

    @Test func 사업장_만들기가_색에서_실패하면_사업장도_없다() throws {
        let store = try DataTestStore()
        struct Boom: Error {}
        #expect(throws: Boom.self) {
            try store.workplaces.inTransaction {
                try store.workplaces.create(name: "품카페", isFiveOrMore: false, deduction: .none, payday: 10)
                throw Boom()
            }
        }
        #expect(try store.count(Workplace.self) == 0)
    }
}
