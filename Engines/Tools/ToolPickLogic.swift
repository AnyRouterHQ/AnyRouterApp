import Foundation

/// How a device chat's four tool slots are filled (agent v2 U23).
enum ToolPick: Equatable, Sendable {
    /// Pick now, for this question: the chat's first message, or the first after a compaction.
    case fresh(question: String)
    /// The names picked earlier in the chat, kept so the tool list a model reads stays the same.
    case kept([String])
}

/// Picks the tools a device model gets in a chat (agent v2 U23). Only tools whose words match the question take a
/// slot. A slot the question did not earn stays empty, so a small model is not handed search or a page reader for a
/// greeting. The chat keeps the pick until it compacts, which starts the prompt over anyway. Words only: no embeddings.
enum ToolPickLogic {
    /// Words that point at a kind of tool, by a part of its name, in English and Vietnamese, for questions that do not use
    /// the tool's own words.
    private static let hints: [(namePart: String, words: Set<String>)] = [
        ("date", ["today", "date", "time", "day", "days", "week", "month", "year", "tomorrow", "yesterday", "clock", "hôm", "nay",
                  "ngày", "giờ", "tuần", "tháng", "năm", "mai"]),
        ("calculator", ["calculate", "sum", "plus", "minus", "times", "divided", "percent", "total", "split", "tip", "math", "convert",
                        "cộng", "trừ", "nhân", "chia", "tính", "phần", "trăm", "tổng"]),
        ("search", ["news", "latest", "search", "recent", "price", "won", "tin", "tức", "mới", "nhất", "tìm", "giá"]),
        ("fetch", ["http", "https", "www", "link", "url", "page", "site", "website", "article", "trang", "web", "đường", "dẫn"]),
        ("attachment", ["file", "attached", "attachment", "document", "pdf", "tệp", "tài", "liệu", "đính", "kèm"]),
        ("ocr", ["photo", "picture", "image", "screenshot", "receipt", "scan", "ảnh", "hình", "chụp"]),
        ("decide", ["classify", "judge", "positive", "negative", "sentiment", "spam", "decide", "category", "phân", "loại"]),
        ("weather", ["rain", "forecast", "weather", "temperature", "wind", "thời", "tiết", "mưa", "nắng", "gió"]),
        ("workspace", ["file", "folder", "workspace", "directory", "tệp", "thư"]),
        ("eval", ["javascript", "script", "eval"]),
    ]

    /// Words too common to say which tool is meant.
    private static let common: Set<String> = [
        "the", "and", "for", "with", "this", "that", "what", "how", "you", "your", "are", "can", "use", "get", "give", "from",
        "about", "into", "one", "out", "not", "but", "its", "have", "has", "was", "will", "user", "text", "chat", "call",
        "tool", "when", "without", "name", "returns", "return", "của", "cho", "này", "không", "những", "với", "một", "các",
    ]

    /// At most `max` of the tools that share a word with `question`, in the fixed order's ranking. None when nothing matches.
    static func pick(_ question: String, from specs: [ToolSpec], max: Int) -> [ToolSpec] {
        let asked = words(question)
        let ranks = ToolProfile.ranks(of: specs.map(\.name))
        let scores = specs.map { asked.intersection(vocabulary(of: $0)).count }
        let fitting = specs.indices.filter { scores[$0] > 0 }
        let byFit = fitting.sorted { (scores[$0], -ranks[$0], -$0) > (scores[$1], -ranks[$1], -$1) }
        let chosen = Set(byFit.prefix(max))
        return specs.indices.filter(chosen.contains).sorted { (ranks[$0], $0) < (ranks[$1], $1) }.map { specs[$0] }
    }

    /// The tool's name and the hint words of its kind. The description is left out: a shared word such as
    /// "text" or "write" was enough to load an unrelated tool for a simple question.
    private static func vocabulary(of spec: ToolSpec) -> Set<String> {
        let name = spec.name.lowercased()
        let hinted = hints.filter { name.contains($0.namePart) }.flatMap(\.words)
        return words(name.replacingOccurrences(of: "_", with: " ")).union(hinted)
    }

    /// The lowercased words of `text` that can say something: three letters or more, or an accented word, and not common.
    private static func words(_ text: String) -> Set<String> {
        let split = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        var found = Set(split.filter { ($0.count >= 3 || $0.unicodeScalars.contains { $0.value > 0x7F }) && !common.contains($0) })
        // "18%" and "2 + 2" share no word with the calculator. The sign is the word.
        if text.contains("%") { found.insert("percent") }
        if text.contains(where: \.isNumber), text.contains(where: { "+-*/".contains($0) }) { found.insert("calculate") }
        return found
    }
}
