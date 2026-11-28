import Foundation
import Testing
@testable import AnyRouter

/// One tool list per chat (agent v2 U7): the tools a provider caches first keep their places from message to message.
struct ToolSnapshotLogicTests {
    private func spec(_ name: String) -> ToolSpec {
        ToolSpec(name: name, title: nil, description: "d", schema: "{}", isReadOnly: true)
    }

    @Test func aToolThatJoinsLaterGoesAtTheEnd() {
        let first = ToolSnapshotLogic.extended([], with: ["calculator", "web_search"])
        #expect(first == ["calculator", "web_search"])
        #expect(ToolSnapshotLogic.extended(first, with: ["read_attachment", "calculator", "web_search", "ocr_image"])
                == ["calculator", "web_search", "read_attachment", "ocr_image"])
        #expect(ToolSnapshotLogic.extended(first, with: ["web_search"]) == first, "a tool that is not offered keeps its place")
    }

    @Test func theSpecsGoOutInTheSnapshotsOrder() {
        let specs = [spec("read_attachment"), spec("calculator"), spec("new"), spec("web_search")]
        let ordered = ToolSnapshotLogic.ordered(specs, by: ["calculator", "web_search", "read_attachment"])
        #expect(ordered.map(\.name) == ["calculator", "web_search", "read_attachment", "new"])
        #expect(ToolSnapshotLogic.ordered(specs, by: []).map(\.name) == specs.map(\.name))
        #expect(ToolSnapshotLogic.ordered(specs, by: ["web_search", "calculator", "web_search"]).map(\.name)
                == ["web_search", "calculator", "read_attachment", "new"], "a name listed twice keeps its first place")
    }
}
