import SwiftUI
import UIKit

/// One text block of a reply (a heading, a list, a paragraph) in a read-only UITextView, so a long press selects any range
/// in place with the system's handles and Copy, Look Up, Translate and Share. SwiftUI's `Text` on iOS copies a whole text
/// only, and a context menu preview cannot take a drag. The selection menu gets "Remember" (the selection), "Read Aloud"
/// and "Copy Reply" (the whole reply) after the system's own items.
struct SelectableReplyBlock: View, Equatable {
    let text: String
    let size: CGFloat
    let scaledSize: CGFloat
    let font: ReplyFont

    var body: some View {
        SelectableReplyText(text: ReplyAttributedText.make(text, size: size, font: font))
    }
}

extension EnvironmentValues {
    /// The reply-level items of the selection menu. An environment value, not a field of the block, so the block keeps a
    /// plain synthesized `==` (a closure field made its conformance cross into the main actor, CI 46057480053).
    @Entry var replyMenuActions: ReplyMenuActions? = nil
}

struct ReplyMenuActions: Sendable {
    var isReading: @MainActor @Sendable () -> Bool
    var readAloud: @MainActor @Sendable () -> Void
    var copyReply: @MainActor @Sendable () -> Void
    var remember: (@MainActor @Sendable (String) -> Void)?
    /// Opens the report dialog for this reply (App Review 1.2). Nil for a reply that is still streaming.
    var report: (@MainActor @Sendable () -> Void)?
}

struct SelectableReplyText: UIViewRepresentable {
    let text: NSAttributedString

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var menu: ReplyMenuActions?
        /// What the view was given. Its own `attributedText` can differ, because UIKit fixes fonts, for emoji for one.
        private var shown: NSAttributedString?

        /// A reply that is written grows at its end. With a selection in it only that end is replaced, because a new text
        /// would drop the selection.
        func show(_ text: NSAttributedString, in view: UITextView) {
            guard shown != text else { return }
            let selection = view.selectedRange
            let kept = selection.length > 0 ? shown.map { ReplyAttributedText.sharedStart($0, text) } ?? 0 : 0
            shown = text
            guard selection.length > 0, NSMaxRange(selection) <= kept else {
                view.attributedText = text
                return
            }
            let storage = view.textStorage
            storage.replaceCharacters(
                in: NSRange(location: kept, length: storage.length - kept),
                with: text.attributedSubstring(from: NSRange(location: kept, length: text.length - kept)))
            if view.selectedRange != selection { view.selectedRange = selection }
        }

        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard let menu else { return UIMenu(children: suggestedActions) }
            let reading = menu.isReading()
            let read = UIAction(
                title: reading ? "Stop Reading" : "Read Aloud", image: UIImage(systemName: reading ? "stop" : "speaker.wave.2")
            ) { _ in MainActor.assumeIsolated { menu.readAloud() } }
            let copy = UIAction(title: "Copy Reply", image: UIImage(systemName: "doc.on.doc")) { _ in
                MainActor.assumeIsolated { menu.copyReply() }
            }
            var items: [UIMenuElement] = [read, copy]
            if let remember = menu.remember, range.length > 0 {
                let selected = (textView.text as NSString).substring(with: range)
                items.insert(UIAction(title: "Remember", image: UIImage(systemName: "brain")) { _ in
                    MainActor.assumeIsolated { remember(selected) }
                }, at: 0)
            }
            var groups = [UIMenu(options: .displayInline, children: items)]
            if let report = menu.report {
                let action = UIAction(title: "Report Reply", image: UIImage(systemName: "flag"), attributes: .destructive) { _ in
                    MainActor.assumeIsolated { report() }
                }
                groups.append(UIMenu(options: .displayInline, children: [action]))
            }
            return UIMenu(children: suggestedActions + groups)
        }
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: true)
        view.delegate = context.coordinator
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        // The window tint turns blue under a Quick Look preview; links and handles take the app's mono accent instead.
        let tint = UIColor(named: "AccentColor") ?? .label
        view.tintColor = tint
        view.linkTextAttributes = [.foregroundColor: tint]
        view.adjustsFontForContentSizeCategory = true
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.accessibilityIdentifier = "reply.text"
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.menu = context.environment.replyMenuActions
        context.coordinator.show(text, in: view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 10_000
        let fit = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? fit.width, height: ceil(fit.height))
    }
}
