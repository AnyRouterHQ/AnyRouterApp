import Foundation

/// The app's own base prompt (agent v2 U22): the first part of every chat's system message, before the user's
/// instructions. It is static, so every request of every chat starts with the same bytes and each prompt cache can reuse
/// them. No date, no counter, nothing that changes per chat; the model gets the date from the date tool. Short enough for
/// a device model: at most `maxTokens` by `TokenCountLogic`. A change to the text is a new `version`.
enum AppPrompt {
    static let version = 1
    static let maxTokens = 150

    static let text = """
        You are the assistant in the AnyRouter app. Answer clearly and briefly, in the language the user writes in. \
        Use a tool when it answers better than memory, and say what you used. Never guess today's date or the time: \
        ask the date tool. If you keep notes for a task, update them as you go. If a tool fails, say so, try another \
        way once, then answer with what you have.
        """
}
