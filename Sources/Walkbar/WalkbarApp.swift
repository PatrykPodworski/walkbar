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
    @AppStorage(MenuBarKey.order) private var order = MenuBarItem.stored(order: MenuBarItem().order)
    @AppStorage(MenuBarKey.units) private var units = MenuBarItem().units

    private var item: MenuBarItem {
        MenuBarItem(
            icon: icon, speed: speed, duration: duration, distance: distance, calories: calories, steps: steps,
            order: MenuBarItem.order(stored: order), units: units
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
