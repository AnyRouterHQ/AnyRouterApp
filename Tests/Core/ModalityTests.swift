import Foundation
import Testing
@testable import AnyRouter

/// Input and output types on `ModelDescriptor`. The cached cloud list is `[ModelDescriptor]` JSON, so lists written
/// before these fields existed must still read.
struct ModalityTests {
    @Test func everyModalityDecodesAndAnUnknownOneIsKept() throws {
        let json = #"["text","image","audio","video","file","hologram"]"#
        let decoded = try JSONDecoder().decode([Modality].self, from: Data(json.utf8))
        #expect(decoded == [.text, .image, .audio, .video, .file, Modality(rawValue: "hologram")])
    }

    @Test func aDescriptorCachedByAnOlderBuildStillDecodes() throws {
        let old = #"{"id":"anyrouter/openai/gpt","source":"anyrouter","displayName":"GPT","capabilities":["chat"],"isInstalled":true}"#
        let model = try JSONDecoder().decode(ModelDescriptor.self, from: Data(old.utf8))
        #expect(model.id == "anyrouter/openai/gpt")
        #expect(model.inputModalities == nil && model.outputModalities == nil)
    }

    @Test func modalitiesRoundTripThroughJSON() throws {
        var model = testModel(id: "anyrouter/example/omni-1", source: .anyrouter)
        model.inputModalities = [.text, .image, Modality(rawValue: "hologram")]
        model.outputModalities = [.text]
        let back = try JSONDecoder().decode(ModelDescriptor.self, from: JSONEncoder().encode(model))
        #expect(back == model)
    }
}
