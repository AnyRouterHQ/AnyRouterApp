import Foundation

/// The agent's tools over its own memory. They save, and delete what the agent itself saved, without asking, because the reply
/// shows each change with Undo.
@MainActor
final class AgentMemoryTools {
    private let store: AgentStore
    private let agentID: String
    private let reply: MessageRecord

    init(store: AgentStore, agentID: String, reply: MessageRecord) {
        self.store = store
        self.agentID = agentID
        self.reply = reply
    }

    var tools: [any BuiltInTool] { [RememberTool(backend: self), RecallTool(backend: self), ForgetTool(backend: self)] }

    func remember(_ arguments: JSONValue) throws -> String {
        guard let text = arguments["text"]?.string, !text.isEmpty else { throw BuiltInToolError("Missing the \"text\" argument.") }
        guard !ChatViewModel.isGone(reply) else { throw AgentStoreError.notFound }
        let update: MemoryUpdate
        do {
            let hasPaste = reply.thread?.messages.contains { $0.authorship == .mixed } == true
            let item = try store.addMemory(text, source: .agent, readOutside: hasPaste || OutsideText.isRead(before: reply), for: agentID)
            update = MemoryUpdate(text: item.text, outcome: .saved, agentItem: Self.link(item, of: agentID))
        } catch AgentStoreError.memoryDuplicate {
            update = MemoryUpdate(text: text, outcome: .alreadySaved)
        } catch {
            update = MemoryUpdate(text: text, outcome: .refused(error.localizedDescription))
        }
        return note(update)
    }

    func recall(_ arguments: JSONValue) -> String {
        let items = store.memory(for: agentID).map { AgentMemoryLogic.Item(id: $0.id, text: $0.text) }
        return AgentMemoryLogic.render(AgentMemoryLogic.found(arguments["query"]?.string ?? "", in: items))
    }

    private func item(_ arguments: JSONValue) throws -> AgentMemoryItem {
        guard let id = arguments["id"]?.string, let item = store.memory(for: agentID).first(where: { $0.id == id }) else {
            throw BuiltInToolError("No memory has that id. Use an id from recall.")
        }
        return item
    }

    /// Text the agent read must not talk it out of what the user or another agent keeps, so the user answers for that.
    func reasonToAsk(_ arguments: JSONValue) throws -> String? {
        let found = try item(arguments)
        if found.isAgentsOwn { return nil }
        let whose = found.scope == .user ? "All your bots share this memory" : "You wrote or changed this memory"
        return "\(whose): \(found.text)"
    }

    func forget(_ arguments: JSONValue) throws -> String {
        guard !ChatViewModel.isGone(reply) else { throw AgentStoreError.notFound }
        let item = try self.item(arguments)
        let update = MemoryUpdate(text: item.text, outcome: .removed, agentItem: Self.link(item, of: agentID))
        try store.deleteMemory(item)
        return note(update)
    }

    private static func link(_ item: AgentMemoryItem, of agentID: String) -> MemoryUpdate.AgentItem {
        MemoryUpdate.AgentItem(
            agentID: agentID, id: item.id, kind: item.kind, source: item.source, isShared: item.scope == .user ? true : nil,
            accountID: item.accountID, readOutside: item.readOutside)
    }

    private func note(_ update: MemoryUpdate) -> String {
        reply.memoryUpdates.append(update)
        try? reply.modelContext?.save()
        return MemoryToolLogic.reply(to: update.outcome)
    }
}

struct RememberTool: BuiltInTool {
    let backend: AgentMemoryTools
    let sideEffect = ToolSideEffect.write
    let undoesInsteadOfAsking = true
    let name = "remember"
    let title = "Remember"
    let summary = "Save a fact for later runs"
    let description = "Save one short fact that helps you in later runs: what you learned, decided or already told the user. "
        + "The user sees it and can undo it."
    let schema: JSONSchema =
        #"{"type":"object","properties":{"text":{"type":"string","description":"One short statement"}},"required":["text"]}"#

    func run(_ arguments: JSONValue) async throws -> String { try await backend.remember(arguments) }
}

struct RecallTool: BuiltInTool {
    let backend: AgentMemoryTools
    let sideEffect = ToolSideEffect.sensitiveRead
    let name = "recall"
    let title = "Recall"
    let summary = "Search what the bot remembers"
    let description = "Search your memory. An empty query lists the newest items. Each item starts with its id."
    let schema: JSONSchema = #"{"type":"object","properties":{"query":{"type":"string","description":"Words to look for"}}}"#

    func run(_ arguments: JSONValue) async throws -> String { await backend.recall(arguments) }
}

struct ForgetTool: BuiltInTool {
    let backend: AgentMemoryTools
    let sideEffect = ToolSideEffect.write
    let undoesInsteadOfAsking = true
    let name = "forget"
    let title = "Forget"
    let summary = "Delete something the bot remembers"
    let description = "Delete one memory that is wrong or out of date, by its id from recall. The user sees it and can undo it, "
        + "and is asked first about one you did not save yourself."
    let schema: JSONSchema = #"{"type":"object","properties":{"id":{"type":"string","description":"An id from recall"}},"required":["id"]}"#

    func approvalNote(for arguments: JSONValue) async throws -> String? { try await backend.reasonToAsk(arguments) }

    func run(_ arguments: JSONValue) async throws -> String { try await backend.forget(arguments) }
}
