import Foundation

/// How a cloud model learns to write cards. It is static and stands at the end of the system message, so the start of
/// every request stays the same. A model on the device gets none of it: it has little room and fills few kinds well, and
/// a Markdown task list, which it writes unasked, is a checklist already.
enum RichGuide {
    static let maxTokens = 260

    static let text = """
        Cards: when it reads better than prose, put a fenced block named card, holding one JSON object, in your reply. The app draws it.
        ```card
        {"kind":"checklist","title":"Pack","items":["Passport","Charger"]}
        ```
        Other kinds: choice (question, options of title and detail, 2 to 5; you ask, the user taps), table (columns, rows), \
        chart (style bar or line, unit, points of label and number value), figures (1 to 3 items of value and label), \
        draft (title, text; a message the user will send), timeline (entries of when, title, detail, amount), \
        digest (items: page addresses from your web search). \
        If the numbers are from a tool, add "source" with the tool's name and copy them exactly. Do not say the same again in prose.
        """

    /// `skills` is the end of the system message.
    static func adding(to skills: String?, for source: ModelSource) -> String? {
        source == .anyrouter ? [skills, text].compactMap { $0 }.joined(separator: "\n\n") : skills
    }
}
