import Foundation
import SwiftData

/// What the model reads before its next answer, and what the user takes out of it (designs AC-21 and AC-22).
extension ChatViewModel {
    /// How full the model's window is with this chat (0.42 is 42%). Nil when the model does not say its window.
    var contextFraction: Double? { contextUse?.fraction }

    func refreshContext() {
        compactsNext = false
        guard let thread, let model else { return contextUse = nil }
        let live = CompactionLogic.live(messages: turns(of: thread, for: model, readsAll: true), compaction: thread.compactions.last)
        let chosenTools = agents?.chatAgent(for: thread)?.toolNames
        let skills = offeredSkills(to: model, hasChosenTools: chosenTools != nil)
        var use = ContextUseLogic.Input(messages: live.messages.map(\.withCardsAsText))
        for message in thread.messages { use.steps[message.id] = message.toolSteps }
        use.leftOut = Set(thread.leftOut)
        use.compaction = live.applied
        use.rules = [AppPrompt.text] + [skillsNote(skills, for: model)].compactMap { $0 }
        use.instructions = InstructionsLogic.effective(chat: chatInstructions, global: settings.systemPrompt)
        use.memory = memoryProfile(for: thread, model: model)
        if supportsTools {
            if toolsEnabled {
                use.tools = listedTools(for: model, thread: thread, skills: skills, chosen: chosenTools)
            } else {
                use.switchedOff.insert(.tools)
            }
        }
        if settings.useMemory, thread.memoryOff { use.switchedOff.insert(.memory) }
        use.sendsImages = model.supportsVision
        use.window = CompactionLogic.window(for: model)
        let found = ContextUseLogic.use(use)
        contextUse = found
        let maxOutput = settings.generationParams.maxTokens
        // What a reply measures (`automaticPlan`) is a part of the total, so it is only added up for a chat that is long.
        guard let budget = ContextBudget.of(model, maxOutput: maxOutput), found.total >= budget.trigger else { return }
        let used = PromptAssembler.assemble(
            instructions: use.instructions, profile: use.memory, skills: skillsNote(skills, for: model), summary: live.applied?.summary,
            turns: CompactionLogic.live(messages: turns(of: thread, for: model), compaction: live.applied).messages).total
        compactsNext = automaticPlan(thread: thread, model: model, used: used, maxOutput: maxOutput, placeholder: id) != nil
    }

    /// The file or the result stays in the chat. The model does not read it any more.
    func takeOut(_ item: ContextItem) {
        saveFlag { $0.leftOut += item.keys }
        refreshContext()
    }

    func putBack(_ item: ContextItem) {
        saveFlag { $0.leftOut.removeAll { item.keys.contains($0) } }
        refreshContext()
    }

    /// The skills a cloud reply may read. Nil when it may not read any.
    func offeredSkills(to model: ModelDescriptor, hasChosenTools: Bool) -> [Skill]? {
        guard model.source == .anyrouter, toolsEnabled, model.capabilities.contains(.tools), !hasChosenTools else { return nil }
        return SkillLibraryLogic.active(try? SkillStore(context: context).enabledSkills())
    }

    func skillsNote(_ skills: [Skill]?, for model: ModelDescriptor) -> String? {
        RichGuide.adding(to: skills.flatMap { SkillLogic.index($0, budget: PromptBudget.forModel(model).skills) }, for: model.source)
    }

    /// The app's own tools of a cloud reply, which are not in Settings: memory, skills, notes and artifacts.
    func ownTools(
        for model: ModelDescriptor, thread: ThreadRecord, reply: MessageRecord, skills: [Skill]?, notes: ChatNotes?, isRun: Bool,
        hasChosenTools: Bool, isTask: Bool = false, isUsersTask: Bool = false
    ) -> [any BuiltInTool] {
        guard model.source == .anyrouter else { return [] }
        var tools: [any BuiltInTool] = []
        if settings.useMemory, !thread.memoryOff, !isRun {
            tools = ChatMemoryTools(context: context, thread: thread, reply: reply, settings: settings).tools
        }
        if let skills {
            tools.append(ReadSkillTool(skills: skills))
            if !isRun { tools.append(ProposeSkillTool(store: SkillProposalStore(context: context, reply: reply))) }
        }
        if let notes { tools.append(NotesTool(notes: notes)) }
        // Nobody watches a task. One that the user started makes and changes its own artifacts, which stay on the device. One
        // that the bot started asks before it makes something.
        if !hasChosenTools, !isRun || isTask {
            tools += ArtifactStore(context: context, reply: reply).tools(asking: isRun && !isUsersTask, ownOnly: isUsersTask)
        }
        return tools
    }

    /// The tools that the next message would list. The reply is not written, so it stays out of the chat.
    private func listedTools(for model: ModelDescriptor, thread: ThreadRecord, skills: [Skill]?, chosen: [String]?) -> [ToolSpec] {
        var toolContext = Self.toolContext(for: thread, modelSource: model.source)
        toolContext.contextLength = model.contextLength
        toolContext.listsFileTools = model.source == .anyrouter
        toolContext.toolNames = chosen
        toolContext.toolPick = thread.toolPick.isEmpty ? nil : .kept(thread.toolPick)
        toolContext.memoryTools = ownTools(
            for: model, thread: thread, reply: MessageRecord(role: .assistant, content: ""), skills: skills,
            notes: chosen == nil ? ChatNotes(context: context, thread: thread) : nil, isRun: false, hasChosenTools: chosen != nil)
        return toolSpecs(toolContext)
    }
}
