import XCTest

/// MVP 사장님 흐름(#532) — 메모리 저장소로 열어 기기에 저장된 값을 건드리지 않는다
final class SoloPayrollFlowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// 1u → 20g → 1u: 지난달 급여를 마감하면 확정으로 바뀌고 다시 마감할 수 없다
    @MainActor
    func test지난달_급여를_마감하면_확정으로_바뀐다() throws {
        let app = launch(["-PumSeed", "demo", "-PumTab", "pay"])

        XCTAssertTrue(row(app, name: "김하나", status: "마감 전").waitForExistence(timeout: 30))
        app.buttons["급여 확정하기"].firstMatch.tap()

        let close = app.buttons.matching(NSPredicate(format: "label ENDSWITH '월 근무 마감'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()

        XCTAssertTrue(row(app, name: "김하나", status: "확정").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["명세서 보내기"].exists)
        XCTAssertFalse(app.buttons["급여 확정하기"].exists)
    }

    /// 2i: 저장된 사업장이 없으면 만들기부터 시작한다
    @MainActor
    func test처음_열면_사업장_만들기가_나온다() throws {
        let app = launch([])
        XCTAssertTrue(app.staticTexts["사업장을 만들어요"].waitForExistence(timeout: 30))
    }

    /// 4c → 24g → 4c: 시트가 탭 바까지 덮고, 고른 급여일이 설정에 남는다
    @MainActor
    func test급여일_시트는_탭_바를_덮고_고른_날을_저장한다() throws {
        let app = launch(["-PumSeed", "demo", "-PumTab", "settings"])
        let payday = button(app, startingWith: "기본 급여일")
        XCTAssertTrue(payday.waitForExistence(timeout: 30))
        XCTAssertTrue(app.buttons["직원"].exists)
        payday.tap()

        let day25 = button(app, startingWith: "매월 25일")
        XCTAssertTrue(day25.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["직원"].exists, "시트가 열린 동안에는 다른 탭으로 갈 수 없다")
        day25.tap()
        app.buttons["확인"].tap()

        XCTAssertTrue(app.buttons["직원"].waitForExistence(timeout: 10))
        XCTAssertTrue(payday.label.contains("매월 25일"), payday.label)
    }

    @MainActor
    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-PumApp", "solo", "-PumStore", "memory"] + arguments
        app.launch()
        return app
    }

    @MainActor
    private func button(_ app: XCUIApplication, startingWith text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    @MainActor
    private func row(_ app: XCUIApplication, name: String, status: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@", name, status)).firstMatch
    }
}
