import Foundation
import Testing
@testable import AnyRouter

/// Agent v2 K1c: the model list the app cached before K1c must still read. ModelStore keeps the last cloud list as this
/// JSON so the picker fills at once on launch. Its capabilities hold the app's own words and the server's tags the app
/// does not use; an unknown tag must never fail the whole list.
struct StoredModelListFixtureTests {
    private let cached = #"""
    [{"id":"anyrouter/openai/gpt-5","source":"anyrouter","displayName":"GPT-5","contextLength":400000,
    "capabilities":["chat","tools","function-calling","vision","reasoning","systemone","mobile"],"isInstalled":true},
    {"id":"gguf/unsloth/Qwen3.5-4B-GGUF/q4.gguf","source":"gguf","displayName":"Qwen3.5 4B","contextLength":32768,
    "capabilities":["chat"],"sizeBytes":2700000000,"isInstalled":false,"summary":"Small and quick"}]
    """#

    @Test func aCachedModelListStillReadsWithEveryTag() throws {
        let models = try JSONDecoder().decode([ModelDescriptor].self, from: Data(cached.utf8))
        #expect(models.map(\.id) == ["anyrouter/openai/gpt-5", "gguf/unsloth/Qwen3.5-4B-GGUF/q4.gguf"])
        #expect(models[0].capabilities.contains(.tools) && models[0].capabilities.contains(.vision))
        #expect(models[0].capabilities.contains(.reasoning) && models[0].capabilities.contains(tag: "systemone"))
        #expect(models[1].capabilities == [.chat] && models[1].summary == "Small and quick")
        let again = try JSONDecoder().decode([ModelDescriptor].self, from: JSONEncoder().encode(models))
        #expect(again == models, "what this build writes, it reads")
    }
}
