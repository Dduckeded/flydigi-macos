import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Quit the whole app when the last window closes, so no Dock tile is left
    /// behind with no window to bring forward.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// The window may be closed while the Wine engine keeps running. Stop the
    /// driver only when the user really quits, not on a mere window close.
    func applicationWillTerminate(_ notification: Notification) {
        guard DriverLauncher.engineRunning() else { return }
        DriverLauncher.stop(killServer: false)
    }
}

@main
struct MacSpaceStationApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = StationModel()

    var body: some Scene {
        WindowGroup("飞智空间站") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 980, minHeight: 720)
        }
        .defaultSize(width: 1120, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
