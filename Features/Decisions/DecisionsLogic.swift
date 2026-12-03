import Foundation

struct QuestionDraft: Identifiable, Equatable, Codable {
    enum Kind: String, CaseIterable, Identifiable, Codable {
        case yesNo, choice, rubric

        var id: String { rawValue }

        var title: String {
            switch self {
            case .yesNo: "Yes/no"
            case .choice: "Choice"
            case .rubric: "Score"
            }
        }

        var listPrompt: String? {
            switch self {
            case .yesNo: nil
            case .choice: "Options, separated by commas"
            case .rubric: "Levels, lowest first, separated by commas"
            }
        }
    }

    var id = UUID()
    var kind: Kind = .yesNo
    var prompt = ""
    var list = ""

    func appQuestion(id: String) -> DecisionApp.Question {
        let prompt = self.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .yesNo: return DecisionApp.Question(id: id, prompt: prompt, type: .yesNo)
        case .choice: return DecisionApp.Question(id: id, prompt: prompt, type: .choice, items: DecisionsLogic.items(list))
        case .rubric: return DecisionApp.Question(id: id, prompt: prompt, type: .score, items: DecisionsLogic.items(list))
        }
    }
}

struct DecisionSample: Identifiable, Equatable {
    var id: String
    var title: String
    var state: String
    var questions: [QuestionDraft]
}

enum DecisionsLogic {
    /// The server rejects a longer `state`.
    static let maxStateCharacters = 12_000
    static let rubricLevels = 2...10
    static let defaultModelID = "anyrouter/decision"
    static let recentLimit = 20
    static let defaultLevels = (0..<10).map(String.init).joined(separator: ", ")

    static let samples: [DecisionSample] = [
        DecisionSample(
            id: "email", title: "Email",
            state: "Hi team, last month's invoice was charged twice. Please refund the duplicate payment today, I need it before Friday. Thanks, Priya",
            questions: [
                QuestionDraft(kind: .yesNo, prompt: "Is this urgent?"),
                QuestionDraft(kind: .choice, prompt: "Which team should handle it?", list: "billing, support, sales, other"),
                QuestionDraft(kind: .rubric, prompt: "How polite is the tone?", list: "rude, curt, neutral, kind, warm"),
            ]),
        DecisionSample(
            id: "policy", title: "Policy",
            state: "Policy: purchases over 50 USD need a manager's approval before buying.\n\nCase: an engineer bought a 120 USD monitor stand and filed it afterwards.",
            questions: [
                QuestionDraft(kind: .yesNo, prompt: "Does the case break the policy?"),
                QuestionDraft(kind: .rubric, prompt: "How serious is it?", list: "none, minor, moderate, serious"),
            ]),
        DecisionSample(
            id: "incident", title: "Incident",
            state: "14:05 checkout error rate above 40 percent. Customers see a payment failed page. The payments database is at full CPU.",
            questions: [
                QuestionDraft(kind: .choice, prompt: "How severe is it?", list: "SEV1, SEV2, SEV3, SEV4"),
                QuestionDraft(kind: .yesNo, prompt: "Is it customer-facing?"),
                QuestionDraft(kind: .yesNo, prompt: "Should someone be paged now?"),
            ]),
        DecisionSample(
            id: "invoice", title: "Invoice",
            state: "Invoice 2291 from Northwind Supplies. Total 1,240.00 USD due in 30 days. Includes 40 hours of design work and a 90 USD hosting fee.",
            questions: [
                QuestionDraft(kind: .yesNo, prompt: "Is the total over 1,000 USD?"),
                QuestionDraft(kind: .choice, prompt: "What is it mostly for?", list: "design, hosting, hardware, other"),
                QuestionDraft(kind: .yesNo, prompt: "Does it need approval?"),
            ]),
    ]

    static func items(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    static func problem(with draft: QuestionDraft) -> String? {
        if draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Write the question." }
        let count = items(draft.list).count
        switch draft.kind {
        case .yesNo: return nil
        case .choice: return count >= 2 ? nil : "Add at least two options."
        case .rubric: return rubricLevels.contains(count) ? nil : "Add 2 to 10 levels."
        }
    }

    static func blocker(model: String, state: String, images: [DecisionImage] = [], questionProblem: String?) -> String? {
        if model.isEmpty { return "Choose a model." }
        if state.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty { return "Add something to judge." }
        if state.count > maxStateCharacters { return "The text is over \(maxStateCharacters) characters." }
        if let problem = imageProblem(images) { return problem }
        return questionProblem
    }

    static func questionProblem(_ questions: [QuestionDraft]) -> String? {
        if questions.isEmpty { return "Add a question." }
        return questions.lazy.compactMap { problem(with: $0) }.first
    }

    static func canRun(model: String, state: String, questions: [QuestionDraft], images: [DecisionImage] = []) -> Bool {
        blocker(model: model, state: state, images: images, questionProblem: questionProblem(questions)) == nil
    }

    static let maxImages = 4
    static let maxImageBytes = 4 * 1024 * 1024
    static let maxTotalImageBytes = 8 * 1024 * 1024
    /// Every photo gets the same share, so four always fit both caps and a new photo never re-encodes the others.
    static let imageBudget = maxTotalImageBytes / maxImages
    static let imageSides = [2048, 1536, 1024, 768, 512]
    static let imageMediaTypes: Set<String> = ["image/png", "image/jpeg", "image/webp"]
    /// Sent as the text when only photos were added. Inferred: the server only rejects a missing `state`.
    static let photoOnlyState = "The input is in the attached photos."

    enum ImageProblem: Error, Equatable { case unreadable, tooLarge, tooMany }

    static func imageProblemText(_ problem: ImageProblem) -> String {
        switch problem {
        case .unreadable: "That photo could not be read."
        case .tooLarge: "That photo is too large."
        case .tooMany: "You can add up to \(maxImages) photos."
        }
    }

    static func fit(
        _ source: Data, budget: Int = imageBudget, sides: [Int] = imageSides, encode: (Data, Int) -> Data?
    ) -> Result<DecisionImage, ImageProblem> {
        for side in sides {
            guard let jpeg = encode(source, side) else { return .failure(.unreadable) }
            if jpeg.count <= budget { return .success(DecisionImage(mediaType: "image/jpeg", data: jpeg)) }
        }
        return .failure(.tooLarge)
    }

    static func slots(adding count: Int, held: Int) -> Int { max(0, min(count, maxImages - held)) }

    /// What is wrong with the photo set, or nil. These are the server's limits.
    static func imageProblem(_ images: [DecisionImage]) -> String? {
        if images.count > maxImages { return "Add at most \(maxImages) photos." }
        if images.contains(where: { !imageMediaTypes.contains($0.mediaType) }) { return "Photos must be PNG, JPEG or WebP." }
        let total = images.reduce(0) { $0 + $1.data.count }
        if images.contains(where: { $0.data.count > maxImageBytes }) || total > maxTotalImageBytes { return "The photos are too large." }
        return nil
    }

    static func wireState(_ state: String, images: [DecisionImage]) -> String {
        let trimmed = state.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty && !images.isEmpty ? photoOnlyState : trimmed
    }

    static func request(model: String, state: String, questions: [QuestionDraft], images: [DecisionImage] = []) -> DecisionRequest? {
        guard canRun(model: model, state: state, questions: questions, images: images) else { return nil }
        let wire = questions.enumerated().map { $1.appQuestion(id: "q\($0 + 1)").decisionQuestion }
        return DecisionRequest(model: model, state: wireState(state, images: images), questions: wire, images: images)
    }

    static func percent(_ value: Double) -> String { "\(Int((min(1, max(0, value)) * 100).rounded()))%" }

    static func costText(_ cost: Double?) -> String {
        guard let cost else { return "Not reported" }
        return cost == 0 ? "Free" : String(format: "$%.4f", cost)
    }

    static func latencyText(_ seconds: Double) -> String {
        seconds < 1 ? "\(Int((seconds * 1000).rounded())) ms" : String(format: "%.1f s", seconds)
    }

    static func title(forState state: String) -> String {
        let line = state.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? "Untitled run" : trimmed
    }
}
