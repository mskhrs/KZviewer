import XCTest

@MainActor
final class KZviewerUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-ui-testing"]
        app.launch()
    }

    func testAppLaunchesAndShowsWindow() throws {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
    }

    func testAppMenuBarIsAvailable() throws {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
        XCTAssertTrue(app.menuBars.firstMatch.waitForExistence(timeout: 5))
    }
}
