import SwiftUI

struct AppRow: View {
    let model: AppRowModel
    let route: AppsRoute

    var body: some View {
        NavigationLink(value: DetailRoute.apps(route)) {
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

    @ViewBuilder
    private var subtitle: some View {
        if model.needsSignIn {
            Label(model.subtitle, systemImage: "lock").font(.subheadline).foregroundStyle(.secondary)
        } else {
            Text(model.subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
