import SwiftUI

extension View {
    /// Tells quick actions that a timer is counting, so a tap on the Lock Screen does not stop it.
    func blocksQuickActions(while busy: Bool) -> some View {
        onChange(of: busy) { _, busy in QuickActionRouter.shared.isTimerBusy = busy }
            .onDisappear { QuickActionRouter.shared.isTimerBusy = false }
    }

    /// Shared overflow menu (Equipment / Settings / About) used by every tab root.
    /// Keeping it in one place guarantees the three tabs stay visually identical.
    func darkroomOverflowMenu() -> some View {
        toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Menu {
                    NavigationLink(destination: EquipmentLibraryView()) {
                        Label("Equipment", systemImage: "tray.full")
                    }
                    NavigationLink(destination: SettingsView()) {
                        Label("Settings", systemImage: "gearshape")
                    }
                    NavigationLink(destination: AboutView()) {
                        Label("About", systemImage: "info.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
            }
        }
    }
}
