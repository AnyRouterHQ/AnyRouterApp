import Foundation
import Testing
@testable import AnyRouter

/// The Apps list: which rows, in what order, what each says signed in or out, and what a saved custom decision becomes.
struct AppsLogicTests {
    private func bundled() throws -> [DecisionApp] { try DecisionAppsLogic.load() }

    private func savedApp(_ id: String, title: String = "Mine") -> DecisionApp {
        DecisionApp(
            id: id, title: title, symbol: "slider.horizontal.3", inputHint: "Paste or snap, then Run", acceptsImages: true,
            preferredModel: "x/first", fallbackModel: "x/second", samples: [],
            questions: [.init(id: "q1", prompt: "Is it?", type: .yesNo)], resultLine: "{q1}.")
    }

    // MARK: Sections

    /// Paper and Extract read, the rest decides; the custom decision leads the decisions because it is the one that always works.
    @Test func theListHasReadThenDecideWithTheCustomDecisionFirst() throws {
        let apps = try bundled()
        let sections = AppsLogic.sections(bundled: apps, saved: [savedApp("saved-2"), savedApp("saved-1")])
        #expect(sections.map(\.title) == ["Read & extract", "Decide"])
        #expect(sections[0].entries == [.paper, .extract])
        let decide = sections[1].entries
        #expect(decide.first == .customDecision)
        #expect(Array(decide.dropFirst().prefix(2)) == [.saved(savedApp("saved-2")), .saved(savedApp("saved-1"))], "saved apps keep the order given")
        #expect(Array(decide.dropFirst(3)) == apps.map { AppEntry.decision($0) }, "bundled apps follow in catalog order")
    }

    @Test func withNothingSavedTheDecisionsAreTheCustomOneThenTheBundledApps() throws {
        let apps = try bundled()
        #expect(AppsLogic.sections(bundled: apps, saved: [])[1].entries == [AppEntry.customDecision] + apps.map { AppEntry.decision($0) })
        #expect(AppsLogic.sections(bundled: [], saved: [])[1].entries == [.customDecision])
    }

    @Test func everyRowHasAStableUniqueIDAndARoute() throws {
        let apps = try bundled()
        let entries = AppsLogic.sections(bundled: apps, saved: [savedApp("saved-1")]).flatMap(\.entries)
        #expect(Set(entries.map(\.id)).count == entries.count)
        #expect(AppEntry.extract.route == .extract && AppEntry.customDecision.route == .custom)
        #expect(AppEntry.paper.route == .paper && AppEntry.paper.id == "paper")
        #expect(AppEntry.decision(apps[0]).route == .decision(apps[0].id))
        #expect(AppEntry.saved(savedApp("saved-1")).route == .saved("saved-1"))
        #expect(AppEntry.decision(apps[0]).id == "decision-\(apps[0].id)" && AppEntry.saved(savedApp("saved-1")).id == "saved-1")
    }

    // MARK: Rows

    /// The identifiers are what the UI tests tap, so they stay as they were.
    @Test func rowsKeepTheirTitlesSymbolsAndIdentifiers() throws {
        let email = try #require(try bundled().first { $0.id == "email-triage" })
        #expect(AppsLogic.row(.extract, signedIn: true) == AppRowModel(
            title: "Extract", subtitle: "Fields from a receipt, bill, invoice or email", symbol: "doc.text.magnifyingglass",
            needsSignIn: false, identifier: "apps-extract"))
        #expect(AppsLogic.row(.paper, signedIn: true) == AppRowModel(
            title: "Paper", subtitle: "Scan a page into clean text, tables and formulas", symbol: "doc.viewfinder",
            needsSignIn: false, identifier: "apps-paper"))
        #expect(AppsLogic.row(.customDecision, signedIn: true) == AppRowModel(
            title: "Custom decision", subtitle: "Write your own questions", symbol: "slider.horizontal.3",
            needsSignIn: false, identifier: "apps-tile-custom"))
        #expect(AppsLogic.row(.decision(email), signedIn: true) == AppRowModel(
            title: "Email triage", subtitle: "Paste an email", symbol: "envelope.badge", needsSignIn: false,
            identifier: "apps-tile-email-triage"))
        let mine = AppsLogic.row(.saved(savedApp("saved-7", title: "Refunds")), signedIn: true)
        #expect(mine.title == "Refunds" && mine.subtitle == "Paste or snap, then Run" && mine.identifier == "apps-saved-7")
    }

    /// Signed out, a decision cannot run, so its row says so; Extract and Paper run on this device and do not.
    @Test func signedOutDecisionRowsSayToSignInAndExtractDoesNot() throws {
        let email = try #require(try bundled().first { $0.id == "email-triage" })
        for entry in [AppEntry.customDecision, .decision(email), .saved(savedApp("saved-1"))] {
            let row = AppsLogic.row(entry, signedIn: false)
            #expect(row.needsSignIn && row.subtitle == "Sign in to run" && row.subtitle == AppsLogic.signInSubtitle)
        }
        for entry in [AppEntry.extract, .paper] {
            let row = AppsLogic.row(entry, signedIn: false)
            #expect(!row.needsSignIn && row.subtitle != AppsLogic.signInSubtitle)
        }
    }

    // MARK: Save as app

    private func draft(_ kind: QuestionDraft.Kind, _ prompt: String, _ list: String = "") -> QuestionDraft {
        QuestionDraft(kind: kind, prompt: prompt, list: list)
    }

    private func made(_ questions: [QuestionDraft], title: String = "Refunds", state: String = "Refund me") -> Result<DecisionApp, AppsSaveError> {
        AppsLogic.makeApp(title: title, state: state, questions: questions, id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
    }

    @Test func aCustomDecisionBecomesAnAppTheServerAccepts() throws {
        let app = try made([
            draft(.yesNo, " Is it urgent? "),
            draft(.choice, "Which team?", "billing, support\nsales, billing"),
            draft(.rubric, "How polite?", "rude, neutral, kind"),
        ]).get()
        #expect(app.id == "saved-00000000-0000-0000-0000-000000000001" && app.title == "Refunds")
        #expect(app.questions.map(\.id) == ["q1", "q2", "q3"])
        #expect(app.questions.map(\.type) == [.yesNo, .choice, .score])
        #expect(app.questions[0].prompt == "Is it urgent?" && app.questions[0].items == nil)
        #expect(app.questions[1].list == ["billing", "support", "sales"], "the list is split and de-duplicated like a request's")
        #expect(app.questions[2].list == ["rude", "neutral", "kind"])
        #expect(app.resultLine == "{q1}. {q2}. {q3}.")
        #expect(app.acceptsImages && app.preferredModel == DecisionsLogic.defaultModelID && app.fallbackModel == DecisionsLogic.defaultModelID)
        #expect(app.samples == [.init(title: "Example", text: "Refund me")])
        #expect(DecisionAppsLogic.problem(with: app) == nil)
        #expect(DecisionAppsLogic.request(app, model: "m", state: "text", images: []) != nil)
    }

    @Test func aBlankTextLeavesTheAppWithoutASample() throws {
        #expect(try made([draft(.yesNo, "Is it?")], state: "  \n").get().samples.isEmpty)
    }

    /// Each reason is the words the form already shows for that question, so the person knows what to fix.
    @Test func anAppNeedsANameAndQuestionsThatCanRun() {
        #expect(made([draft(.yesNo, "Is it?")], title: "  ") == .failure(AppsSaveError(message: "Name the app.")))
        #expect(made([]) == .failure(AppsSaveError(message: "Add a question.")))
        #expect(made([draft(.yesNo, " ")]) == .failure(AppsSaveError(message: "Write the question.")))
        #expect(made([draft(.choice, "Which?", "one")]) == .failure(AppsSaveError(message: "Add at least two options.")))
        let eleven = (1...11).map(String.init).joined(separator: ", ")
        #expect(made([draft(.rubric, "How?", eleven)]) == .failure(AppsSaveError(message: "Add 2 to 10 levels.")))
    }

    /// Whatever the form lets through, the result passes the same check the bundled catalog does.
    @Test func everyCustomSampleCanBeSavedAsAnApp() throws {
        for sample in DecisionsLogic.samples {
            let app = try made(sample.questions, state: sample.state).get()
            #expect(DecisionAppsLogic.problem(with: app) == nil, Comment(rawValue: sample.id))
        }
    }
}
