import Foundation
import SwiftData
import Testing
import UIKit
@testable import AnyRouter

struct DecisionGate: Sendable {
    private let stream: AsyncStream<Void>
    private let continuation: AsyncStream<Void>.Continuation

    init() { (stream, continuation) = AsyncStream<Void>.makeStream() }

    func wait() async {
        for await _ in stream { return }
    }

    func open() {
        continuation.yield()
        continuation.finish()
    }
}

final class FakeDecisionsService: DecisionsService, ModelCatalogSource, @unchecked Sendable {
    private let lock = NSLock()
    private var sent: [DecisionRequest] = []
    var models: Result<[ModelDescriptor], Error> = .success([testDecision("anyrouter/decision"), testDecision("google/gemini-decision-1", vision: true)])
    var outcome: Result<DecisionResult, Error> = .success(FakeDecisionsService.result)
    var gate: DecisionGate?

    static let result = DecisionResult(
        model: "anyrouter/decision",
        answers: [DecisionAnswer(
            id: "q1", prompt: "Urgent?",
            outcome: .answered(.init(headline: "Yes", probability: 0.9, options: [.init(label: "Yes", probability: 0.9)])),
            citations: [])],
        inputTokens: 4, outputTokens: 1, cost: 0, refusal: nil, latency: 0.5)

    var requests: [DecisionRequest] { lock.withLock { sent } }

    func modelsByKind() async throws -> [ModelKind: [ModelDescriptor]] { [.decision: try models.get()] }

    func run(_ request: DecisionRequest) async throws -> DecisionResult {
        lock.withLock { sent.append(request) }
        await gate?.wait()
        return try outcome.get()
    }
}

func testDecision(_ wire: String, vision: Bool = false, installed: Bool = true) -> ModelDescriptor {
    var model = testModel(id: "anyrouter/\(wire)", source: .anyrouter, installed: installed)
    model.capabilities = vision ? ModelCapabilities(["decision", "vision"]) : ModelCapabilities(["decision"])
    return model
}

@MainActor
struct DecisionsStoreTests {
    private func newStore(
        _ service: FakeDecisionsService = FakeDecisionsService(), context: ModelContext? = nil, defaults: UserDefaults = testDefaults()
    ) -> DecisionsStore {
        let models = ModelStore(registry: ModelRegistry(), defaults: defaults)
        models.catalogSource = service
        return DecisionsStore(service: service, models: models, picks: MiniAppModelPicks(defaults: defaults), context: context)
    }

    private func makeStore(_ service: FakeDecisionsService = FakeDecisionsService(), context: ModelContext? = nil) async -> DecisionsStore {
        let store = newStore(service, context: context)
        await store.loadModels()
        store.state = "Please refund my order"
        store.addQuestion()
        store.questions[0].prompt = "Is it urgent?"
        return store
    }

    private func makeContext() throws -> (ModelContainer, ModelContext) {
        let container = try ModelContainer.anyRouter(inMemory: true)
        return (container, ModelContext(container))
    }

    @Test func theFirstDecisionAsksBeforeTheTextLeaves() async {
        let base = FakeDecisionsService()
        let settings = AppSettings(defaults: testDefaults(agreesToCloud: false))
        let models = ModelStore(registry: ModelRegistry(), defaults: testDefaults())
        models.catalogSource = base
        let store = DecisionsStore(
            service: ConsentedDecisions(base: base, settings: settings), models: models, picks: MiniAppModelPicks(defaults: testDefaults()))
        await store.loadModels()
        store.state = "Please refund my order"
        store.addQuestion()
        store.questions[0].prompt = "Is it urgent?"
        await store.run()
        #expect(store.asksForCloud && store.phase == .idle && base.requests.isEmpty)
        let picked = await store.pickTool(question: "What is new?", names: ["web_search"])
        #expect(picked == nil && base.requests.isEmpty, "nor does the question of a chat, which picks its tools")

        store.asksForCloud = false
        settings.allow(.anyRouter)
        await store.run()
        await store.run()
        #expect(!store.asksForCloud && base.requests.count == 2, "asked once")
        #expect(store.phase == .finished(FakeDecisionsService.result) && store.state == "Please refund my order")
    }

    @Test func modelsLoadAndTheFreeDecisionModelIsSelected() async {
        let service = FakeDecisionsService()
        service.models = .success([testDecision("x/a"), testDecision("anyrouter/decision")])
        let store = newStore(service)
        #expect(store.selectedModel == nil, "nothing to run before the list loads")
        await store.loadModels()
        #expect(store.models.models(of: .decision).count == 2)
        #expect(store.selectedModel?.wireID == "anyrouter/decision")
        #expect(store.models.kindLoadFailure == nil)
    }

    @Test func aFailedCatalogRefreshKeepsTheListsAndSignOutForgetsThem() async {
        let service = FakeDecisionsService()
        let store = newStore(service)
        await store.models.refreshKinds()
        service.models = .failure(TestFailure(message: "offline"))
        await store.models.refreshKinds()
        #expect(store.models.models(of: .decision).count == 2)
        #expect(store.models.kindLoadFailure == "offline")
        #expect(store.models.models(of: .image).isEmpty, "a kind the catalog does not list has no models")
        #expect(store.models.models(of: .chat).isEmpty, "chat comes from the engines, not the catalog lists")
        store.models.forgetCloudList()
        #expect(store.models.listsByKind.isEmpty)
    }

    @Test func pickToolAsksTheDecisionModelAndReturnsItsChoice() async {
        let service = FakeDecisionsService()
        service.outcome = .success(DecisionResult(
            model: "anyrouter/decision",
            answers: [DecisionAnswer(
                id: "tool", prompt: "Which one tool",
                outcome: .answered(.init(headline: "calculator", probability: 0.8, options: [.init(label: "calculator", probability: 0.8)])),
                citations: [])],
            inputTokens: 1, outputTokens: 1, cost: 0, refusal: nil, latency: 0))
        let store = newStore(service)
        await store.loadModels()
        #expect(await store.pickTool(question: "Hi", names: []) == nil)
        let headline = await store.pickTool(question: "What is 2 + 2?", names: ["calculator", "web_search"])
        #expect(headline == "calculator")
        #expect(service.requests.first?.state == "What is 2 + 2?")
    }

    @Test func aFailedModelListIsReportedAndRunAsksForAModel() async {
        let service = FakeDecisionsService()
        service.models = .failure(TestFailure(message: "offline"))
        let store = newStore(service)
        await store.loadModels()
        #expect(store.models.kindLoadFailure == "offline")
        #expect(store.selectedModel == nil && store.blocker == "Choose a model.")
    }

    @Test func signedOutNoModelIsChosen() async {
        let service = FakeDecisionsService()
        service.models = .success([testDecision("anyrouter/decision", installed: false)])
        let store = await makeStore(service)
        #expect(store.selectedModel == nil && !store.canRun)
    }

    @Test func aPickIsRememberedForItsAppOnly() async throws {
        let defaults = testDefaults()
        let service = FakeDecisionsService()
        service.models = .success([testDecision("anyrouter/decision"), testDecision("scira/amos-1-large"), testDecision("google/gemini-decision-1", vision: true)])
        let store = newStore(service, defaults: defaults)
        store.loadApps()
        await store.loadModels()
        let email = try #require(store.apps.first { $0.id == "email-triage" })
        let receipt = try #require(store.apps.first { $0.id == "receipt-sort" })
        store.start(email)
        store.choose(try #require(store.models.models(of: .decision).first { $0.wireID == "scira/amos-1-large" }))
        store.start(receipt)
        #expect(store.selectedModel?.wireID == "google/gemini-decision-1")
        let again = newStore(service, defaults: defaults)
        again.loadApps()
        await again.loadModels()
        again.start(email)
        #expect(again.selectedModel?.wireID == "scira/amos-1-large")
        #expect(defaults.string(forKey: "miniApps.model.decisions.receipt-sort") == nil)
    }

    @Test func aPhotoSwitchesToAModelThatReadsIt() async throws {
        let store = await makeStore()
        store.choose(try #require(store.models.models(of: .decision).first { $0.wireID == "anyrouter/decision" }))
        await store.addImages([jpeg()])
        #expect(store.requirement == .decision(requiredInputs: [.image]))
        #expect(store.selectedModel?.wireID == "google/gemini-decision-1")
        store.removeImage(at: 0)
        #expect(store.selectedModel?.wireID == "anyrouter/decision")
    }

    @Test func questionsCanBeAddedRemovedAndPutBack() throws {
        let store = newStore()
        for name in ["a", "b", "c"] {
            store.addQuestion()
            store.questions[store.questions.count - 1].prompt = name
        }
        #expect(store.questions.allSatisfy { $0.kind == .yesNo })
        let middle = store.questions[1].id
        let undo = try #require(store.removeQuestion(middle))
        #expect(store.questions.map(\.prompt) == ["a", "c"])
        undo()
        #expect(store.questions.map(\.prompt) == ["a", "b", "c"])

        let undoLast = try #require(store.removeQuestion(store.questions[2].id))
        store.questions = []
        undoLast()
        #expect(store.questions.map(\.prompt) == ["c"], "its place can be gone by the time of the undo")
        #expect(store.removeQuestion(middle) == nil)
    }

    @Test func aScoreQuestionStartsWithTenLevels() {
        let store = newStore()
        store.addQuestion(.rubric)
        store.addQuestion(.choice)
        #expect(DecisionsLogic.items(store.questions[0].list).count == 10)
        #expect(store.questions[1].list.isEmpty)
        #expect(store.questions.map(\.kind) == [.rubric, .choice])
    }

    @Test func runNeedsAnAnswerableForm() async {
        let service = FakeDecisionsService()
        let store = newStore(service)
        #expect(!store.canRun)
        await store.run()
        #expect(store.phase == .idle)
        #expect(service.requests.isEmpty)
    }

    @Test func aRunSendsTheRequestShowsTheResultAndSavesIt() async throws {
        let (container, context) = try makeContext()
        let service = FakeDecisionsService()
        let store = await makeStore(service, context: context)
        #expect(store.canRun)
        await store.run()
        #expect(store.phase == .finished(FakeDecisionsService.result))
        #expect(service.requests.first?.questions.first?.id == "q1")
        #expect(service.requests.first?.model == "anyrouter/decision")
        let saved = try context.fetch(FetchDescriptor<DecisionRunRecord>())
        #expect(saved.count == 1)
        #expect(saved[0].state == "Please refund my order")
        withExtendedLifetime(container) {}
    }

    @Test func aRunWithoutAStoreStillShowsItsResult() async {
        let store = await makeStore()
        await store.run()
        #expect(store.phase == .finished(FakeDecisionsService.result))
    }

    @Test func aFailedRunShowsTheMessageAndSavesNothing() async throws {
        let (container, context) = try makeContext()
        let service = FakeDecisionsService()
        service.outcome = .failure(AnyRouterError.signedOut)
        let store = await makeStore(service, context: context)
        await store.run()
        #expect(store.phase == .failed(message: AnyRouterError.signedOut.localizedDescription, canChangeModel: false))
        #expect(try context.fetchCount(FetchDescriptor<DecisionRunRecord>()) == 0)
        withExtendedLifetime(container) {}
    }

    @Test func aRunSavesTheFormThatRanEvenWhenItIsEditedWhileInFlight() async throws {
        let (container, context) = try makeContext()
        let service = FakeDecisionsService()
        let gate = DecisionGate()
        service.gate = gate
        let store = await makeStore(service, context: context)
        let task = Task { await store.run() }
        while store.phase != .running { await Task.yield() }
        store.state = "A different email"
        store.questions[0].prompt = "Something else?"
        gate.open()
        await task.value
        let saved = try context.fetch(FetchDescriptor<DecisionRunRecord>())
        #expect(saved.count == 1)
        #expect(saved[0].state == "Please refund my order")
        #expect(saved[0].questions.map(\.prompt) == ["Is it urgent?"])
        withExtendedLifetime(container) {}
    }

    @Test func aResultThatArrivesAfterTheFormWasResetIsSavedButNotShown() async throws {
        let (container, context) = try makeContext()
        let service = FakeDecisionsService()
        let gate = DecisionGate()
        service.gate = gate
        let store = await makeStore(service, context: context)
        let task = Task { await store.run() }
        while store.phase != .running { await Task.yield() }
        store.start(nil)
        gate.open()
        await task.value
        #expect(store.phase == .idle)
        #expect(try context.fetchCount(FetchDescriptor<DecisionRunRecord>()) == 1)
        withExtendedLifetime(container) {}
    }

    @Test func runIsDisabledWhileARunIsInFlight() async {
        let service = FakeDecisionsService()
        let gate = DecisionGate()
        service.gate = gate
        let store = await makeStore(service)
        let task = Task { await store.run() }
        while store.phase != .running { await Task.yield() }
        #expect(!store.canRun)
        gate.open()
        await task.value
        #expect(store.canRun)
    }

    @Test func onlyTheLastTwentyRunsAreKept() async throws {
        let (container, context) = try makeContext()
        for index in 0..<25 {
            context.insert(try DecisionRunRecord(
                modelID: "m", state: "run \(index)", questions: [], result: FakeDecisionsService.result,
                createdAt: Date(timeIntervalSince1970: Double(index))))
        }
        let store = await makeStore(context: context)
        await store.run()
        let kept = try context.fetch(FetchDescriptor<DecisionRunRecord>(sortBy: [SortDescriptor(\.createdAt)]))
        #expect(kept.count == DecisionsLogic.recentLimit)
        #expect(kept.first?.state == "run 6")
        #expect(kept.last?.state == "Please refund my order")
        withExtendedLifetime(container) {}
    }

    @Test func aSavedRunComesBackIntoTheForm() async throws {
        let question = QuestionDraft(kind: .choice, prompt: "Team?", list: "a, b")
        let record = try DecisionRunRecord(
            modelID: "x/a", state: "old text", questions: [question], result: FakeDecisionsService.result)
        let service = FakeDecisionsService()
        service.models = .success([testDecision("anyrouter/decision"), testDecision("x/a")])
        let store = newStore(service)
        await store.loadModels()
        store.restore(record)
        #expect(store.selectedModel?.wireID == "x/a" && store.state == "old text")
        #expect(store.questions == [question])
        #expect(store.phase == .finished(FakeDecisionsService.result))
    }

    @Test func aSavedRunThatCannotBeReadLeavesTheFormAlone() throws {
        let record = try DecisionRunRecord(modelID: "x/a", state: "old", questions: [], result: FakeDecisionsService.result)
        record.resultJSON = Data("garbage".utf8)
        let store = newStore()
        store.state = "mine"
        store.restore(record)
        #expect(store.state == "mine" && store.phase == .idle)
        record.questionsJSON = Data("garbage".utf8)
        #expect(record.questions.isEmpty)
    }

    @Test func attachingAContextLetsLaterRunsBeSaved() async throws {
        let (container, context) = try makeContext()
        let store = await makeStore()
        store.attach(context)
        await store.run()
        #expect(try context.fetchCount(FetchDescriptor<DecisionRunRecord>()) == 1)
        withExtendedLifetime(container) {}
    }

    private func jpeg() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).jpegData(withCompressionQuality: 0.9) { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 40))
        }
    }

    private func appStore(_ service: FakeDecisionsService = FakeDecisionsService(), context: ModelContext? = nil) async throws -> (DecisionsStore, DecisionApp) {
        let store = newStore(service, context: context)
        store.loadApps()
        await store.loadModels()
        let app = try #require(store.apps.first { $0.id == "receipt-sort" })
        return (store, app)
    }

    @Test func theBundledAppsLoadAndAMissingFileIsReported() async throws {
        let (store, _) = try await appStore()
        #expect(store.apps.count == 4 && store.appsError == nil)
        let broken = newStore()
        broken.loadApps(bundle: Bundle(path: NSTemporaryDirectory()))
        #expect(broken.apps.isEmpty && broken.appsError != nil)
    }

    @Test func openingAnAppClearsTheFormAndPicksItsModel() async throws {
        let service = FakeDecisionsService()
        service.models = .success([testDecision("anyrouter/decision"), testDecision("google/gemini-decision-1", vision: true)])
        let (store, app) = try await appStore(service)
        store.state = "old"
        store.addQuestion()
        await store.loadModels()
        store.start(app)
        #expect(store.state.isEmpty && store.questions.isEmpty && store.images.isEmpty && store.phase == .idle)
        #expect(store.app == app && store.selectedModel?.wireID == "google/gemini-decision-1")
        store.start(nil)
        #expect(store.app == nil && store.selectedModel?.wireID == "anyrouter/decision", "the custom decision starts on the free model")
    }

    @Test func anAppOpenedBeforeTheModelsArriveStillGetsItsModel() async throws {
        let service = FakeDecisionsService()
        let store = newStore(service)
        store.loadApps()
        store.start(try #require(store.apps.first { $0.id == "receipt-sort" }))
        await store.loadModels()
        #expect(store.selectedModel?.wireID == "google/gemini-decision-1")
        service.models = .failure(TestFailure(message: "offline"))
        await store.loadModels()
        #expect(store.models.kindLoadFailure == nil, "a loaded list is not fetched again")
    }

    @Test func theComposerOpensTheCustomDecisionWithItsText() {
        let store = newStore()
        store.startCustom(state: "Should I reply?")
        #expect(store.app == nil && store.state == "Should I reply?" && store.questions.isEmpty)
    }

    @Test func samplesFillTheTextAndForTheCustomDecisionTheQuestions() async throws {
        let (store, app) = try await appStore()
        store.start(app)
        store.fill(with: app.samples[0])
        #expect(store.state == app.samples[0].text)
        let sample = DecisionsLogic.samples[0]
        store.start(nil)
        store.fill(with: sample)
        #expect(store.state == sample.state && store.questions == sample.questions && store.canRun)
    }

    @Test func runFollowsTheAppsFixedQuestionsAndNeedsOnlyContent() async throws {
        let service = FakeDecisionsService()
        let (store, app) = try await appStore(service)
        store.start(app)
        #expect(store.blocker == "Add something to judge." && !store.canRun)
        store.state = "Corner Cafe total 9.40"
        #expect(store.blocker == nil && store.canRun)
        await store.run()
        #expect(service.requests.first?.questions.map(\.id) == ["business", "category", "deductible"])
    }

    @Test func theCustomDecisionNeedsAQuestionBeforeRun() async {
        let store = newStore()
        await store.loadModels()
        store.state = "text"
        #expect(store.blocker == "Add a question.")
        store.addQuestion()
        #expect(store.blocker == "Write the question.")
    }

    @Test func photoInputFollowsTheAppAndTheModel() async throws {
        let service = FakeDecisionsService()
        service.models = .success([testDecision("x/t"), testDecision("x/v", vision: true)])
        let (store, app) = try await appStore(service)
        store.start(app)
        #expect(store.selectedModel?.wireID == "x/t", "neither named model is listed, so the first one that runs")
        #expect(!store.showsImageInput)
        store.choose(try #require(store.models.models(of: .decision).last))
        #expect(store.showsImageInput && store.selectedModel?.wireID == "x/v")
    }

    @Test func photosAreAddedShrunkCappedAndRemoved() async throws {
        let service = FakeDecisionsService()
        let store = await makeStore(service)
        await store.addImages([jpeg(), Data("nope".utf8)])
        #expect(store.images.count == 1 && store.images[0].mediaType == "image/jpeg")
        #expect(store.imageError == "That photo could not be read.")
        await store.addImages([jpeg(), jpeg(), jpeg(), jpeg()])
        #expect(store.images.count == 4 && store.imageError == "You can add up to 4 photos.")
        await store.run()
        #expect(service.requests.first?.images.count == 4)
        store.removeImage(at: 9)
        #expect(store.images.count == 4)
        store.removeImage(at: 0)
        #expect(store.images.count == 3 && store.imageError == nil)
    }

    @Test func aRefusedPhotoOffersAnotherModel() async {
        let service = FakeDecisionsService()
        service.outcome = .failure(DecisionRunError.imagesRefused(serverMessage: "bad"))
        let store = await makeStore(service)
        await store.run()
        #expect(store.phase == .failed(message: "This model can't read photos. Choose another model.", canChangeModel: true))
    }

    @Test func aSavedAppRunReopensItsApp() async throws {
        let (container, context) = try makeContext()
        let (store, app) = try await appStore(context: context)
        store.start(app)
        store.state = "Receipt text"
        await store.run()
        let record = try #require(try context.fetch(FetchDescriptor<DecisionRunRecord>()).first)
        #expect(record.appID == "receipt-sort")
        store.start(nil)
        store.restore(record)
        #expect(store.app == app && store.state == "Receipt text")
        record.appID = "gone"
        store.restore(record)
        #expect(store.app == nil)
        withExtendedLifetime(container) {}
    }

    @Test func aCustomDecisionIsSavedAsAnApp() async throws {
        let (container, context) = try makeContext()
        let store = await makeStore(context: context)
        #expect(store.saveApp(named: " Refunds ") == nil)
        let records = try context.fetch(FetchDescriptor<SavedDecisionApp>())
        #expect(records.count == 1)
        let app = try #require(records.first?.app)
        #expect(app.title == "Refunds" && app.questions.map(\.prompt) == ["Is it urgent?"] && app.samples.first?.text == "Please refund my order")
        #expect(DecisionAppsLogic.problem(with: app) == nil)
        withExtendedLifetime(container) {}
    }

    @Test func aDeletedAppComesBackWithUndoInItsOldPlace() async throws {
        let (container, context) = try makeContext()
        let store = await makeStore(context: context)
        #expect(store.saveApp(named: "Refunds") == nil)
        let record = try #require(try context.fetch(FetchDescriptor<SavedDecisionApp>()).first)
        record.createdAt = Date(timeIntervalSince1970: 5)
        let app = try #require(record.app)

        store.deleteApp("another")
        #expect(store.undo == nil)
        store.deleteApp(app.id)
        #expect(try context.fetchCount(FetchDescriptor<SavedDecisionApp>()) == 0)
        let notice = try #require(store.undo)
        #expect(notice.text == "Refunds deleted")
        notice.undo()
        let back = try #require(try context.fetch(FetchDescriptor<SavedDecisionApp>()).first)
        #expect(back.app == app, "its runs still open it, and its row is the same")
        #expect(back.createdAt == Date(timeIntervalSince1970: 5), "the list is sorted by this date")
        withExtendedLifetime(container) {}
    }

    @Test func anAppThatIsNotReadyIsNotSaved() async throws {
        let (container, context) = try makeContext()
        let store = await makeStore(context: context)
        #expect(store.saveApp(named: "  ") == "Name the app.")
        store.questions = []
        #expect(store.saveApp(named: "Refunds") == "Add a question.")
        #expect(try context.fetchCount(FetchDescriptor<SavedDecisionApp>()) == 0)
        let withoutContext = await makeStore()
        #expect(withoutContext.saveApp(named: "Refunds") == "The app could not be saved.")
        withExtendedLifetime(container) {}
    }

    @Test func aSavedAppRoundTripsAndOneThatCannotBeReadIsSkipped() throws {
        let app = try AppsLogic.makeApp(
            title: "Refunds", state: "x", questions: [QuestionDraft(kind: .yesNo, prompt: "Is it?")], id: UUID()).get()
        let record = try SavedDecisionApp(app: app)
        #expect(record.app == app)
        record.appJSON = Data("garbage".utf8)
        #expect(record.app == nil)
    }

    @Test func aRunOfASavedAppReopensThatApp() async throws {
        let store = await makeStore()
        let saved = try AppsLogic.makeApp(
            title: "Refunds", state: "x", questions: [QuestionDraft(kind: .yesNo, prompt: "Is it?")], id: UUID()).get()
        store.savedApps = [saved]
        let record = try DecisionRunRecord(modelID: "x/a", state: "old", questions: [], result: FakeDecisionsService.result, appID: saved.id)
        store.restore(record)
        #expect(store.app == saved && store.state == "old")
    }

    @Test func signedOutRunSaysToSignIn() async {
        let store = await makeStore()
        #expect(store.isSignedIn && store.blocker == nil)
        store.isSignedIn = false
        #expect(store.blocker == "Sign in to run" && !store.canRun)
    }
}
