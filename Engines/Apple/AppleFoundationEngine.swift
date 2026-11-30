import Foundation
import FoundationModels

/// Apple Foundation Models behind the `ModelProvider` contract: the on-device model, and from iOS 27 the same framework's
/// Private Cloud Compute model (`ApplePCCLogic.modelID`), which is a second model of this engine, not an engine of its own.
struct AppleFoundationEngine: ModelProvider {
    static let modelID = "apple/foundation"

    /// Reads Private Cloud Compute. Tests pass a stub.
    var pcc: any ApplePCCProbing = ApplePCCReader()
    /// The on-device model's window as the system reports it (4,096 on iOS 26; more on newer devices with iOS 27).
    /// Back-deployed to 26.0. Tests pass a size.
    var onDeviceContextSize: @Sendable () -> Int = { SystemLanguageModel.default.contextSize }
    /// Whether an on-device chat keeps its session between turns (agent v2 U15). The device A/B in
    /// `AppleSessionDeviceTests` decides it: a "drop" verdict turns this one switch off, and every turn then starts a new session.
    static let reusesSessions = true
    /// The kept session of the latest chat. It lives with the engine, which outlives a reply; each model value shares it.
    var sessions = AppleSessionKeeper<AppleKeptSession>(reuses: AppleFoundationEngine.reusesSessions)

    enum Failure: LocalizedError {
        case unavailable(String)
        case emptyPrompt

        var errorDescription: String? {
            switch self {
            case .unavailable(let note): return note
            case .emptyPrompt: return "Send a message first."
            }
        }
    }

    var source: ModelSource { .apple }

    /// Human-readable availability. `nil` means the model is ready.
    static func unavailabilityNote() -> String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return "This device cannot run Apple Foundation Models."
            case .appleIntelligenceNotEnabled: return "Turn on Apple Intelligence in Settings to use the on-device model."
            case .modelNotReady: return "Apple Foundation Models is still downloading."
            @unknown default: return "Apple Foundation Models is unavailable."
            }
        @unknown default:
            return "Apple Foundation Models is unavailable."
        }
    }

    /// Tool calling needs the model itself, so it is advertised only while the model is ready.
    static func capabilities(available: Bool) -> ModelCapabilities {
        available ? [.chat, .tools] : [.chat]
    }

    func availableModels() async throws -> [ModelDescriptor] {
        let ready = Self.unavailabilityNote() == nil
        let cloud = ApplePCCLogic.descriptor(await pcc.status())
        return [
            ModelDescriptor(
                id: Self.modelID,
                source: .apple,
                displayName: "Apple Intelligence",
                contextLength: onDeviceContextSize(),
                capabilities: Self.capabilities(available: ready),
                sizeBytes: nil,
                isInstalled: ready,
                // The reason shows in the picker when Apple Intelligence cannot be used.
                summary: Self.unavailabilityNote()
            ),
            cloud,
        ]
    }

    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        AppleChatModel(descriptor: descriptor, pcc: pcc, sessions: sessions)
    }

    /// A session on Private Cloud Compute. Only an iOS 27 SDK build can make one; any other build never gets here,
    /// because the model reports `.needsNewerSystem` and the request stops at the availability check.
    fileprivate static func cloudSession(tools: [any Tool], instructions: String?) throws -> LanguageModelSession {
        #if APPLE_PCC_SDK
        if #available(iOS 27.0, *) { return ApplePCCReader.session(tools: tools, instructions: instructions) }
        #endif
        throw Failure.unavailable(ApplePCCLogic.reason(.needsNewerSystem) ?? "")
    }

    /// Private Cloud Compute's own errors (daily limit, no network, busy) in words; every other error as it is.
    fileprivate static func userFacing(_ error: any Error) -> any Error {
        #if APPLE_PCC_SDK
        if #available(iOS 27.0, *), let failure = ApplePCCReader.failure(error) {
            return Failure.unavailable(ApplePCCLogic.text(failure))
        }
        #endif
        return error
    }
}

/// A session and the route its tools call through, kept between the turns of a chat. `LanguageModelSession` is not known to be
/// `Sendable`; the keeper hands it to one turn at a time.
struct AppleKeptSession: @unchecked Sendable {
    let session: LanguageModelSession
    let route: AppleToolRoute
}

/// One Apple model: the on-device one, or Private Cloud Compute's. The framework runs its own tool loop, with the
/// request's executor. Only the on-device model keeps its session and prewarms; Private Cloud Compute always starts new.
struct AppleChatModel: ChatModel {
    let descriptor: ModelDescriptor
    let pcc: any ApplePCCProbing
    let sessions: AppleSessionKeeper<AppleKeptSession>

    var traits: ModelTraits { ModelTraits(runsTools: true) }

    /// Loads the model for the chat's next turn: the kept session's resources when the chat has one, else a bare session's,
    /// since the instructions and tools of the turn are not known yet.
    func prewarm(chat: UUID) async {
        guard descriptor.id == AppleFoundationEngine.modelID, AppleFoundationEngine.unavailabilityNote() == nil else { return }
        if let kept = await sessions.session(for: chat) {
            kept.session.prewarm(promptPrefix: nil)
        } else {
            LanguageModelSession().prewarm(promptPrefix: nil)
        }
    }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        AsyncThrowingStream { continuation in
            let scope = ToolRunScope()
            let pcc = pcc
            let task = Task {
                do {
                    let onCloud = descriptor.id == ApplePCCLogic.modelID
                    if onCloud {
                        if let reason = ApplePCCLogic.reason(await pcc.status()) {
                            throw AppleFoundationEngine.Failure.unavailable(reason)
                        }
                    } else if let note = AppleFoundationEngine.unavailabilityNote() {
                        throw AppleFoundationEngine.Failure.unavailable(note)
                    }
                    let conversation: ApplePrompt.Conversation
                    do {
                        conversation = try ApplePrompt.split(request.prompt)
                    } catch {
                        throw AppleFoundationEngine.Failure.emptyPrompt
                    }
                    var route = AppleToolRoute()
                    var offered: [any Tool] = []
                    if request.executor != nil { offered = AppleDynamicTool.make(specs: request.tools, route: route) }
                    let instructions = AppleToolGuidance.instructions(base: conversation.instructions, offeringTools: !offered.isEmpty)
                    let session: LanguageModelSession
                    var prompt = conversation.transcript
                    var key: AppleSessionKey?
                    if onCloud {
                        session = try AppleFoundationEngine.cloudSession(tools: offered, instructions: instructions)
                    } else {
                        key = request.sessionID.map {
                            AppleSessionKey(sessionID: $0, instructions: instructions, tools: request.executor == nil ? [] : request.tools)
                        }
                        if let kept = await sessions.take(key: key, next: conversation) {
                            // The session has read the chat up to here: it gets the question alone, and its tools now
                            // call this turn's host.
                            session = kept.session
                            route = kept.route
                            prompt = conversation.question
                        } else {
                            session = instructions.map { LanguageModelSession(tools: offered, instructions: $0) }
                                ?? LanguageModelSession(tools: offered)
                        }
                    }
                    if let host = request.executor {
                        route.bind(host: host, scope: scope, emit: { delta in _ = continuation.yield(delta) })
                    }
                    let options = GenerationOptions(
                        sampling: .random(probabilityThreshold: request.settings.topP),
                        temperature: request.settings.temperature,
                        maximumResponseTokens: request.settings.maxTokens
                    )
                    var tracker = SnapshotDeltaTracker()
                    var seenCalls = 0
                    var answer = ""
                    var written = ""
                    for try await snapshot in session.streamResponse(to: prompt, options: options) {
                        try Task.checkCancellation()
                        written = snapshot.content
                        let finished = scope.finishedCalls
                        if finished != seenCalls {
                            seenCalls = finished
                            tracker.markToolBoundary()
                        }
                        if let delta = tracker.delta(for: snapshot.content) {
                            answer += delta
                            continuation.yield(.text(delta))
                        }
                    }
                    // Kept before the stream finishes, so the next turn finds it. A failed turn threw before this line, and a stopped
                    // one gets no ledger. Either way the session was taken out of the slot at the start, so it is gone.
                    if let key {
                        // The tracker drops text the model rewrote, so the app may hold less than the session wrote: not kept then.
                        let stored = answer.trimmingCharacters(in: .whitespacesAndNewlines) == written.trimmingCharacters(in: .whitespacesAndNewlines)
                        let ledger = AppleSessionLedger(
                            key: key, after: conversation, answer: answer, completed: stored && !Task.isCancelled,
                            toolCalls: scope.finishedCalls)
                        await sessions.keep(AppleKeptSession(session: session, route: route), ledger: ledger)
                    }
                    continuation.yield(.finish(reason: "stop"))
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: AppleFoundationEngine.userFacing(error))
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
                scope.cancelAll()
            }
        }
    }
}
