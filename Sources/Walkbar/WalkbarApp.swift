import SwiftUI
import WalkbarCore

@main
struct WalkbarApp: App {
    @StateObject private var pad = Pad()
    @AppStorage(MenuBarKey.icon) private var icon = MenuBarItem().icon
    @AppStorage(MenuBarKey.speed) private var speed = MenuBarItem().speed
    @AppStorage(MenuBarKey.duration) private var duration = MenuBarItem().duration
    @AppStorage(MenuBarKey.distance) private var distance = MenuBarItem().distance
    @AppStorage(MenuBarKey.calories) private var calories = MenuBarItem().calories
    @AppStorage(MenuBarKey.steps) private var steps = MenuBarItem().steps

    private var item: MenuBarItem {
        MenuBarItem(
            icon: icon, speed: speed, duration: duration, distance: distance, calories: calories, steps: steps
        )
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(pad: pad)
        } label: {
            if item.showsIcon(status: pad.status, kcal: pad.kcal) {
                Image(systemName: "figure.walk")
            }
            if let text = item.text(status: pad.status, kcal: pad.kcal) {
                Text(text).monospacedDigit()
            }
        }
        .menuBarExtraStyle(.window)
    }
}
