import Foundation
import SwiftData

/// 확정 명세서와 지금 근로조건으로 다시 계산한 지급 합계(세전)의 차이 — #503
struct ClosedPayrollDifference: Equatable {
    let employeeID: String
    let year: Int
    let month: Int
    let confirmedGross: Int
    let recalculatedGross: Int

    var amount: Int { recalculatedGross - confirmedGross }
}

extension MonthlyPayrollUseCase {
    /// 그해 마감한 달 중 마감한 뒤 근로조건이 바뀌어 명세서와 계산이 달라진 직원. 저장소는 바꾸지 않는다.
    /// 저장된 값에서 매번 구하므로 정정하기 전에는 없어지지 않는다.
    /// `amounts`(직원 id → 새 금액)가 있으면 그 금액을 저장하기 전에 미리 본다.
    func closedDifferences(_ workplace: Workplace, year: Int, amounts: [String: Int] = [:]) throws -> [ClosedPayrollDifference] {
        let closedMonths = (workplace.payrollMonths ?? [])
            .filter { $0.year == year && $0.isClosed }
            .sorted { $0.month < $1.month }
        return try closedMonths.flatMap { closed in
            let recalculated = try calculate(workplace, year: year, month: closed.month, fill: false, amounts: amounts)
            return recalculated.compactMap { pay in
                difference(pay, in: closed, isPreviewed: amounts["\(pay.employee.persistentModelID)"] != nil)
            }
        }
    }

    private func difference(_ pay: EmployeePayroll, in closed: PayrollMonth, isPreviewed: Bool) -> ClosedPayrollDifference? {
        let id = pay.employee.persistentModelID
        guard let slip = closed.payslips?.first(where: { $0.employee?.persistentModelID == id }),
              isPreviewed || changedAfterClosing(pay.employee, closed),
              slip.grossPay != pay.result.grossPay else { return nil }
        return ClosedPayrollDifference(employeeID: "\(id)", year: closed.year, month: closed.month,
                                       confirmedGross: slip.grossPay, recalculatedGross: pay.result.grossPay)
    }

    /// 그 달 계산에 쓰는 근로조건이 마감한 뒤에 만들어졌는지. 사업장 설정만 바꾼 달은 차액으로 보지 않는다
    private func changedAfterClosing(_ employee: Employee, _ closed: PayrollMonth) -> Bool {
        guard let closedAt = closed.closedAt,
              let terms = Self.terms(of: employee, year: closed.year, month: closed.month) else { return false }
        return terms.createdAt > closedAt
    }
}
