import FoundationModels
import XCTest

@testable import AnyRouter

/// Agent v2 K1a: Apple's generation schema reads the subset of a tool's JSONSchema; ToolSchemaNode is gone.
final class ToolSchemaTests: XCTestCase {
    private func props(_ json: String) -> [JSONSchema.Property] { JSONSchema(parsing: json).argumentProperties }

    func testPrimitivesRequiredFirstThenAlphabeticalWithDescriptions() {
        let list = props(#"""
            {"type":"object","required":["query"],"properties":{
              "zeta":{"type":"boolean","description":"flag"},
              "limit":{"type":"integer"},
              "ratio":{"type":"number"},
              "query":{"type":"string","description":"what to find"}}}
            """#)
        XCTAssertEqual(list.map(\.name), ["query", "limit", "ratio", "zeta"])
        XCTAssertEqual(list.map(\.isRequired), [true, false, false, false])
        XCTAssertEqual(list.map { $0.schema.shape() }, [.string, .integer, .number, .boolean])
        XCTAssertEqual(list[0].schema.description, "what to find")
        XCTAssertEqual(list[3].schema.description, "flag")
        XCTAssertNil(list[1].schema.description)
    }

    func testEnumArrayAndNestedObject() {
        let list = Dictionary(uniqueKeysWithValues: props(#"""
            {"type":"object","properties":{
              "mode":{"enum":["a","b","a"]},
              "tags":{"type":"array","items":{"type":"string"}},
              "loose":{"type":"array"},
              "where":{"type":"object","required":["city"],"properties":{"city":{"type":"string"}}}}}
            """#).map { ($0.name, $0.schema) })
        XCTAssertEqual(list["mode"]?.shape(), .choice(["a", "b"]))
        XCTAssertEqual(list["tags"]?.shape(), .array(JSONSchema(.object(["type": .string("string")]))))
        XCTAssertEqual(list["loose"]?.shape(), .array(JSONSchema(.object([:]))))
        guard case .object(let inner)? = list["where"]?.shape() else { return XCTFail("no nested object") }
        XCTAssertEqual(inner.map(\.name), ["city"])
        XCTAssertEqual(inner.map(\.isRequired), [true])
    }

    func testUnsupportedKeywordsDegradeToString() {
        let list = Dictionary(uniqueKeysWithValues: props(#"""
            {"properties":{
              "a":{"anyOf":[{"type":"string"},{"type":"number"}]},
              "b":{"type":["integer","null"]},
              "c":{"enum":[1,2]},
              "d":{"enum":[]},
              "e":{"$ref":"#/defs/x"},
              "f":"not a schema",
              "g":{"type":["null"]},
              "":{"type":"string"}}}
            """#).map { ($0.name, $0.schema.shape()) })
        XCTAssertEqual(list["a"], .string)
        XCTAssertEqual(list["b"], .integer)
        XCTAssertEqual(list["c"], .string)
        XCTAssertEqual(list["d"], .string)
        XCTAssertEqual(list["e"], .string)
        XCTAssertEqual(list["f"], .string)
        XCTAssertEqual(list["g"], .string)
        XCTAssertEqual(list.count, 7)
    }

    func testBadInputGivesEmptyObject() {
        for json in ["", "not json", "[]", #"{"type":"string","description":"x"}"#] {
            XCTAssertEqual(props(json), [], json)
        }
        XCTAssertEqual(JSONSchema(parsing: #"{"type":"string","description":"x"}"#).description, "x")
    }

    func testDeepNestingBecomesString() {
        var json = #"{"type":"string"}"#
        for _ in 0..<8 { json = "{\"type\":\"object\",\"properties\":{\"n\":" + json + "}}" }
        var schema = JSONSchema(parsing: json)
        var depth = 0
        while case .object(let list) = schema.shape(atDepth: depth), let next = list.first {
            schema = next.schema
            depth += 1
        }
        XCTAssertEqual(depth, JSONSchema.maxDepth + 1)
        XCTAssertEqual(schema.shape(atDepth: depth), .string)
    }

    func testFoundationModelsSchemaBuilds() throws {
        let schema = JSONSchema(parsing: #"""
            {"type":"object","required":["q"],"properties":{
              "q":{"type":"string","description":"query"},
              "mode":{"enum":["fast","slow"]},
              "ids":{"type":"array","items":{"type":"integer"}},
              "where":{"type":"object","properties":{"lat":{"type":"number"},"on":{"type":"boolean"}}}}}
            """#)
        _ = try schema.generationSchema(name: "search")
        _ = try JSONSchema(parsing: "{}").generationSchema(name: "empty")
    }
}

final class AppleToolRunTests: XCTestCase {
    private struct FakeHost: ToolHost {
        var specs: [ToolSpec] = []
        var reply: @Sendable (ToolCall) async -> ToolResult
        func execute(_ call: ToolCall) async -> ToolResult { await reply(call) }
    }

    func testCallIsEmittedBeforeResultAndTextGoesBackToTheModel() async {
        let seen = LockedBox<[ModelPart]>([])
        let host = FakeHost { call in
            ToolResult(callID: call.id, name: call.name, text: "sunny", isError: false)
        }
        let scope = ToolRunScope()
        let text = await scope.run(
            name: "weather", argumentsJSON: #"{"city":"Hue"}"#, host: host,
            emit: { delta in seen.value += [delta] }, makeID: { "id-1" })
        XCTAssertEqual(text, "sunny")
        XCTAssertEqual(seen.value, [
            .toolCall(ToolCall(id: "id-1", name: "weather", argumentsJSON: #"{"city":"Hue"}"#)),
            .toolResult(ToolResult(callID: "id-1", name: "weather", text: "sunny", isError: false)),
        ])
        XCTAssertEqual(scope.finishedCalls, 1)
    }

    func testErrorsAreMarkedAndTheResultIsNotCutAgain() {
        let failed = ToolResult(callID: "1", name: "t", text: "denied", isError: true)
        XCTAssertEqual(ToolRunScope.modelText(for: failed), "Error: denied")
        let long = ToolResult(callID: "1", name: "t", text: String(repeating: "x", count: 7000), isError: false)
        // The cap is ToolProfile's, applied by the host; the engine adds none of its own.
        XCTAssertEqual(ToolRunScope.modelText(for: long), long.text)
    }

    /// A kept session's tools are made once. Each turn points them at its own host and stream, or a tool called on turn 2
    /// would run on turn 1's host and report to a stream that has ended.
    func testARouteFollowsTheTurnItWasLastBoundTo() async {
        let first = LockedBox<[ModelPart]>([])
        let second = LockedBox<[ModelPart]>([])
        let route = AppleToolRoute()
        route.bind(host: FakeHost { call in ToolResult(callID: call.id, name: call.name, text: "one", isError: false) },
                   scope: ToolRunScope(), emit: { first.value += [$0] })
        let firstText = await route.run(name: "t", argumentsJSON: "{}")
        route.bind(host: FakeHost { call in ToolResult(callID: call.id, name: call.name, text: "two", isError: false) },
                   scope: ToolRunScope(), emit: { second.value += [$0] })
        let secondText = await route.run(name: "t", argumentsJSON: "{}")
        XCTAssertEqual([firstText, secondText], ["one", "two"])
        XCTAssertEqual(first.value.count, 2, "turn 1 saw only its own call and result")
        XCTAssertEqual(second.value.count, 2, "turn 2 saw only its own call and result")
    }

    func testAnUnboundRouteAnswersWithAnError() async {
        let text = await AppleToolRoute().run(name: "t", argumentsJSON: "{}")
        XCTAssertTrue(text.hasPrefix("Error:"))
    }

    func testFreshIDsByDefault() async {
        let ids = LockedBox<[String]>([])
        let host = FakeHost { call in
            ids.value += [call.id]
            return ToolResult(callID: call.id, name: call.name, text: "", isError: false)
        }
        let scope = ToolRunScope()
        _ = await scope.run(name: "t", argumentsJSON: "{}", host: host, emit: { _ in })
        _ = await scope.run(name: "t", argumentsJSON: "{}", host: host, emit: { _ in })
        XCTAssertEqual(Set(ids.value).count, 2)
    }

    func testCancelAllStopsARunningCall() async {
        let started = LockedBox(false)
        let host = FakeHost { call in
            started.value = true
            do { try await Task.sleep(for: .seconds(60)) } catch {
                return ToolResult(callID: call.id, name: call.name, text: "cancelled", isError: true)
            }
            return ToolResult(callID: call.id, name: call.name, text: "late", isError: false)
        }
        let scope = ToolRunScope()
        let run = Task { await scope.run(name: "slow", argumentsJSON: "{}", host: host, emit: { _ in }) }
        for _ in 0..<2000 where !started.value { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(started.value)
        scope.cancelAll()
        let text = await run.value
        XCTAssertEqual(text, "Error: cancelled")
    }

    func testCallsAfterCancelAllSeeACancelledTask() async {
        let sawCancel = LockedBox(false)
        let host = FakeHost { call in
            sawCancel.value = Task.isCancelled
            return ToolResult(callID: call.id, name: call.name, text: "x", isError: Task.isCancelled)
        }
        let scope = ToolRunScope()
        scope.cancelAll()
        _ = await scope.run(name: "t", argumentsJSON: "{}", host: host, emit: { _ in })
        XCTAssertTrue(sawCancel.value)
    }

    func testCancellingTheCallerCancelsTheHostCall() async {
        let started = LockedBox(false)
        let host = FakeHost { call in
            started.value = true
            do { try await Task.sleep(for: .seconds(60)) } catch {
                return ToolResult(callID: call.id, name: call.name, text: "stopped", isError: true)
            }
            return ToolResult(callID: call.id, name: call.name, text: "late", isError: false)
        }
        let scope = ToolRunScope()
        let run = Task { await scope.run(name: "slow", argumentsJSON: "{}", host: host, emit: { _ in }) }
        for _ in 0..<2000 where !started.value { try? await Task.sleep(for: .milliseconds(5)) }
        run.cancel()
        let text = await run.value
        XCTAssertEqual(text, "Error: stopped")
    }

    func testTheEngineOffersEveryToolTheProfileLeftIn() async throws {
        let specs = (0..<12).map {
            ToolSpec(name: "t\($0)", title: nil, description: "tool \($0)",
                     schema: #"{"type":"object","properties":{"q":{"type":"string"}}}"#, isReadOnly: true)
        }
        let host = FakeHost(specs: specs) { call in
            ToolResult(callID: call.id, name: call.name, text: "ok:" + call.argumentsJSON, isError: false)
        }
        let seen = LockedBox<[ModelPart]>([])
        let quiet = AppleToolRoute()
        quiet.bind(host: host, scope: ToolRunScope(), emit: { _ in })
        XCTAssertEqual(AppleDynamicTool.make(specs: specs, route: quiet).count, 12)
        let shaped = ToolProfile.apple.shaped(specs)
        let route = AppleToolRoute()
        route.bind(host: host, scope: ToolRunScope(), emit: { seen.value += [$0] })
        let tools = AppleDynamicTool.make(specs: shaped, route: route)
        XCTAssertEqual(tools.map(\.name), (0..<4).map { "t\($0)" })
        XCTAssertEqual(tools[0].description, "tool 0")
        let text = await tools[0].invoke(#"{"q":"a"}"#)
        XCTAssertEqual(text, #"ok:{"q":"a"}"#)
        XCTAssertEqual(seen.value.count, 2)
    }
}

final class AppleToolStreamTests: XCTestCase {
    /// Replays how the stream loop uses the tracker around a tool call.
    private func replay(_ steps: [String?]) -> String {
        var tracker = SnapshotDeltaTracker()
        var out = ""
        for step in steps {
            if let snapshot = step {
                if let delta = tracker.delta(for: snapshot) { out += delta }
            } else {
                tracker.markToolBoundary()
            }
        }
        return out
    }

    func testRestartedSnapshotAfterToolCallIsAppendedWholeAfterABlankLine() {
        let out = replay(["Let me check.", nil, "", "It is", "It is sunny."])
        XCTAssertEqual(out, "Let me check.\n\nIt is sunny.")
    }

    func testCumulativeSnapshotAfterToolCallAddsNoSeparatorAndNoDuplicate() {
        let out = replay(["Checking", nil, "Checking... done"])
        XCTAssertEqual(out, "Checking... done")
    }

    func testToolCallBeforeAnyTextChangesNothing() {
        XCTAssertEqual(replay([nil, "", "Answer"]), "Answer")
    }

    func testBoundaryWithShorterRestartStillKeepsEveryNewCharacter() {
        // Without the boundary the tracker would hold back the first characters of "Ok".
        XCTAssertEqual(replay(["A long first part.", nil, "Ok"]), "A long first part.\n\nOk")
    }

    func testCapabilitiesAdvertiseToolsOnlyWhenTheModelIsReady() {
        XCTAssertEqual(AppleFoundationEngine.capabilities(available: true), [.chat, .tools])
        XCTAssertEqual(AppleFoundationEngine.capabilities(available: false), [.chat])
    }
}
