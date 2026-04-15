import SwiftUI

@main
struct KZViewerApp: App {
    private var uiTestColorScheme: ColorScheme? {
        let value = ProcessInfo.processInfo.environment["UI_TEST_COLOR_SCHEME"]?.lowercased()
        switch value {
        case "light":
            return .light
        case "dark":
            return .dark
        default:
            return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(uiTestColorScheme)
        }
    }
}
