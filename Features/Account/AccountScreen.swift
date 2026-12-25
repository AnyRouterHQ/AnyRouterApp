import SwiftUI

/// Settings > account: what the account has left, its links, Sign Out and Delete Account.
struct AccountScreen: View {
    @Environment(AppState.self) private var app
    @Environment(ModelStore.self) private var models
    @Environment(\.dismiss) private var dismiss
    @Environment(\.allowsPurchaseLinks) private var allowsPurchaseLinks
    @State private var confirmsDelete = false
    @State private var isDeleting = false
    @State private var deleteError: String?

    private static let dashboardURL = URL(string: "https://anyrouter.dev/dashboard")!
    private static let providerKeysURL = URL(string: "https://anyrouter.dev/dashboard/byok")!

    private var facts: [AccountSummary.Fact] { app.account.summary?.facts ?? [] }

    var body: some View {
        List {
            Section { AccountHeader(summary: app.account.summary) }
            if !facts.isEmpty {
                Section {
                    ForEach(facts) { LabeledContent($0.title, value: $0.value) }
                }
            }
            // The dashboard sells credits, so outside the US storefront it is not linked (App Review 3.1.1).
            if allowsPurchaseLinks { linksSection }
            Section {
                Button("Sign Out", role: .destructive) { signOut() }
                    .accessibilityIdentifier("account.sign-out")
            }
            deleteSection
        }
        .disabled(isDeleting)
        .accessibilityIdentifier("account.page")
        .refreshable { await app.account.refreshSummary() }
        .onChange(of: app.account.state.isSignedIn) { _, isSignedIn in
            if !isSignedIn { dismiss() }
        }
        .alert("Couldn't Delete Account", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteError ?? "")
        }
    }

    private var linksSection: some View {
        Section {
            Link(destination: Self.providerKeysURL) {
                ListRow("Provider Keys", icon: { Image(systemName: "key") }) { OutboundArrow() }
            }
            Link(destination: Self.dashboardURL) {
                ListRow("AnyRouter Dashboard", icon: { Image(systemName: "gauge.with.dots.needle.50percent") }) { OutboundArrow() }
            }
        }
        .foregroundStyle(.primary)
        .accessibilityHint("Opens in Safari")
    }

    /// App Review 5.1.1(v) needs deletion findable in the app, not on the main screen (operator, 2026-12-04).
    private var deleteSection: some View {
        Section {
            Button("Delete Account", role: .destructive) { confirmsDelete = true }
                .accessibilityIdentifier("account.delete")
                .confirmationDialog("Delete your AnyRouter account?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                    Button("Delete Account", role: .destructive) { deleteAccount() }
                        .accessibilityIdentifier("account.delete.confirm")
                } message: {
                    Text("Your account, keys and credits are deleted and you are signed out. This cannot be undone. Chats and models on this device stay until you delete them in Settings > Privacy.")
                }
        }
    }

    private func signOut() {
        Task {
            await app.account.signOut()
            await models.refresh()
        }
    }

    private func deleteAccount() {
        isDeleting = true
        Task {
            do {
                try await app.deleteAccount()
                await app.account.signOut()
                await models.refresh()
            } catch {
                deleteError = AccountClient.failureText(error, action: "delete your account")
            }
            isDeleting = false
        }
    }
}

/// The picture, the name and up to two lines under it: the account row of Settings and the top of the account page.
struct AccountHeader: View {
    let summary: AccountSummary?
    var subtitle: String?

    var body: some View {
        HStack(spacing: 12) {
            AccountAvatar(url: summary?.avatarURL, initials: summary?.initials ?? "A")
            VStack(alignment: .leading, spacing: 2) {
                // No line limit: at large text sizes two lines still cut the name and the email (accessibility audit, Settings).
                Text(summary?.title ?? "AnyRouter account").font(.headline)
                if let text = subtitle ?? summary?.emailLine {
                    Text(text).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct AccountAvatar: View {
    let url: URL?
    let initials: String
    /// Grows with the name beside it (the audit flagged a fixed 48 pt as Dynamic Type unsupported).
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 48
    /// Not an `AsyncImage`, which leaves the picture in the shared web cache after a sign-out.
    @State private var photo: UIImage?

    var body: some View {
        Group {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                // The accent is white in dark mode, so the initials take the background color to stay readable on it.
                Text(initials).font(.headline).foregroundStyle(Color(.systemBackground))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ARPalette.tint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
        .task(id: url) {
            photo = nil
            guard let url, let loaded = await AccountTabIcon.photo(url), !Task.isCancelled else { return }
            photo = loaded
        }
    }
}
