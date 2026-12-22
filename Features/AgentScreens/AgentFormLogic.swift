import Foundation

/// The rules of the form that makes or changes an agent.
enum AgentFormLogic {
    static let defaultSymbol = "wand.and.stars"

    static let modelNote = "Apple's on-device model has no cost and no usage plan. AnyRouter models use your account's plan and credit."
    static let localModelNote = "This model can't run in the background. Pick another for scheduled runs, or it waits until you open the app."
    static let savedNote = "Saves this bot's setup, memory, schedules and run summaries to your AnyRouter account, so your other devices have them. Chats are not saved."
    static let unsavedNote = "This bot stays on this device. Its model and tools still get what they need to answer."

    static let runsPerDay = 1...100
    static let toolRounds = 1...30

    /// The store asks for a name only. Without a goal an agent has nothing to work toward, so the form asks for both.
    static func canSave(_ draft: AgentDraft) -> Bool { !isBlank(draft.name) && !isBlank(draft.setup.goal) }

    /// The short form of `savingNote`, before a bot is made.
    static func whereSaved(_ isOn: Bool) -> String {
        isOn ? "This bot is saved to your AnyRouter account. You can change that in More Options." : "This bot stays on this device."
    }

    static func savingNote(
        isOn: Bool, isOfAnotherAccount: Bool = false, hasUnsentChanges: Bool = false, isTooLarge: Bool = false
    ) -> String {
        if isOfAnotherAccount { return AgentStoreError.otherAccount.localizedDescription }
        var note = isOn ? savedNote : unsavedNote
        if hasUnsentChanges { note += " Some changes are not sent yet." }
        if isTooLarge { note += " Something here is too large for AnyRouter. It is not saved there until you make it shorter." }
        return note
    }

    static func deleteNote(isSaved: Bool) -> String {
        let places = isSaved ? "from this device and, with the next sync, from AnyRouter" : "from this device"
        return "Its memory, schedules, files and run history are deleted \(places). Its chat stays as a plain chat."
    }

    static func memorySource(_ source: AgentMemorySource) -> String {
        switch source {
        case .user: "You wrote this"
        case .agent: "Saved by the bot"
        case .tidy: "Tidied"
        }
    }

    static func tidiedText(_ count: Int) -> String { count == 1 ? "Tidied 1 note" : "Tidied \(count) notes" }

    /// GGUF and MLX models need the GPU or too much memory for a run in the background.
    static func runsInBackground(_ modelRef: String?) -> Bool {
        guard let modelRef else { return true }
        return !modelRef.hasPrefix("gguf/") && !modelRef.hasPrefix("mlx/")
    }

    /// A model that is not in the lists (signed out, or removed) still shows by the last part of its id.
    static func modelName(_ modelRef: String?, in models: [ModelDescriptor]) -> String {
        guard let modelRef, modelRef != AppleFoundationEngine.modelID else { return "Apple Intelligence" }
        if let model = models.first(where: { $0.id == modelRef }) { return model.shortName }
        return modelRef.split(separator: "/").suffix(1).joined()
    }

    /// "Morning news" is copied as "Morning news 2", and that one as "Morning news 3".
    static func copyName(of name: String, besides taken: [String]) -> String {
        var words = name.split(separator: " ").map(String.init)
        if words.count > 1, words[words.count - 1].allSatisfy(\.isNumber) { words.removeLast() }
        let base = AgentLimits.clip(words.joined(separator: " "), to: AgentLimits.nameLength - 6)
        var number = 2
        while taken.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }

    // MARK: - Tools

    static func toolsText(_ names: [String]?) -> String {
        guard let names else { return "Default" }
        return names.isEmpty ? "None" : names.count == 1 ? "1 tool" : "\(names.count) tools"
    }

    /// Leaving the defaults starts from the tools that are on in the app.
    static func ownTools(from tools: [RegisteredTool]) -> [String] { tools.filter(\.enabled).map(\.name) }

    static func setting(_ name: String, on: Bool, in names: [String]) -> [String] {
        let rest = names.filter { $0 != name }
        return on ? rest + [name] : rest
    }

    /// One switch for each name: two servers can offer a tool of the same name, and the setup stores names.
    static func listed(_ tools: [RegisteredTool]) -> [RegisteredTool] {
        var seen = Set<String>()
        return tools.filter { seen.insert($0.name).inserted }
    }

    /// Tools chosen on another device, or from a server that is not connected now. They stay chosen.
    static func missing(_ names: [String], from tools: [RegisteredTool]) -> [String] {
        let known = Set(tools.map(\.name))
        return names.filter { !known.contains($0) }
    }

    private static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }
}
