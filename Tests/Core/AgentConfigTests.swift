import Foundation
import Testing
@testable import AnyRouter

struct AgentConfigTests {
    @Test func aDocumentRoundTripsWithTheKeysThisVersionDoesNotKnow() {
        let document: [String: JSONValue] = [
            "version": .number(1), "goal": .string("Watch the news"), "instructions": .string("Be short"),
            "toolNames": .array([.string("web_search")]), "mcpConnectionIds": .array([.string("c1")]),
            "fallbackModelRef": .string("anyrouter/auto"), "maxRunsPerDay": .number(3), "maxToolRounds": .number(5),
            "sync": .bool(false), "voice": .object(["name": .string("Linh")]),
        ]
        let config = AgentConfig(document: document)
        #expect(config.goal == "Watch the news" && config.instructions == "Be short" && config.toolNames == ["web_search"])
        #expect(config.mcpConnectionIds == ["c1"] && config.fallbackModelRef == "anyrouter/auto")
        #expect(config.maxRunsPerDay == 3 && config.maxToolRounds == 5 && !config.sync)
        #expect(config.document == document)
    }

    @Test func anEmptyOrMistypedDocumentReadsAsTheDefaults() {
        #expect(AgentConfig(document: [:]) == AgentConfig())
        let mistyped = AgentConfig(document: ["goal": .number(1), "maxRunsPerDay": .string("many"), "toolNames": .null])
        #expect(mistyped == AgentConfig())
        let document = AgentConfig().document
        #expect(document["toolNames"] == .null && document["fallbackModelRef"] == .null, "null means the app's default tools")
        #expect(document["maxRunsPerDay"] == .number(24) && document["maxToolRounds"] == .number(8) && document["sync"] == .bool(true))
    }

    /// `Int(_:)` traps on a number that does not fit, and the document comes from a server.
    @Test func anAbsurdLimitIsCut() {
        let config = AgentConfig(document: ["maxRunsPerDay": .number(1e300), "maxToolRounds": .number(-4)])
        #expect(config.maxRunsPerDay == 1_000_000 && config.maxToolRounds == 0)
    }

    @Test func aNewerDocumentKeepsItsVersion() {
        var config = AgentConfig(document: ["version": .number(2), "goal": .string("old")])
        config.goal = "new"
        #expect(config.document["version"] == .number(2) && config.document["goal"] == .string("new"))
    }
}
