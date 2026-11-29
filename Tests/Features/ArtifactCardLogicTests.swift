import Foundation
import Testing
@testable import AnyRouter

/// A reply shows each artifact it saved as one card after its answer, and the call that saved it leaves the tool line.
struct ArtifactCardLogicTests {
    private func step(_ id: String, _ name: String, _ text: String?, error: Bool = false) -> ToolStep {
        ToolStep(call: ToolCall(id: id, name: name, argumentsJSON: "{}"),
                 result: text.map { ToolResult(callID: id, name: name, text: $0, isError: error) })
    }

    private func saved(_ id: UUID, revision: Int = 1) -> String {
        ArtifactToolLogic.reply(id: id, title: "Chart", kind: .page, files: 1, revision: revision)
    }

    @Test func aFinishedCreateOrUpdateNamesItsArtifact() {
        let id = UUID()
        #expect(ArtifactCardLogic.artifactID(of: step("a", "create_artifact", saved(id))) == id)
        #expect(ArtifactCardLogic.artifactID(of: step("b", "update_artifact", saved(id, revision: 2))) == id)
    }

    @Test func anotherToolARunningCallOrAFailureNamesNone() {
        let id = UUID()
        #expect(ArtifactCardLogic.artifactID(of: step("a", "notes", saved(id))) == nil)
        #expect(ArtifactCardLogic.artifactID(of: step("b", "create_artifact", nil)) == nil)
        #expect(ArtifactCardLogic.artifactID(of: step("c", "create_artifact", "Give the artifact a title.", error: true)) == nil)
        #expect(ArtifactCardLogic.artifactID(of: step("d", "create_artifact", "Saved.")) == nil)
        #expect(ArtifactCardLogic.artifactID(of: step("e", "create_artifact", "Artifact not-an-id made")) == nil)
    }

    @Test func aReplyThatMadeAndChangedOneArtifactShowsOneCardAfterItsAnswer() {
        let page = UUID(), notes = UUID()
        let search = step("s", "web_search", "found")
        let failed = step("f", "create_artifact", "Give the artifact a title.", error: true)
        let steps = [search, step("c1", "create_artifact", saved(page)), failed,
                     step("c2", "create_artifact", saved(notes)), step("u1", "update_artifact", saved(page, revision: 2))]
        let parts = ReplyParts.make(reasoning: nil, steps: steps, content: "Done.", isStreaming: false)
        #expect(parts.map(\.id) == ["tools", "text", "artifact-\(page)", "artifact-\(notes)"])
        #expect(parts.first == .toolStep([search, failed]), "a failed save stays on the tool line, where it shows the failure")
    }

    @Test func everyKindHasASymbol() {
        for kind in ArtifactKind.allCases { #expect(!ArtifactCardLogic.symbol(for: kind).isEmpty) }
        #expect(ArtifactCardLogic.symbol(for: .page) == "globe" && ArtifactCardLogic.symbol(for: .code) == "chevron.left.forwardslash.chevron.right")
        let symbols = [ArtifactKind.markdown, .slides, .image, .diagram, .sheet, .whiteboard, .design, .motion].map(ArtifactCardLogic.symbol(for:))
        #expect(symbols == ["doc.text", "rectangle.on.rectangle", "photo", "flowchart", "tablecells",
                            "rectangle.and.pencil.and.ellipsis", "square.on.square", "film"])
    }
}
