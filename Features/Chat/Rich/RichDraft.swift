import SwiftUI

/// A text the person will send. The app never sends it: the button opens the share sheet.
struct RichDraft: View {
    let title: String?
    let text: String
    let isWhole: Bool

    var body: some View {
        RichCardFrame(title: title, subtitle: String(localized: "A draft")) {
            if text.isEmpty { RichPlaceholderRow() } else { Text(text).textSelection(.enabled) }
            if isWhole {
                ShareLink(item: text) {
                    Text("Share…").prominentLabel().frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 4)
                .accessibilityIdentifier("reply.card.draft.share")
                Text("You send it yourself, in the app you pick.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
