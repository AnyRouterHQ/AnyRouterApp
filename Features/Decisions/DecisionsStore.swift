import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class DecisionsStore {
    enum Phase: Equatable {
        case idle
        case running
        case finished(DecisionResult)
        case failed(message: String, canChangeModel: Bool)
    }

    private(set) var apps: [DecisionApp] = []
    private(set) var appsError: String?
    var savedApps: [DecisionApp] = []
    /// The Undo for a deleted app. It is kept here because the delete can come from the app's page and the Undo shows on
    /// the list behind it.
    var undo: UndoNotice?
    var isSignedIn = true
    private(set) var app: DecisionApp?
    var state = ""
    var questions: [QuestionDraft] = []
    private(set) var images: [DecisionImage] = []
    private(set) var imageError: String?
    private(set) var phase: Phase = .idle
    /// The run stopped because the person has not agreed yet that text goes to AnyRouter. The screen asks.
    var asksForCloud = false
    private var pickedID: String?
    private var runCount = 0

    private let service: any DecisionsService
    let models: ModelStore
    private let picks: MiniAppModelPicks
    private var context: ModelContext?

    init(service: any DecisionsService, models: ModelStore, picks: MiniAppModelPicks = MiniAppModelPicks(), context: ModelContext? = nil) {
        self.service = service
        self.models = models
        self.picks = picks
        self.context = context
        pickedID = picks.pick(for: pickKey)
    }

    func attach(_ context: ModelContext) { self.context = context }

    func loadApps(bundle: Bundle? = nil) {
        do {
            apps = try DecisionAppsLogic.load(bundle: bundle)
            appsError = nil
        } catch {
            appsError = error.localizedDescription
        }
    }

    func start(_ app: DecisionApp?) {
        runCount += 1
        self.app = app
        state = ""
        questions = []
        images = []
        imageError = nil
        phase = .idle
        pickedID = picks.pick(for: pickKey)
    }

    func startCustom(state text: String) {
        start(nil)
        state = text
    }

    func fill(with sample: DecisionApp.Sample) { state = sample.text }

    func fill(with sample: DecisionSample) {
        state = sample.state
        questions = sample.questions
    }

    var requirement: ModelRequirement { .decision(requiredInputs: images.isEmpty ? [] : [.image]) }

    var selectedModel: ModelDescriptor? {
        MiniAppModelChoice.choose(
            [pickedID, app?.preferredModel, app?.fallbackModel, DecisionsLogic.defaultModelID],
            from: models.listed(for: requirement))
    }

    func choose(_ model: ModelDescriptor) {
        pickedID = model.wireID
        picks.remember(model, for: pickKey)
    }

    private var pickKey: String {
        guard let app else { return "decisions.custom" }
        return "decisions.\(app.id)"
    }

    private var modelID: String {
        guard let selectedModel else { return "" }
        return selectedModel.wireID
    }

    var showsImageInput: Bool { DecisionAppsLogic.showsImageInput(app: app, model: selectedModel) }

    var blocker: String? {
        if !isSignedIn { return AppsLogic.signInSubtitle }
        if let app { return DecisionAppsLogic.blocker(app, model: modelID, state: state, images: images) }
        return DecisionsLogic.blocker(
            model: modelID, state: state, images: images, questionProblem: DecisionsLogic.questionProblem(questions))
    }

    var canRun: Bool { phase != .running && blocker == nil }

    func loadModels() async {
        guard models.models(of: .decision).isEmpty else { return }
        await models.refreshKinds()
    }

    func saveApp(named title: String) -> String? {
        switch AppsLogic.makeApp(title: title, state: state, questions: questions, id: UUID()) {
        case .failure(let error):
            return error.message
        case .success(let app):
            guard let context, let record = try? SavedDecisionApp(app: app) else { return "The app could not be saved." }
            context.insert(record)
            try? context.save()
            return nil
        }
    }

    func deleteApp(_ id: String) {
        guard let context, let record = try? context.fetch(FetchDescriptor<SavedDecisionApp>()).first(where: { $0.app?.id == id }),
              let app = record.app else { return }
        let createdAt = record.createdAt
        context.delete(record)
        try? context.save()
        undo = UndoNotice(text: "\(app.title) deleted") {
            guard let back = try? SavedDecisionApp(app: app, createdAt: createdAt) else { return }
            context.insert(back)
            try? context.save()
        }
    }

    func addQuestion(_ kind: QuestionDraft.Kind = .yesNo) {
        questions.append(QuestionDraft(kind: kind, list: kind == .rubric ? DecisionsLogic.defaultLevels : ""))
    }

    /// Takes a question out. What it returns puts the question back in its place.
    func removeQuestion(_ id: QuestionDraft.ID) -> (@MainActor () -> Void)? {
        guard let index = questions.firstIndex(where: { $0.id == id }) else { return nil }
        let question = questions.remove(at: index)
        return { self.questions.insert(question, at: min(index, self.questions.count)) }
    }

    func addImages(_ sources: [Data]) async {
        let room = DecisionsLogic.slots(adding: sources.count, held: images.count)
        imageError = room < sources.count ? DecisionsLogic.imageProblemText(.tooMany) : nil
        for source in sources.prefix(room) {
            switch await Self.fit(source) {
            case .success(let image): images.append(image)
            case .failure(let problem): imageError = DecisionsLogic.imageProblemText(problem)
            }
        }
    }

    func removeImage(at index: Int) {
        guard images.indices.contains(index) else { return }
        images.remove(at: index)
        imageError = nil
    }

    @concurrent private static func fit(_ source: Data) async -> Result<DecisionImage, DecisionsLogic.ImageProblem> {
        DecisionsLogic.fit(source) { ImageProcessing.jpeg(from: $0, maxSide: $1) }
    }

    private var request: DecisionRequest? {
        if let app { return DecisionAppsLogic.request(app, model: modelID, state: state, images: images) }
        return DecisionsLogic.request(model: modelID, state: state, questions: questions, images: images)
    }

    func pickTool(question: String, names: [String]) async -> String? {
        guard let model = selectedModel, !names.isEmpty else { return nil }
        let request = DecisionRequest(
            model: model.wireID, state: question, questions: [ToolSidecar.decisionQuestion(names: names)])
        guard let result = try? await service.run(request),
              case .answered(let verdict) = result.answers.first?.outcome else { return nil }
        return verdict.headline
    }

    func run() async {
        guard canRun, let request else { return }
        let ran = (modelID: modelID, state: state, questions: questions, appID: app?.id ?? "")
        runCount += 1
        let id = runCount
        phase = .running
        do {
            let result = try await service.run(request)
            save(result, modelID: ran.modelID, state: ran.state, questions: ran.questions, appID: ran.appID)
            finish(id, .finished(result))
        } catch is CloudNotAllowed {
            asksForCloud = true
            finish(id, .idle)
        } catch {
            finish(id, .failed(message: error.localizedDescription, canChangeModel: error is DecisionRunError))
        }
    }

    private func finish(_ id: Int, _ phase: Phase) {
        if id == runCount { self.phase = phase }
    }

    func restore(_ record: DecisionRunRecord) {
        guard let result = record.result else { return }
        runCount += 1
        app = (apps + savedApps).first { $0.id == record.appID }
        pickedID = record.modelID
        state = record.state
        questions = record.questions
        images = []
        imageError = nil
        phase = .finished(result)
    }

    private func save(_ result: DecisionResult, modelID: String, state: String, questions: [QuestionDraft], appID: String) {
        guard let context, let record = try? DecisionRunRecord(
            modelID: modelID, state: state, questions: questions, result: result, appID: appID) else { return }
        context.insert(record)
        if let all = try? context.fetch(FetchDescriptor<DecisionRunRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])) {
            for old in all.dropFirst(DecisionsLogic.recentLimit) { context.delete(old) }
        }
        try? context.save()
    }
}
