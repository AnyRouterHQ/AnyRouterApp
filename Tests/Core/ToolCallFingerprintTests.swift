import Foundation
import Testing
@testable import AnyRouter

/// Agent v2 U21: a call is known by its name and its arguments with sorted keys, so a model that writes the same call
/// with its keys or spacing in another order is caught repeating itself.
struct ToolCallFingerprintTests {
    private func call(_ name: String, _ arguments: String) -> ToolCall {
        ToolCall(id: UUID().uuidString, name: name, argumentsJSON: arguments)
    }

    @Test func keyOrderAndSpacingDoNotMatter() {
        let first = call("web_search", #"{"query":"Hue","filters":{"days":2,"lang":"vi"}}"#)
        let reordered = call("web_search", #"{ "filters": { "lang": "vi", "days": 2 }, "query": "Hue" }"#)
        #expect(first.fingerprint == reordered.fingerprint)
        #expect(first.fingerprint == #"web_search"# + "\n" + #"{"filters":{"days":2,"lang":"vi"},"query":"Hue"}"#)
    }

    @Test func otherValuesOrAnotherToolAreAnotherCall() {
        let first = call("web_search", #"{"query":"Hue"}"#)
        #expect(first.fingerprint != call("web_search", #"{"query":"Hoi An"}"#).fingerprint)
        #expect(first.fingerprint != call("fetch_url", #"{"query":"Hue"}"#).fingerprint)
    }

    @Test func argumentsThatAreNotJSONCountAsWritten() {
        #expect(call("calculator", "1 + 1").fingerprint == "calculator\n1 + 1")
        #expect(call("clock", "").fingerprint == "clock\n")
    }
}
