import SwiftUI

/// A question with two to five answers. One: a tap answers at once. Several: tick, then the button. What is sent is what
/// the person read, as their own message. They can always type instead.
struct RichChoice: View {
    let title: String?
    let choice: RichCard.Choice
    let source: String?
    let id: String?
    @Environment(\.richReply) private var reply
    @Environment(\.richAnswer) private var answerElsewhere
    @Environment(ChatViewModel.self) private var chat: ChatViewModel?
    @State private var ticked: Set<Int> = []

    var body: some View {
        let chosen = id.map { RichStateStore.shared.rows(of: $0) } ?? []
        let canAnswer = id != nil && chosen.isEmpty && (answerElsewhere != nil || chat != nil && reply.canAnswer)
        RichCardFrame(title: title, subtitle: choice.takesMany ? String(localized: "Choose any") : nil, footnote: source) {
            if choice.options.isEmpty { RichPlaceholderRow() }
            RichRows(items: choice.options) { index, option in
                RichTickRow(
                    mark: choice.takesMany ? .square : .circle, isOn: chosen.contains(index) || ticked.contains(index),
                    text: option.title, detail: option.detail, note: option.isSuggested ? RichCard.suggested : nil,
                    action: canAnswer ? { tap(index) } : nil)
            }
            if canAnswer {
                if choice.takesMany {
                    Button { send(ticked) } label: {
                        Text("Use These \(ticked.count)").prominentLabel().frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(ticked.isEmpty)
                    .accessibilityIdentifier("reply.card.choice.send")
                }
                Text(choice.takesMany ? "You can also type." : "A tap answers. You can also type.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func tap(_ index: Int) {
        if choice.takesMany { ticked.formSymmetricDifference([index]) } else { send([index]) }
    }

    private func send(_ rows: Set<Int>) {
        guard let id else { return }
        let answer = rows.sorted().map { choice.options[$0].title }.joined(separator: ", ")
        if let answerElsewhere {
            Task { if await answerElsewhere(answer) { keep(rows, of: id) } }
        } else if let chat, let messageID = reply.messageID, chat.answer(answer, to: messageID) {
            keep(rows, of: id)
        }
    }

    private func keep(_ rows: Set<Int>, of id: String) {
        RichStateStore.shared.set(rows, of: id)
        ticked = []
    }
}
