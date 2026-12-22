import SwiftUI

/// What a user can do with an AnyRouter model: the long press menu of its rows and the buttons on its page.
@MainActor
struct CloudModelActions {
    let models: ModelStore

    @ViewBuilder
    func menu(_ model: ModelDescriptor, showDetails: (() -> Void)? = nil) -> some View {
        let starred = models.cloudPrefs.isStarred(model)
        // Only a chat model can be the default, and `models` holds just those.
        if models.selected?.id != model.id, models.models.contains(where: { $0.id == model.id && $0.isInstalled }) {
            Button("Set as Default", systemImage: "checkmark.circle") { models.select(model) }
        }
        if let showDetails { Button("Details", systemImage: "info.circle", action: showDetails) }
        Button(starred ? "Unstar" : "Star", systemImage: starred ? "star.slash" : "star") { models.toggleStar(model) }
        if models.cloudPrefs.isHidden(model) {
            Button("Show in Lists", systemImage: "eye") { models.unhide(model) }
        } else {
            Button("Hide", systemImage: "eye.slash") { models.hide(model) }
        }
    }
}
