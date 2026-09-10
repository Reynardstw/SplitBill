import XCTest

final class SplitBillUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSignedOutLaunchShowsAuthentication() throws {
        let app = XCUIApplication()
        app.launchArguments.append("--ui-testing-signed-out")
        app.launch()

        XCTAssertTrue(app.navigationBars["SplitBill"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Log In"].exists)
        XCTAssertTrue(app.buttons["Sign Up"].exists)
    }
}
