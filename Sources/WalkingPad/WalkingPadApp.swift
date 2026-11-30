import SwiftUI

@main
struct WalkingPadApp: App {
    @StateObject private var pad = Pad()

    var body: some Scene {
        MenuBarExtra {
            PanelView(pad: pad)
        } label: {
            Image(systemName: "figure.walk")
            if let status = pad.status, status.isRunning {
                Text(String(format: "%.1f", status.speedKmh))
            }
        }
        .menuBarExtraStyle(.window)
    }
}
