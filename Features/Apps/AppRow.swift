import SwiftUI

/// One row of the Apps list: a native link with a symbol, the app's name and one line under it.
struct AppRow: View {
    let model: AppRowModel
    let route: AppsRoute

    var body: some View {
        NavigationLink(value: route) {
            Label {
                VStack(alignment: .leading) {
                    Text(model.title).font(.headline)
                    subtitle
                }
            } icon: {
                Image(systemName: model.symbol)
            }
        }
        .accessibilityIdentifier(model.identifier)
    }

    /// A lock, not a color, marks a row that needs sign-in.
    @ViewBuilder
    private var subtitle: some View {
        if model.needsSignIn {
            Label(model.subtitle, systemImage: "lock").font(.subheadline).foregroundStyle(.secondary)
        } else {
            Text(model.subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
