import Foundation

/// What the chat of a channel does in place of asking a model: the bots of the channel write, and the chat shows it.
@MainActor
struct ChannelChat {
    let id: String
    let store: AgentStore
    let runner: ChannelRunner

    var isWorking: Bool { store.nextRequest(in: id) != nil }

    /// `mentions` are the chips of the composer. A name that was typed out in full counts as well.
    func ask(_ text: String, mentions: [MentionItem], origin: String?) throws {
        let named = mentions.compactMap(\.botID).first
        let typed = named == nil ? ChannelMentionLogic.typed(in: text, bots: store.members(of: id)) : nil
        try runner.ask(typed?.text ?? text, in: id, to: named ?? typed?.id, origin: origin)
    }

    func stop() { runner.stop(id) }

    /// The bots for the @ list, the lead first.
    var mentionItems: [MentionItem] {
        store.members(of: id).compactMap { store.agent($0.id) }.map { bot in
            MentionItem(
                kind: .bot(id: bot.id, face: bot.icon), title: bot.name, trailing: bot.id == store.channel(id)?.leadID ? "Leads" : "",
                icon: .symbol(AgentFormLogic.defaultSymbol), unavailableReason: bot.status == .active ? nil : "Paused")
        }
    }
}
