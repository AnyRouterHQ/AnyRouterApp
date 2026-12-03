import Foundation
import Testing
@testable import AnyRouter

/// Catalog entries copied from the live `GET /api/v1/models`, trimmed to the fields we read.
enum CatalogSample {
    static let decision = #"{"id":"anyrouter/decision","name":"AnyRouter Decision","category":"text","context_length":393216,"capabilities":["systemone"],"supported_parameters":["state","model","questions","service_tier","max_len"],"architecture":{"modality":"text->text","input_modalities":["text"],"output_modalities":["text"]}}"#
    static let visionDecision = #"{"id":"google/gemini-decision-1","name":"Gemini Decision 1","category":"text","capabilities":["systemone"],"architecture":{"modality":"text->text","input_modalities":["text","image","audio"],"output_modalities":["text"]}}"#
    static let chat = #"{"id":"anyrouter/byok","name":"AnyRouter BYOK","category":"text","context_length":2000000,"capabilities":["chat","streaming","coding","function-calling","vision"],"supported_parameters":["max_tokens","temperature","stop","tools","tool_choice","top_p"],"architecture":{"modality":"text->text","input_modalities":["text"],"output_modalities":["text"]}}"#
    static let multimodal = #"{"id":"agents-a1/agents-a1-free","name":"Agents A1","category":"multimodal","context_length":262144,"capabilities":["chat","streaming","agentic","coding","vision"],"supported_parameters":["max_tokens","temperature","top_p","stop","stream"],"architecture":{"modality":"text+image->text","input_modalities":["text","image"],"output_modalities":["text"]}}"#
    static let embedding = #"{"id":"aiteamvn/vietnamese-embedding","name":"Vietnamese Embedding","category":"embedding","context_length":8000,"capabilities":["embedding"],"supported_parameters":["input","model","encoding_format"],"architecture":{"modality":"text->embedding","input_modalities":["text"],"output_modalities":["embeddings"]}}"#
    static let rerank = #"{"id":"cohere/rerank-multilingual-v3.0","name":"Rerank Multilingual 3.0","category":"rerank","context_length":4096,"capabilities":["rerank"],"supported_parameters":["max_tokens","temperature","top_p","stop","stream"],"architecture":{"modality":"text->text","input_modalities":["text"],"output_modalities":["scores"]}}"#

    // Shape inferred, replace with a live sample: the public catalog lists no image or audio output model yet.
    static let image = #"{"id":"example/image-1","name":"Image 1","category":"image","architecture":{"modality":"text->image","input_modalities":["text"],"output_modalities":["image"]}}"#
    // Shape inferred, replace with a live sample.
    static let speech = #"{"id":"example/speech-1","name":"Speech 1","category":"audio","architecture":{"modality":"text->audio","input_modalities":["text"],"output_modalities":["audio"]}}"#
    // Shape inferred, replace with a live sample.
    static let transcription = #"{"id":"example/transcribe-1","name":"Transcribe 1","category":"audio","architecture":{"modality":"audio->text","input_modalities":["audio"],"output_modalities":["text"]}}"#
    static let omniChat = #"{"id":"example/omni-1","name":"Omni 1","category":"multimodal","capabilities":["chat","vision"],"architecture":{"modality":"text+image+audio->text","input_modalities":["text","image","video","file","audio"],"output_modalities":["text"]}}"#
    // Shape inferred, replace with a live sample.
    static let unknown = #"{"id":"example/video-1","name":"Video 1","category":"video","architecture":{"modality":"text->video","input_modalities":["text"],"output_modalities":["video"]}}"#

    static func list(_ items: String...) -> Data { Data(#"{"object":"list","data":[\#(items.joined(separator: ","))]}"#.utf8) }
}

struct ModelKindTests {
    private func kind(_ json: String) throws -> ModelKind {
        try JSONDecoder().decode(ModelsResponse.Item.self, from: Data(json.utf8)).kind
    }

    @Test func realSamplesClassifyByKind() throws {
        #expect(try kind(CatalogSample.decision) == .decision)
        #expect(try kind(CatalogSample.chat) == .chat)
        #expect(try kind(CatalogSample.multimodal) == .chat)
        #expect(try kind(CatalogSample.embedding) == .embedding)
        #expect(try kind(CatalogSample.rerank) == .rerank)
    }

    @Test func aDecisionModelIsNotMistakenForChatBecauseItsCategoryIsText() {
        // Same category and output type as a chat model: only the capability or parameter tells them apart.
        #expect(ModelKind.classify(category: "text", inputModalities: ["text"], outputModalities: ["text"], capabilities: ["systemone"], supportedParameters: []) == .decision)
        #expect(ModelKind.classify(category: "text", inputModalities: ["text"], outputModalities: ["text"], capabilities: [], supportedParameters: ["state", "questions"]) == .decision)
        #expect(ModelKind.classify(category: "text", inputModalities: ["text"], outputModalities: ["text"], capabilities: ["chat"], supportedParameters: ["tools"]) == .chat)
    }

    @Test func embeddingAndRerankAreFoundByCategoryOrByOutputType() {
        #expect(ModelKind.classify(category: "embedding", inputModalities: [], outputModalities: [], capabilities: [], supportedParameters: []) == .embedding)
        #expect(ModelKind.classify(category: nil, inputModalities: [], outputModalities: ["embeddings"], capabilities: [], supportedParameters: []) == .embedding)
        #expect(ModelKind.classify(category: "rerank", inputModalities: [], outputModalities: [], capabilities: [], supportedParameters: []) == .rerank)
        #expect(ModelKind.classify(category: nil, inputModalities: [], outputModalities: ["scores"], capabilities: [], supportedParameters: []) == .rerank)
    }

    @Test func imageSpeechTranscriptionAndUnknownOutputAreNotChat() throws {
        #expect(try kind(CatalogSample.image) == .image)
        #expect(try kind(CatalogSample.speech) == .speech)
        #expect(try kind(CatalogSample.transcription) == .transcription)
        #expect(try kind(CatalogSample.unknown) == .other)
        // Audio and images in, text out, not in the audio category: a chat model, never a transcription model.
        #expect(try kind(CatalogSample.omniChat) == .chat)
    }

    @Test func outputTypeDecidesBeforeCategory() {
        // A text model that also draws images is an image model, so the chat never sends it a chat request.
        #expect(ModelKind.classify(category: "text", inputModalities: ["text"], outputModalities: ["text", "image"], capabilities: [], supportedParameters: []) == .image)
        #expect(ModelKind.classify(category: nil, inputModalities: ["text"], outputModalities: ["audio"], capabilities: [], supportedParameters: []) == .speech)
        #expect(ModelKind.classify(category: "image", inputModalities: [], outputModalities: [], capabilities: [], supportedParameters: []) == .image)
        #expect(ModelKind.classify(category: "audio", inputModalities: ["text"], outputModalities: [], capabilities: [], supportedParameters: []) == .speech)
        #expect(ModelKind.classify(category: "audio", inputModalities: ["audio"], outputModalities: ["text"], capabilities: [], supportedParameters: []) == .transcription)
    }

    @Test func noOutputTypeIsChatOnlyForTextCategories() {
        #expect(ModelKind.classify(category: "text", inputModalities: [], outputModalities: [], capabilities: [], supportedParameters: []) == .chat)
        #expect(ModelKind.classify(category: "multimodal", inputModalities: [], outputModalities: [], capabilities: [], supportedParameters: []) == .chat)
        #expect(ModelKind.classify(category: "video", inputModalities: [], outputModalities: [], capabilities: [], supportedParameters: []) == .other)
    }

    @Test func decisionRulesWinOverImageOutput() {
        #expect(ModelKind.classify(category: "image", inputModalities: ["text"], outputModalities: ["image"], capabilities: ["systemone"], supportedParameters: []) == .decision)
    }

    @Test func theChatListLeavesOutImageSpeechTranscriptionAndUnknownModels() throws {
        let data = CatalogSample.list(
            CatalogSample.image, CatalogSample.chat, CatalogSample.speech, CatalogSample.transcription,
            CatalogSample.omniChat, CatalogSample.unknown)
        let response = try JSONDecoder().decode(ModelsResponse.self, from: data)
        #expect(response.descriptors(usable: true).map(\.id) == ["anyrouter/anyrouter/byok", "anyrouter/example/omni-1"])
    }

    @Test func anEntryWithNoMetadataIsChat() throws {
        #expect(try kind(#"{"id":"x/y"}"#) == .chat)
    }

    @Test func decisionRulesWinOverEmbeddingOutput() {
        #expect(ModelKind.classify(category: "embedding", inputModalities: [], outputModalities: ["embeddings"], capabilities: ["systemone"], supportedParameters: []) == .decision)
    }

    @Test func theChatListHoldsOnlyChatModelsAndTheDecisionListOnlyDecisionModels() throws {
        let data = CatalogSample.list(
            CatalogSample.decision, CatalogSample.visionDecision, CatalogSample.chat, CatalogSample.multimodal,
            CatalogSample.embedding, CatalogSample.rerank, #"{"id":"x/unnamed-decision","capabilities":["systemone"]}"#)
        let response = try JSONDecoder().decode(ModelsResponse.self, from: data)
        #expect(response.descriptors(usable: true).map(\.id) == ["anyrouter/anyrouter/byok", "anyrouter/agents-a1/agents-a1-free"])
        let decisions = try #require(response.descriptorsByKind(usable: true)[.decision])
        #expect(decisions.map(\.wireID) == ["anyrouter/decision", "google/gemini-decision-1", "x/unnamed-decision"])
        #expect(decisions.map(\.displayName) == ["AnyRouter Decision", "Gemini Decision 1", "x/unnamed-decision"])
        // Only the model whose input takes images is offered when a photo is attached.
        #expect(decisions.map(\.capabilities) == [
            ModelCapabilities(["decision"]), ModelCapabilities(["decision", "vision"]), ModelCapabilities(["decision"]),
        ])
        #expect(decisions.allSatisfy { $0.source == .anyrouter && $0.cloud != nil && $0.isInstalled })
    }

    /// Signed out a decision model is listed, but no mini app may pick it.
    @Test func signedOutDecisionModelsAreListedButNotUsable() throws {
        let response = try JSONDecoder().decode(ModelsResponse.self, from: CatalogSample.list(CatalogSample.decision))
        #expect(response.descriptorsByKind(usable: false)[.decision]?.map(\.isInstalled) == [false])
    }

    /// One list per kind, each in catalog order; an entry no rule recognises is in none of them.
    @Test func everyKindGetsItsOwnListAndUnknownEntriesAreDropped() throws {
        let data = CatalogSample.list(
            CatalogSample.image, CatalogSample.chat, CatalogSample.decision, CatalogSample.speech, CatalogSample.embedding,
            CatalogSample.rerank, CatalogSample.transcription, CatalogSample.omniChat, CatalogSample.unknown)
        let lists = try JSONDecoder().decode(ModelsResponse.self, from: data).descriptorsByKind(usable: true)
        #expect(Set(lists.keys) == [.chat, .decision, .image, .speech, .transcription, .embedding, .rerank])
        #expect(lists[.chat]?.map(\.id) == ["anyrouter/anyrouter/byok", "anyrouter/example/omni-1"])
        #expect(lists[.decision]?.map(\.wireID) == ["anyrouter/decision"])
        #expect(lists[.image]?.map(\.wireID) == ["example/image-1"])
        #expect(lists[.image]?.first?.capabilities == ModelCapabilities(["image"]))
        #expect(lists[.transcription]?.first?.inputModalities == [.audio])
        #expect(lists[.speech]?.first?.outputModalities == [.audio])
        #expect(lists[.chat]?.last?.inputModalities == [.text, .image, .video, .file, .audio])
    }

    @Test func anEntryWithoutArchitectureHasUnknownModalities() throws {
        let response = try JSONDecoder().decode(ModelsResponse.self, from: CatalogSample.list(#"{"id":"x/y"}"#))
        let model = try #require(response.descriptors(usable: true).first)
        #expect(model.inputModalities == nil && model.outputModalities == nil)
    }

    @Test func aCatalogWithNoChatModelGivesAnEmptyChatList() throws {
        let response = try JSONDecoder().decode(ModelsResponse.self, from: CatalogSample.list(CatalogSample.decision))
        #expect(response.descriptors(usable: true).isEmpty)
    }
}

struct AnyRouterEngineKindTests {
    private func reply(_ data: Data) -> StubRegistry.Reply { StubRegistry.Reply(status: 200, body: data) }

    @Test func availableModelsSkipsDecisionEmbeddingAndRerankModels() async throws {
        let data = CatalogSample.list(CatalogSample.decision, CatalogSample.chat, CatalogSample.embedding, CatalogSample.rerank)
        let api = StubbedAPI { _ in reply(data) }
        let engine = AnyRouterEngine(tokens: FakeTokens("sk-ar-1"), config: api.config, session: api.session)
        #expect(try await engine.availableModels().map(\.id) == ["anyrouter/anyrouter/byok"])
    }

    /// Every kind comes from a single `GET /models`.
    @Test func modelsByKindMakesOneRequest() async throws {
        let data = CatalogSample.list(CatalogSample.chat, CatalogSample.decision, CatalogSample.image)
        let requests = CatalogRequestCount()
        let api = StubbedAPI { _ in
            requests.add()
            return reply(data)
        }
        let engine = AnyRouterEngine(tokens: FakeTokens(nil), config: api.config, session: api.session)
        let lists = try await engine.modelsByKind()
        #expect(requests.value == 1)
        #expect(lists[.chat]?.map(\.wireID) == ["anyrouter/byok"])
        #expect(lists[.decision]?.map(\.wireID) == ["anyrouter/decision"])
        #expect(lists[.image]?.map(\.wireID) == ["example/image-1"])
    }

    /// An image model never reaches `availableModels()`, so the chat picker never offers it.
    @Test func availableModelsSkipsImageModels() async throws {
        let data = CatalogSample.list(CatalogSample.image, CatalogSample.chat, CatalogSample.speech)
        let api = StubbedAPI { _ in reply(data) }
        let engine = AnyRouterEngine(tokens: FakeTokens(nil), config: api.config, session: api.session)
        #expect(try await engine.availableModels().map(\.id) == ["anyrouter/anyrouter/byok"])
    }
}

/// Counts the requests a stubbed API answers.
final class CatalogRequestCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func add() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}
