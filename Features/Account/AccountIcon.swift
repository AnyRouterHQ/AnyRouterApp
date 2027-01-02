import SwiftUI

/// The picture or the initials of the account, and the gear while nobody is signed in.
struct AccountIcon: View {
    @Environment(AppState.self) private var app
    @State private var image: UIImage?

    private var icon: AccountTabIconLogic.Icon { AccountTabIconLogic.icon(app.account.state, app.account.summary) }

    var body: some View {
        Group {
            if let image { Image(uiImage: image) } else { Image(systemName: ShellSymbol.settings) }
        }
        .task(id: icon) { await draw() }
    }

    private func draw() async {
        guard case .person(let initials, let picture) = icon else { image = nil; return }
        image = AccountTabIcon.initials(initials)
        guard let picture, let photo = await AccountTabIcon.picture(picture), !Task.isCancelled else { return }
        image = photo
    }
}
