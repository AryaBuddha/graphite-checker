import SwiftUI
import GraphiteCheckerCore

@main
struct GraphiteCheckerApp: App {
    @State private var store = StacksStore()

    var body: some Scene {
        MenuBarExtra {
            StackListView(store: store)
        } label: {
            // The label lives in the menu bar permanently, so its .task is
            // the reliable place to kick off the background refresh loop.
            MenuBarIcon(status: store.aggregateStatus)
                .task { store.startAutoRefresh() }
        }
        .menuBarExtraStyle(.window)
    }
}

/// Distinct symbol per status: menu bar items are often rendered as template
/// images, so shape — not just color — must carry the signal.
struct MenuBarIcon: View {
    let status: AggregateStatus

    var body: some View {
        switch status {
        case .failing:
            Image(systemName: "xmark.square.fill")
                .foregroundStyle(.red)
        case .running:
            Image(systemName: "circle.dotted.and.circle")
                .foregroundStyle(.yellow)
        case .allClear:
            Image(systemName: "square.3.layers.3d.top.filled")
        }
    }
}
