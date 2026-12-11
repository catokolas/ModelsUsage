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
            // Bars + gauge, matching the app icon (template image).
            Image(nsImage: MenuBarIcon.image)
        }
        .menuBarExtraStyle(.menu)
    }
}

/// Keeps the process alive after the main window closes so the
/// `MenuBarExtra` stays available. `MenuBarExtra` alone does not prevent
/// last-window-close termination.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// SwiftUI's `openWindow(id: "main")`, captured by `ContentView` when
    /// it first appears; the delegate can't reach the SwiftUI environment.
    @MainActor static var openMainWindow: (() -> Void)?

    func applicationShouldTerminateAfterLastWindowClosed(
        _ sender: NSApplication
    ) -> Bool {
        false
    }

    /// Dock click on the running app. Only steps in when the dashboard
    /// has been closed (red button) or minimised: SwiftUI doesn't reopen
    /// a closed `Window` scene itself here (the menu-bar item's window
    /// counts as "visible"). Otherwise defer to macOS's default handling,
    /// which gets Spaces right (single click raises, double click switches).
    @MainActor
    func applicationShouldHandleReopen(
        _ sender: NSApplication, hasVisibleWindows flag: Bool
    ) -> Bool {
        lastReopen = Date()
        return !Self.restoreMainWindowIfNeeded()
    }

    /// When the last Dock reopen event arrived. A Dock click both
    /// activates the app and sends a reopen; Cmd-Tab only activates.
    /// The activation handler uses this to leave Dock clicks alone.
    @MainActor private var lastReopen = Date.distantPast

    /// Cmd-Tab (and other activations, e.g. `open -a`) only activate the
    /// app — macOS sends no reopen event — so a closed or minimised
    /// dashboard would leave the app frontmost with nothing to show.
    /// And because the menu-bar item's window is on every Space, macOS
    /// considers the app to already have a window here and doesn't switch
    /// to the dashboard's Space, so bring it forward ourselves (ordering
    /// it front switches Spaces).
    ///
    /// Deferred briefly so (a) an unhide (Cmd-H, then Cmd-Tab) has made
    /// the window visible again, and (b) a Dock click's reopen event,
    /// which may arrive just after the activation, has been seen — Dock
    /// clicks keep their own Spaces behaviour (see above).
    @MainActor
    func applicationDidBecomeActive(_ notification: Notification) {
        let activatedAt = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
            guard NSApp.isActive, !NSApp.isHidden,
                  abs(lastReopen.timeIntervalSince(activatedAt)) > 0.5
            else { return }
            if !Self.restoreMainWindowIfNeeded(),
               let main = Self.mainWindow, !main.isOnActiveSpace {
                main.makeKeyAndOrderFront(nil)
            }
        }
    }

    /// The dashboard's NSWindow, if it exists. SwiftUI suffixes the
    /// identifier, so match by prefix.
    @MainActor static var mainWindow: NSWindow? {
        NSApp.windows.first {
            $0.identifier?.rawValue.hasPrefix("main") == true
        }
    }

    /// Brings the dashboard back if it was closed or minimised. Returns
    /// `true` if it did something, `false` if the window was already up.
    @MainActor @discardableResult
    static func restoreMainWindowIfNeeded() -> Bool {
        let main = mainWindow
        if let main, main.isMiniaturized {
            main.deminiaturize(nil)
            return true
        }
        if main?.isVisible != true {
            openMainWindow?()
            return true
        }
        return false
    }
}
