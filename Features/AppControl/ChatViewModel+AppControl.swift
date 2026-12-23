import Foundation
import SwiftData

/// What the chat screen gives a chat, so the user can change the app by asking there.
struct AppControlAccess {
    let voice: VoiceSettings
    /// The switch "Change app settings".
    let isOn: @MainActor () -> Bool
}

extension ChatViewModel {
    /// The only place that lets a reply change the app. Nil, and then the tools do not exist, unless the user's own message
    /// in a chat on the screen asks for the reply. The caller leaves out runs: schedules, tasks of a channel, a bot's work.
    func appControl(
        for reply: MessageRecord, in thread: ThreadRecord, model: ModelDescriptor, question: MessageRecord?, skills: [Skill], isResuming: Bool
    ) -> AppControl? {
        guard let appControl, appControl.isOn(), !isUnattended, !isAway, channel == nil, thread.isListed,
            model.capabilities.contains(.tools), let question, question.authorship != .automatic,
            // A tapped choice holds words that a model wrote.
            question.origin != MessageRecord.choiceOrigin
        else { return nil }
        let isSmall = model.source != .anyrouter
        let keys = isSmall ? AppSettingLogic.matches(in: question.content) : AppSetting.allCases.filter { $0 != .pauseBot }
        if keys.isEmpty { return nil }
        let waiting = reply.toolSteps.filter { $0.result == nil && AppControlTool.names.contains($0.call.name) }
            .compactMap { MCPToolHost.arguments(from: $0.call.argumentsJSON) }
        // A skill from an address or a hub was written by others.
        let hasForeignSkill = skills.contains { $0.source != .bundled }
        return AppControl(
            store: AppSettingStore(chat: self, voice: appControl.voice), keys: keys, reply: reply,
            waiting: isResuming ? Set(waiting) : nil,
            isMixed: { hasForeignSkill || Self.holdsOutsideText(thread) })
    }

    /// Whether the model reads anything here that the user did not type. What cannot be told counts.
    static func holdsOutsideText(_ thread: ThreadRecord) -> Bool {
        holdsForeignWords(thread) || OutsideText.wasRead(in: thread)
            // The notes stay when the reply that wrote them, and what it had read, is replaced.
            || !thread.notes.isEmpty
            || thread.messages.contains { $0.injectedContext.map(SkillLogic.holdsForeignSteps) == true }
            || remembersForeignWords(thread)
    }

    private static func holdsForeignWords(_ thread: ThreadRecord) -> Bool {
        thread.messages.contains { $0.role == .user && $0.authorship != .typed }
    }

    /// Whether a memory in front of the questions comes from a chat with words that the user did not type, as a paste that
    /// says "remember that …". A chat that is gone cannot be told.
    private static func remembersForeignWords(_ thread: ThreadRecord) -> Bool {
        guard let context = thread.modelContext else { return true }
        let read = Set(thread.messages.flatMap(\.memoryHits).map(\.memoryID) + (thread.profileSnapshot ?? []).map(\.id))
        let sources = MemoryStore(context: context).items.filter { read.contains($0.id) && $0.origin != .typedInSettings }.map(\.sourceThreadID)
        if sources.isEmpty { return false }
        guard let threads = try? context.fetch(FetchDescriptor<ThreadRecord>()) else { return true }
        return sources.contains { id in threads.first { $0.id == id }.map(holdsForeignWords) ?? true }
    }

    /// A question that waited through a relaunch is asked again, also when it was answered just before: the card then showed
    /// what may not be true any more.
    func appControlApprover(_ control: AppControl, run: AgentRunRecord, reply: MessageRecord) -> AppChangeApprover? {
        approver.map { base in
            let recording = recordingApprover(base, run: run, reply: reply)
            return AppChangeApprover(
                base: RunRecordingApprover(base: base, decided: [:], asking: recording.asking, answered: recording.answered),
                control: control)
        }
    }
}
