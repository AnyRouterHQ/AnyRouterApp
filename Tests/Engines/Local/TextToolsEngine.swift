import Foundation
@testable import AnyRouter

/// A test engine that only writes text, given the tool text of the on-device models: `LocalToolText` around each model of
/// `base`, the way `LlamaChatModel` and `MLXChatModel` use it. The real models cannot generate in a unit test, so `base`
/// plays their text and sees the request they would generate from.
struct TextToolsEngine: ModelProvider {
    let base: any ModelProvider
    let isEnabled: @Sendable () -> Bool
    let makeID: @Sendable () -> String

    init(wrapping base: any ModelProvider, isEnabled: @escaping @Sendable () -> Bool, makeID: @escaping @Sendable () -> String = { UUID().uuidString }) {
        self.base = base
        self.isEnabled = isEnabled
        self.makeID = makeID
    }

    var source: ModelSource { base.source }

    func availableModels() async throws -> [ModelDescriptor] {
        LocalToolText.listed(try await base.availableModels(), enabled: isEnabled())
    }

    func model(for descriptor: ModelDescriptor) -> any ChatModel {
        TextToolsModel(base: base.model(for: descriptor), text: LocalToolText(descriptor: descriptor, isEnabled: isEnabled, makeID: makeID))
    }
}

struct TextToolsModel: ChatModel {
    let base: any ChatModel
    let text: LocalToolText

    var descriptor: ModelDescriptor { text.descriptor }
    var traits: ModelTraits { text.traits }

    func countTokens(_ request: ModelRequest) -> Int { text.countTokens(request) }

    func stream(_ request: ModelRequest) -> AsyncThrowingStream<ModelPart, Error> {
        let base = self.base
        return text.stream(request) { base.stream($0) }
    }
}
