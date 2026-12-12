import AppKit
import SwiftUI
import SessionHistoryUI

@main
struct SessionHistoryExporterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Applies the saved interface language before the first window title is made.
        LanguageSettings.prepare()
    }

    var body: some Scene {
        WindowGroup(RootView.windowTitle) {
            RootView()
                .frame(minWidth: 960, minHeight: 600)
        }
        .defaultSize(width: 1320, height: 820)

        // Adds the app menu's 設定… item (⌘,) and its window.
        Settings {
            SettingsView()
        }
    }
}

/// Makes the app behave like a normal foreground app even when launched as a bare
/// executable (`swift run`), and quits when the last window closes.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate()
        AppIconManager.applySavedIcon()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
