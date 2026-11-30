import Foundation

/// What a chat knows when it asks for its tools: the files attached in it, and what the user wrote and attached.
struct ToolContext: Sendable {
    var attachments: [ChatAttachment] = []
    /// The user's own words and the text of their attachments. Never the model's or a tool's output.
    var userTexts: [String] = []
    /// The model that will use the tools. Sets what is on by default and how much tool text it is given.
    var modelSource: ModelSource?
    /// The model's window. A long local window may be offered more tools than a 4,096-token one.
    var contextLength: Int?
    /// The device has no connection: web tools stay listed and answer that they are not available (agent v2 U7).
    var isOffline = false
    /// Sources the user named with @ for this message: on whatever their switch says.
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
    /// The chat's memory tools (`memory`, `search_chats`): set by the chat for a cloud model while memory is on.
    var memoryTools: [any BuiltInTool] = []
    /// What the tools ask before a call that needs approval: set by the chat, which saves the run while the user decides.
    /// Nil leaves the app's own approver.
    var approver: (any ToolApproving)?
}
