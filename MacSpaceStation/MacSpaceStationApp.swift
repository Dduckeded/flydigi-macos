import SwiftUI

@main
struct MacSpaceStationApp: App {
    @StateObject private var model = StationModel()

    var body: some Scene {
        WindowGroup("飞智空间站") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 980, minHeight: 720)
        }
        .defaultSize(width: 1120, height: 780)
    }
}
