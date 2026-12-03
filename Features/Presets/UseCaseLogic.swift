import Foundation

enum UseCaseLogic {
    static func clipboardQuestion(_ clipboard: String) -> String? {
        let body = clipboard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }
        return "About this text:\n\(body)\n\nMy question: "
    }

    static func firstLink(in text: String) -> URL? {
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(text.startIndex..., in: text)
        return detector?.matches(in: text, range: range)
            .compactMap(\.url)
            .first { ["http", "https"].contains($0.scheme?.lowercased()) }
    }

    static func linkRequest(_ clipboard: String) -> (text: String, isReady: Bool) {
        guard let url = firstLink(in: clipboard) else { return ("Summarize this page:\n", false) }
        return ("Summarize this page in a few short points:\n\(url.absoluteString)", true)
    }

    static func cannotOpenLinks(_ modelName: String) -> String {
        "\(modelName) cannot open links. Choose a model with tools to summarize a page."
    }
}
