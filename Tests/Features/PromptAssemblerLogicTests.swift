import Foundation
import Testing
@testable import AnyRouter

struct PromptAssemblerLogicTests {
    private let turns = [
        ModelMessage(role: .user, content: "Question 4"), ModelMessage(role: .assistant, content: "Reply."),
        ModelMessage(role: .user, content: "Question 5"),
    ]

    /// The app's base prompt comes first (agent v2 U22), then the instructions, the profile and the skills index.
    @Test func theSystemMessageHoldsTheBaseThenInstructionsThenProfileAndNothingThatChanges() {
        let base = AppPrompt.text + "\n\n"
        let plain = PromptAssembler.assemble(instructions: "Be brief.", profile: "P", summary: nil, turns: turns)
        let later = PromptAssembler.assemble(instructions: "Be brief.", profile: "P", summary: "S", turns: turns)
        #expect(plain.systemPrompt == base + "Be brief.\n\nP")
        #expect(later.systemPrompt == plain.systemPrompt, "a summary or a recall never changes the start of the request")
        #expect(PromptAssembler.assemble(instructions: nil, profile: "P", summary: nil, turns: turns).systemPrompt == base + "P")
        let bare = PromptAssembler.assemble(instructions: nil, profile: nil, summary: nil, turns: turns)
        #expect(bare.systemPrompt == AppPrompt.text, "a chat with nothing of its own still starts with the base prompt")
        #expect(bare.used[.base] == TokenCountLogic.estimate(AppPrompt.text))
        let withSkills = PromptAssembler.assemble(instructions: "Be brief.", profile: "P", skills: "S", summary: nil, turns: turns)
        #expect(withSkills.systemPrompt == base + "Be brief.\n\nP\n\nS")
        #expect(withSkills.used[.skills] == TokenCountLogic.estimate("S"))
    }

    @Test func theSummaryGoesWithTheFirstQuestionSoRolesStillAlternate() {
        let prompt = PromptAssembler.assemble(instructions: nil, profile: nil, summary: "They talked about actors.", turns: turns)
        #expect(prompt.messages.map(\.role) == [.user, .assistant, .user])
        #expect(prompt.messages[0].content == PromptAssembler.summaryHeading + "\nThey talked about actors.\n\nQuestion 4")
        #expect(prompt.messages[1].content == "Reply.")
        #expect(prompt.messages[2].content == "Question 5")
        let answerOnly = [ModelMessage(role: .assistant, content: "Hello")]
        #expect(PromptAssembler.assemble(instructions: nil, profile: nil, summary: "S", turns: answerOnly).messages == answerOnly)
    }

    /// Web results, memories, a device skill and the @mention hint go in front of the question in one order, and the
    /// question is sent with them the same way on every later turn (agent v2 U6).
    @Test func aQuestionsContextGoesInFrontOfItInOneOrder() {
        let context = PromptAssembler.injectedContext("Web", nil, "Memories", "Use the tools of Exa to answer this message.")
        #expect(context == "Web\n\nMemories\n\nUse the tools of Exa to answer this message.")
        #expect(PromptAssembler.injectedContext(nil, nil) == nil)
        #expect(PromptAssembler.injectedContext("Web", PromptAssembler.injectedContext("Memories")) == PromptAssembler.injectedContext("Web", "Memories"),
                "results added later land where they would have been")
        let question = ModelMessage(role: .user, content: "Question 5")
        #expect(PromptAssembler.sent(question, context: "Memories").content == "Memories\n\nQuestion 5")
        #expect(PromptAssembler.sent(question, context: nil) == question)
    }

    /// A question's context goes only to the model that answered it: a device-only memory a local model was given must
    /// not reach a cloud model the chat switches to (agent design E8).
    @Test func aQuestionsContextIsSentAgainOnlyToTheModelThatAnsweredIt() {
        let start = Date(timeIntervalSince1970: 1)
        func record(_ role: ModelMessage.Role, _ seconds: TimeInterval, context: String? = nil, model: String? = nil) -> MessageRecord {
            let made = MessageRecord(role: role, content: "", createdAt: start.addingTimeInterval(seconds), modelID: model)
            made.injectedContext = context
            return made
        }
        let local = record(.user, 0, context: "Device memories")
        let plain = record(.user, 2)
        let cloud = record(.user, 4, context: "Cloud memories")
        let asked = record(.user, 6, context: "Newest")
        let records = [local, record(.assistant, 1, model: "gguf/a"), plain, record(.assistant, 3, model: "gguf/a"),
                       cloud, record(.assistant, 5, model: "anyrouter/b"), asked]
        #expect(PromptAssembler.replayed(records, for: "anyrouter/b") { _ in true } == [cloud.id: "Cloud memories", asked.id: "Newest"])
        #expect(PromptAssembler.replayed(records, for: "gguf/a") { _ in true } == [local.id: "Device memories", asked.id: "Newest"])
        #expect(PromptAssembler.replayed(records, for: "anyrouter/b") { _ in false } == [asked.id: "Newest"],
                "a reply whose memories may no longer go leaves its question's context out")
    }

    @Test func theReportCountsEverySectionAndTheirSum() {
        let prompt = PromptAssembler.assemble(instructions: "Be brief.", profile: nil, summary: "S", turns: turns)
        #expect(prompt.used[.instructions] == TokenCountLogic.estimate("Be brief."))
        #expect(prompt.used[.profile] == 0)
        #expect(prompt.used[.summary] == TokenCountLogic.estimate(PromptAssembler.summaryHeading + "\nS"))
        #expect(prompt.used[.turns] == turns.reduce(0) { $0 + TokenCountLogic.estimate($1.content) + PromptAssembler.perMessageTokens })
        #expect(prompt.total == PromptSection.allCases.reduce(0) { $0 + (prompt.used[$1] ?? 0) })
    }

    @Test func theBudgetFollowsTheEngineWindow() {
        func model(_ source: ModelSource, _ context: Int?) -> ModelDescriptor {
            ModelDescriptor(id: "m", source: source, displayName: "m", contextLength: context, capabilities: [.chat], sizeBytes: nil, isInstalled: true)
        }
        #expect(PromptBudget.forModel(model(.apple, 4096)) == PromptBudget(profile: 120, memoryHits: 150, skillSteps: 250))
        #expect(PromptBudget.forModel(model(.apple, 32_768)) == PromptBudget(profile: 200, memoryHits: 300, skillSteps: 400),
                "Apple on Private Cloud Compute reads its own 32K context")
        #expect(PromptBudget.forModel(model(.gguf, nil)) == PromptBudget(profile: 120, memoryHits: 150, skillSteps: 250))
        #expect(PromptBudget.forModel(model(.gguf, 4096)) == PromptBudget(profile: 120, memoryHits: 150, skillSteps: 250))
        #expect(PromptBudget.forModel(model(.mlx, 8192)) == PromptBudget(profile: 200, memoryHits: 300, skillSteps: 400))
        #expect(PromptBudget.forModel(model(.anyrouter, 128_000)) == PromptBudget(profile: 500, memoryHits: 1500, skills: 1500))
    }
}
