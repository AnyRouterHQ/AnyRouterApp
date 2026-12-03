import Foundation

struct AppsSection: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var entries: [AppEntry]
}

/// What one row shows. `needsSignIn` rows say so in the subtitle instead of opening a dead model picker.
struct AppRowModel: Equatable, Sendable {
    var title: String
    var subtitle: String
    var symbol: String
    var needsSignIn: Bool
    var identifier: String
}

struct AppsSaveError: Error, Equatable, Sendable {
    var message: String
}

/// What the Apps list shows and what a saved custom decision becomes. No UI, so it is tested directly.
enum AppsLogic {
    static let signInSubtitle = "Sign in to run"

    /// "Read & extract", then "Decide": the custom decision first, then the saved apps (newest first, as given), then the
    /// bundled ones in catalog order.
    static func sections(bundled: [DecisionApp], saved: [DecisionApp]) -> [AppsSection] {
        var decide: [AppEntry] = [.customDecision]
        decide += saved.map { AppEntry.saved($0) }
        decide += bundled.map { AppEntry.decision($0) }
        return [
            AppsSection(id: "read", title: "Read & extract", entries: [.paper, .extract]),
            AppsSection(id: "decide", title: "Decide", entries: decide),
        ]
    }

    /// Paper and Extract run on this device or on any model, so they never need sign-in. A decision runs on the cloud
    /// decision service.
    static func row(_ entry: AppEntry, signedIn: Bool) -> AppRowModel {
        switch entry {
        case .extract:
            AppRowModel(
                title: "Extract", subtitle: "Fields from a receipt, bill, invoice or email", symbol: "doc.text.magnifyingglass",
                needsSignIn: false, identifier: "apps-extract")
        case .paper:
            AppRowModel(
                title: "Paper", subtitle: "Scan a page into clean text, tables and formulas", symbol: "doc.viewfinder",
                needsSignIn: false, identifier: "apps-paper")
        case .customDecision:
            decisionRow("Custom decision", "Write your own questions", "slider.horizontal.3", "apps-tile-custom", signedIn)
        case .decision(let app):
            decisionRow(app.title, app.inputHint, app.symbol, "apps-tile-\(app.id)", signedIn)
        case .saved(let app):
            decisionRow(app.title, app.inputHint, app.symbol, "apps-\(app.id)", signedIn)
        }
    }

    private static func decisionRow(
        _ title: String, _ subtitle: String, _ symbol: String, _ identifier: String, _ signedIn: Bool
    ) -> AppRowModel {
        AppRowModel(
            title: title, subtitle: signedIn ? subtitle : signInSubtitle, symbol: symbol, needsSignIn: !signedIn,
            identifier: identifier)
    }

    // MARK: Save as app

    /// The app a custom decision becomes: id "saved-<uuid>", question ids "q1", "q2" ..., result line "{q1}. {q2}.".
    /// Fails with a few plain words when the name or a question is not ready.
    static func makeApp(title: String, state: String, questions: [QuestionDraft], id: UUID) -> Result<DecisionApp, AppsSaveError> {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return .failure(AppsSaveError(message: "Name the app.")) }
        if let problem = DecisionsLogic.questionProblem(questions) { return .failure(AppsSaveError(message: problem)) }
        let built = questions.enumerated().map { question($1, id: "q\($0 + 1)") }
        let typed = state.trimmingCharacters(in: .whitespacesAndNewlines)
        let app = DecisionApp(
            id: "saved-\(id.uuidString)", title: name, symbol: "slider.horizontal.3", inputHint: "Paste or snap, then Run",
            acceptsImages: true, preferredModel: DecisionsLogic.defaultModelID, fallbackModel: DecisionsLogic.defaultModelID,
            samples: typed.isEmpty ? [] : [DecisionApp.Sample(title: "Example", text: state)],
            questions: built, resultLine: built.map { "{\($0.id)}." }.joined(separator: " "))
        // The checks above are the same rules; this keeps a saved app from ever being one the server would refuse.
        assert(DecisionAppsLogic.problem(with: app) == nil)
        return .success(app)
    }

    private static func question(_ draft: QuestionDraft, id: String) -> DecisionApp.Question {
        let prompt = draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        switch draft.kind {
        case .yesNo: return DecisionApp.Question(id: id, prompt: prompt, type: .yesNo)
        case .choice: return DecisionApp.Question(id: id, prompt: prompt, type: .choice, items: DecisionsLogic.items(draft.list))
        case .rubric: return DecisionApp.Question(id: id, prompt: prompt, type: .score, items: DecisionsLogic.items(draft.list))
        }
    }
}
