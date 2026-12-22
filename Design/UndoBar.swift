import Accessibility
import SwiftUI

/// What was just deleted, and how to put it back.
struct UndoNotice: Identifiable {
    let id = UUID()
    let text: String
    let undo: @MainActor () -> Void
}

extension View {
    /// A bar at the bottom that names what was deleted and offers Undo. Put it before a bottom action bar, so it sits above it.
    func undoBar(_ notice: Binding<UndoNotice?>) -> some View { modifier(UndoBar(notice: notice)) }
}

private struct UndoBar: ViewModifier {
    @Binding var notice: UndoNotice?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl

    func body(content: Content) -> some View {
        content
            .safeAreaBar(edge: .bottom, spacing: 0) {
                ZStack {
                    if let notice { bar(notice) }
                }
                .animation(.default, value: notice?.id)
            }
            .task(id: notice?.id) {
                guard let notice else { return }
                AccessibilityNotification.Announcement(notice.text).post()
                // Finding the button takes longer with these two, so the bar waits for the next delete.
                guard !voiceOver, !switchControl else { return }
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { self.notice = nil }
            }
    }

    /// A floating control, so it carries its own glass: the system has no undo bar to use here.
    private func bar(_ notice: UndoNotice) -> some View {
        HStack(spacing: 8) {
            Text(notice.text)
                .font(.subheadline)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                self.notice = nil
                notice.undo()
            } label: {
                Text("Undo").fontWeight(.semibold).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("undo")
        }
        .padding(.horizontal, 16)
        .glassEffect(.regular, in: .capsule)
        .frame(maxWidth: 560)
        .padding(.horizontal)
        .padding(.bottom, 8)
        .transition(transition)
    }

    private var transition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom))
    }
}
