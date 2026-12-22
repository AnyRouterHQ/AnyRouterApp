import SwiftUI

extension View {
    /// The actions of a list row. A long press opens them as the system menu and VoiceOver offers the same ones, so a row
    /// has one list of actions and no swipe. Order: open or run, change, share, then what removes the row in `delete`.
    func rowActions<Actions: View, Delete: View>(
        @ViewBuilder _ actions: () -> Actions, @ViewBuilder delete: () -> Delete
    ) -> some View {
        let actions = actions()
        let delete = delete()
        return contextMenu {
            actions
            Section { delete }
        }
        .accessibilityActions {
            actions
            delete
        }
    }

    func rowActions<Actions: View>(@ViewBuilder _ actions: () -> Actions) -> some View {
        let actions = actions()
        return contextMenu { actions }.accessibilityActions { actions }
    }
}
