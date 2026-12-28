// #516 — 24g 급여일 선택 시트(DEC-039)
import Testing
@testable import Pum

struct PaydaySheetTests {
    @Test func 급여일_문구() {
        #expect(PaydaySheetState.text(10) == "매월 10일")
        #expect(PaydaySheetState.text(31) == "매월 말일")
        #expect(PaydaySheetState.periodText == "전월 1일 – 말일 근무분")
    }

    @Test func 자주_쓰는_날이면_그_줄이_선택된다() {
        let state = PaydaySheetState(payday: 25)
        #expect(!state.isPickingOther)
        #expect(state.isSelected(25))
        #expect(!state.isSelected(10))
    }

    @Test func 다른_날이면_다른_날짜_고르기가_선택된다() {
        let state = PaydaySheetState(payday: 5)
        #expect(state.isPickingOther)
        #expect(!state.isSelected(10))
        #expect(PaydaySheetState(payday: 40).payday == 31)
    }

    @Test func 다른_날짜로_옮기면_휠에_있는_날로() {
        var state = PaydaySheetState(payday: 31)
        state.pickOther()
        #expect(state.isPickingOther)
        #expect(state.payday == 30)
        state.select(10)
        #expect(!state.isPickingOther)
        #expect(state.payday == 10)
    }
}
