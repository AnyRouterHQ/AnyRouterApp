import Foundation

/// Why the model of an agent cannot be used now.
enum AgentModelBlock: Error, Equatable, Sendable {
    case offline, signedOut, unavailable
    /// The user has not agreed yet to send messages to cloud models.
    case notAllowed
    /// The same for Apple Intelligence (Cloud).
    case appleNotAllowed
    /// A downloaded model does not run in the background.
    case needsApp

    var message: String {
        switch self {
        case .offline: "The bot's model needs an internet connection."
        case .signedOut: "The bot uses an AnyRouter model. Sign in, or choose a model on this device."
        case .unavailable: "The bot's model is not available. Choose another one in Edit."
        case .notAllowed: "The bot uses a cloud model. Turn on \"\(CloudConsentLogic.Receiver.anyRouter.switchTitle)\" in Settings, Privacy first."
        case .appleNotAllowed: "The bot uses Apple Intelligence (Cloud). Turn on \"\(CloudConsentLogic.Receiver.apple.switchTitle)\" in Settings, Privacy first."
        case .needsApp: "The bot's model runs only while AnyRouter is open. Open the app, or choose a fallback model."
        }
    }

    /// What becomes of a due run that cannot start. In the background it waits for the app to open.
    func dueRun(inBackground: Bool) -> AgentDueRunBlock {
        switch self {
        case _ where inBackground: .waits
        case .offline, .needsApp: .waits
        case .unavailable, .notAllowed, .appleNotAllowed, .signedOut: .isHeld
        }
    }
}

enum AgentDueRunBlock: Equatable, Sendable {
    /// For what can pass by itself.
    case waits
    /// Something is missing on this device only, so the slot is left to the user's other ones until the next slot comes.
    case isHeld
}

/// What a run needs to know about the device when it picks its model.
struct AgentRunConditions: Equatable, Sendable {
    var isOnline = true
    var isSignedIn = true
    var isCloudAllowed = true
    var isAppleCloudAllowed = true
    var isInBackground = false
}

/// One slot of a schedule that waits to run. Values, because the records may go while a run starts.
struct AgentDueRun: Equatable, Sendable {
    var agentID: String
    var scheduleID: String
    var prompt: String
    var slot: Date
}

enum AgentRunnerLogic {
    enum HeldSlot: Equatable, Sendable {
        case waits
        /// The next slot is there and no device has run this one.
        case isOver
        /// It has run, or the schedule is not what it was.
        case isGone
    }

    /// A time that comes only once has no next slot to end the wait.
    static let heldOnceLimit: TimeInterval = 86_400

    static func heldSlot(_ slot: Date, of timing: AgentScheduleTiming?, now: Date) -> HeldSlot {
        guard let timing, slot > timing.activeFrom, let due = timing.dueSlot(at: now), due >= slot else { return .isGone }
        if let last = timing.lastRunAt, last >= slot { return .isGone }
        if case .once = timing.rule { return now.timeIntervalSince(slot) >= heldOnceLimit ? .isOver : .waits }
        return due > slot ? .isOver : .waits
    }

    /// What the agent is asked when the user starts a run without words of their own.
    static let manualPrompt = "Work on your goal now and take the clear next step. "
        + "Then report the result, what is not done and what needs me."

    static func source(of modelID: String) -> ModelSource? { ModelSource(rawValue: String(modelID.prefix { $0 != "/" })) }

    /// A downloaded model, which needs the app in the foreground: the GPU, or more memory than the background gives.
    static func isLocal(_ modelID: String) -> Bool { [.gguf, .mlx].contains(source(of: modelID)) }

    /// The model that a run in the background asks for: the fallback in place of a downloaded one.
    private static func backgroundModelID(_ setup: AgentConfig, _ id: String) -> String? {
        guard isLocal(id) else { return id }
        return setup.fallbackModelRef.flatMap { isLocal($0) ? nil : $0 }
    }

    /// A run in the background is no use without a connection.
    static func needsNetwork(_ setup: AgentConfig, modelRef: String?) -> Bool {
        backgroundModelID(setup, modelRef ?? AppleFoundationEngine.modelID).flatMap(source) == .anyrouter
    }

    /// The model for a run: the agent's own, or in the background its fallback when the own one cannot run there. It never
    /// picks another model by itself, because that could cost money or send data the user did not agree to.
    static func model(
        for setup: AgentConfig, modelRef: String?, in models: [ModelDescriptor], conditions: AgentRunConditions
    ) -> Result<ModelDescriptor, AgentModelBlock> {
        var id = modelRef ?? AppleFoundationEngine.modelID
        if conditions.isInBackground {
            guard let allowed = backgroundModelID(setup, id) else { return .failure(.needsApp) }
            id = allowed
        }
        if source(of: id) == .anyrouter {
            if !conditions.isSignedIn { return .failure(.signedOut) }
            // Asked first: without a connection the list of cloud models may be missing.
            if !conditions.isOnline { return .failure(.offline) }
        }
        guard let model = models.first(where: { $0.id == id && $0.isInstalled }) else {
            // Without any cloud model the list did not load, which says nothing about this one.
            let isUnknown = source(of: id) == .anyrouter && !models.contains { $0.source == .anyrouter }
            return .failure(isUnknown ? .offline : .unavailable)
        }
        if OfflineLogic.needsNetwork(model), !conditions.isOnline { return .failure(.offline) }
        switch CloudConsentLogic.receiver(of: model) {
        case .anyRouter where !conditions.isCloudAllowed: return .failure(.notAllowed)
        case .apple where !conditions.isAppleCloudAllowed: return .failure(.appleNotAllowed)
        default: return .success(model)
        }
    }
}
