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
        AppleChatModel(descriptor: descriptor, pcc: pcc)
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

/// One Apple model: the on-device one, or Private Cloud Compute's. The framework runs its own tool loop, with the
/// request's executor.
struct AppleChatModel: ChatModel {
    let descriptor: ModelDescriptor
    let pcc: any ApplePCCProbing

    var traits: ModelTraits { ModelTraits(runsTools: true) }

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
                    let built: ApplePrompt.Built
                    do {
                        built = try ApplePrompt.build(request.prompt)
                    } catch {
                        throw AppleFoundationEngine.Failure.emptyPrompt
                    }
                    var offered: [any Tool] = []
                    if let host = request.executor {
                        offered = AppleDynamicTool.make(
                            specs: request.tools, host: host, scope: scope,
                            emit: { delta in _ = continuation.yield(delta) })
                    }
                    let instructions = AppleToolGuidance.instructions(base: built.instructions, offeringTools: !offered.isEmpty)
                    let session: LanguageModelSession
                    if onCloud {
                        session = try AppleFoundationEngine.cloudSession(tools: offered, instructions: instructions)
                    } else {
                        session = instructions.map { LanguageModelSession(tools: offered, instructions: $0) }
                            ?? LanguageModelSession(tools: offered)
                    }
                    let options = GenerationOptions(
                        sampling: .random(probabilityThreshold: request.settings.topP),
                        temperature: request.settings.temperature,
                        maximumResponseTokens: request.settings.maxTokens
                    )
                    var tracker = SnapshotDeltaTracker()
                    var seenCalls = 0
                    for try await snapshot in session.streamResponse(to: built.prompt, options: options) {
                        try Task.checkCancellation()
                        let finished = scope.finishedCalls
                        if finished != seenCalls {
                            seenCalls = finished
                            tracker.markToolBoundary()
                        }
                        if let delta = tracker.delta(for: snapshot.content) {
                            continuation.yield(.text(delta))
                        }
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
