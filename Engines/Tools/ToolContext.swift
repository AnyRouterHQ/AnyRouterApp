import Foundation

struct ToolContext: Sendable {
    var attachments: [ChatAttachment] = []
    var userTexts: [String] = []
    /// What the user sent in the words of a model, like a tapped choice. An address in it is not one the user gave.
    var offeredTexts: [String] = []
    var modelSource: ModelSource?
    var contextLength: Int?
    var isOffline = false
    var forcedSourceIDs: Set<String> = []
    /// The named sources are the only ones offered: a chat with tools off, or a search run for a model without tools. A chat
    /// with tools on keeps every tool it has, so its tool list stays the same from message to message (agent v2 U7).
    var onlyForced = true
    /// `read_attachment` and `ocr_image` are listed before the chat has a file, so a file added later does not change the
    /// tool list (agent v2 U7). Set for cloud models; device models have four tool slots and get a photo's text in the message.
    var listsFileTools = false
    /// How a device chat fills its few tool slots: by the question at its first message or after a compaction, else the
    /// names it picked then (agent v2 U23). Nil keeps the fixed order.
    var toolPick: ToolPick?

    var narrowsToForced: Bool { onlyForced && !forcedSourceIDs.isEmpty }
    var memoryTools: [any BuiltInTool] = []
    /// The tools an agent may use, by name, whatever the switches in Settings say. Nil keeps to the switches.
    var toolNames: [String]?
    /// The bot whose chat this is. Its file tools work in its own folder.
    var botID: String?
    /// Set for a run that nobody watches: what may not leave the device unasked (`ExfiltrationGuard`).
    var knowledge: (@MainActor @Sendable () -> AgentKnowledge)?
    var approver: (any ToolApproving)?
}
