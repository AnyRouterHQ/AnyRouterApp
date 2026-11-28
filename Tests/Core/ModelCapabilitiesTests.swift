import Foundation
import Testing
@testable import AnyRouter

/// Agent v2 K1c: capabilities are typed for the app's own words, and every other tag survives a round trip, so a cached
/// model list reads the same after the change.
struct ModelCapabilitiesTests {
    @Test func theAppsOwnWordsAreTypedAndOtherTagsAreKept() throws {
        let parsed = ModelCapabilities(["chat", "tools", "function-calling", "systemone"])
        #expect(parsed.contains(.chat) && parsed.contains(.tools) && !parsed.contains(.vision))
        #expect(parsed.contains(tag: "systemone") && !parsed.contains(tag: "tools"))
        #expect(parsed.strings == ["chat", "function-calling", "systemone", "tools"])
        let json = try JSONEncoder().encode(parsed)
        #expect(String(decoding: json, as: UTF8.self) == #"["chat","function-calling","systemone","tools"]"#)
        #expect(try JSONDecoder().decode(ModelCapabilities.self, from: json) == parsed)
    }

    @Test func aLiteralAndTheEditsAreTyped() {
        var capabilities: ModelCapabilities = [.chat, .vision]
        capabilities.insert(.tools)
        capabilities.remove(.vision)
        #expect(capabilities == [.chat, .tools])
        #expect(capabilities.tags.isEmpty)
    }
}
