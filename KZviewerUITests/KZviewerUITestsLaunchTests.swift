import XCTest

final class KZviewerUITestsLaunchTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testLaunchLightMode() throws {
        launchAndCapture(colorScheme: "light", attachmentName: "Launch Screen (Light)")
    }

    @MainActor
    func testLaunchDarkMode() throws {
        launchAndCapture(colorScheme: "dark", attachmentName: "Launch Screen (Dark)")
    }

    @MainActor
    private func launchAndCapture(colorScheme: String, attachmentName: String) {
        let app = XCUIApplication()
        app.launchArguments += ["-ui-testing"]
        app.launchEnvironment["UI_TEST_COLOR_SCHEME"] = colorScheme
        app.launch()

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = attachmentName
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
