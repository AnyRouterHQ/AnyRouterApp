import SwiftUI

/// The account initials in the top bar, like other proactive agent apps: a tap opens Settings.
struct AccountAvatarButton: View {
    @Environment(AppState.self) private var app
    @Environment(ShellModel.self) private var shell
    @State private var image: UIImage?

    private var icon: AccountTabIconLogic.Icon { AccountTabIconLogic.icon(app.account.state, app.account.summary) }

    var body: some View {
        Button { shell.presentSettings() } label: {
            if let image {
                Image(uiImage: image)
            } else {
                Image(systemName: ShellSymbol.settings)
            }
        }
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityLabel("Settings")
        .accessibilityIdentifier("topbar.settings")
        .task(id: icon) { await draw() }
    }

    private func draw() async {
        guard case .person(let initials, let picture) = icon else { image = nil; return }
        image = AccountTabIcon.initials(initials)
        guard let picture, let photo = await AccountTabIcon.picture(picture), !Task.isCancelled else { return }
        image = photo
    }
}
