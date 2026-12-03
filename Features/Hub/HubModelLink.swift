import SwiftUI

/// A model row that opens its page, with the swipe and context actions every model list shares.
struct HubModelLink: View {
    let entry: LocalModelEntry
    let actions: LocalModelActions

    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models

    var body: some View {
        let id = entry.id
        let state = app.hub.downloadState(for: id)
        NavigationLink {
            ModelDetailView(entry: entry)
        } label: {
            ModelRow(entry: entry, state: state, isDefault: models.selected?.id == id && state == .installed)
        }
        .swipeActions(edge: .trailing) { actions.swipe(entry, state: state) }
        .contextMenu { actions.menu(entry, state: state) }
    }
}
