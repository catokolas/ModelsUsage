import SwiftUI
import ModelsUsageKit

@main
struct ModelsUsageApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = UsageModel()

    var body: some Scene {
        // Single-window scene (Window, not WindowGroup) so the menu
        // bar's `openWindow(id:)` focuses the existing window instead of
        // spawning duplicates.
        Window("Models Usage", id: "main") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 720, minHeight: 480)
                // Scale fonts to the user's preset. `.id` replaces the view
                // tree when the preset changes so SwiftUI re-renders every
                // Text at the new size (it doesn't react to a live change).
                .environment(\.appFontScale, model.fontSize.sizeScale)
                .environment(\.dynamicTypeSize, model.fontSize.dynamicTypeSize)
                .id(model.fontSize)
                .task { await model.start() }
        }
        .defaultSize(width: 980, height: 720)

        MenuBarExtra {
            MenuBarContent()
                .environmentObject(model)
        } label: {
            Image(systemName: "chart.bar.fill")
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}

/// Keeps the process alive after the main window closes so the
/// `MenuBarExtra` stays available. `MenuBarExtra` alone does not prevent
/// last-window-close termination.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(
        _ sender: NSApplication
    ) -> Bool {
        false
    }
}
