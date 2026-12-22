import Foundation

enum ReplyStreamLogic {
    /// The request for a reply: the chat's turns without the reply being written, after the last compaction.
    static func prompt(
        turns: [ModelMessage], excluding replyID: UUID, compaction: Compaction?, instructions: String?, profile: String?,
        skills: String?
    ) -> AssembledPrompt {
        let live = CompactionLogic.context(messages: turns.filter { $0.id != replyID }, compaction: compaction)
        return PromptAssembler.assemble(
            instructions: instructions, profile: profile, skills: skills, summary: live.summary,
            turns: live.messages.map(\.withCardsAsText))
    }

    /// Only a device chat picks its tools (agent v2 U23). Nil keeps the fixed order.
    static func toolPick(source: ModelSource, question: String?, picksAgain: Bool, routed: [String]?, kept: [String]) -> ToolPick? {
        guard source != .anyrouter, let question else { return nil }
        if picksAgain, let routed { return .kept(routed) }
        return picksAgain ? .fresh(question: question) : .kept(kept)
    }
}
