import Foundation

struct ReadAppTool: BuiltInTool {
    let control: AppControl
    let name = AppControlTool.read
    let title = "Read app settings"
    let summary = "Tells how this app is set up."
    let description = "Read how this app is set up now, and which values change_app takes. Use it only when the user asks about the app itself."
    let schema = AppControlTool.schema([("topic", AppTopic.allCases.map(\.rawValue))])

    func run(_ arguments: JSONValue) async throws -> String { try await control.read(arguments["topic"]?.string) }
}

struct ChangeAppTool: BuiltInTool {
    let control: AppControl
    let keys: [AppSetting]
    let details: String
    let name = AppControlTool.change
    let title = "Change app settings"
    let summary = "Changes a setting of this app."
    var description: String { "Change this app, only when the user's own message asks for it. " + details }
    var schema: JSONSchema { AppControlTool.schema([("key", keys.map(\.rawValue)), ("value", nil)]) }
    let sideEffect = ToolSideEffect.write
    let undoesInsteadOfAsking = true

    private func request(_ arguments: JSONValue) -> AppControl.Request {
        AppControl.Request(arguments: arguments, key: arguments["key"]?.string, value: arguments["value"]?.string)
    }

    func approvalNote(for arguments: JSONValue) async throws -> String? { try await control.note(for: request(arguments)) }

    func run(_ arguments: JSONValue) async throws -> String { try await control.run(request(arguments)) }
}

struct EditBotTool: BuiltInTool {
    let control: AppControl
    let name = AppControlTool.bot
    let title = "Change a bot"
    let summary = "Pauses a bot or opens its page."
    let description = "Pause one of the user's bots, or show a button to its page for everything else. bot is its name. Only when the user's own message asks for it."
    let schema = AppControlTool.schema([("action", ["pause", "open_page"]), ("bot", nil)])
    let sideEffect = ToolSideEffect.write
    let undoesInsteadOfAsking = true

    /// Nil for every action that is not a change.
    private func pause(_ arguments: JSONValue) -> AppControl.Request? {
        guard arguments["action"]?.string == "pause" else { return nil }
        return AppControl.Request(arguments: arguments, key: AppSetting.pauseBot.rawValue, value: arguments["bot"]?.string)
    }

    func approvalNote(for arguments: JSONValue) async throws -> String? {
        guard let request = pause(arguments) else { return nil }
        return try await control.note(for: request)
    }

    func run(_ arguments: JSONValue) async throws -> String {
        if let request = pause(arguments) { return try await control.run(request) }
        guard arguments["action"]?.string == "open_page" else { throw BuiltInToolError("action is one of: pause, open_page.") }
        return try await control.openPage(of: arguments["bot"]?.string)
    }
}

/// Shows a button. A page that opened by itself would take the user out of the chat.
struct OpenScreenTool: BuiltInTool {
    let control: AppControl
    let name = AppControlTool.open
    let title = "Open a page"
    let summary = "Shows a button to a page of this app."
    let description = "Show the user a button that opens a page of this app."
    let schema = AppControlTool.schema([("screen", AppScreen.named.map(\.rawValue))])

    func run(_ arguments: JSONValue) async throws -> String { try await control.open(arguments["screen"]?.string) }
}
