import Foundation
import Testing
@testable import AnyRouter

struct ContractTests {
    @Test func modelDescriptorRoundTripsThroughJSON() throws {
        let m = ModelDescriptor(id: "mlx/org/repo", source: .mlx, displayName: "Repo", contextLength: 4096,
                                capabilities: ["chat", "tools"], sizeBytes: 123, isInstalled: false, summary: "Tiny")
        let back = try JSONDecoder().decode(ModelDescriptor.self, from: JSONEncoder().encode(m))
        #expect(back == m)
    }

    @Test func modelDescriptorsSavedWithoutASummaryStillDecode() throws {
        let old = """
            {"id":"a","source":"apple","displayName":"A","capabilities":["chat"],"isInstalled":true}
            """
        let m = try JSONDecoder().decode(ModelDescriptor.self, from: Data(old.utf8))
        #expect(m.summary == nil)
    }

    @Test func generationParamsDefaultsMatchContract() {
        let p = GenerationParams()
        #expect(p.temperature == 0.7)
        #expect(p.topP == 0.95)
        #expect(p.maxTokens == nil)
        #expect(p.systemPrompt == nil)
    }

    /// Agent v2 K1b: a message is parts. Text and files keep the order a person wrote them, and editing the text (a
    /// recall block, a photo's markers) never moves the files or the calls around it.
    @Test func aMessageIsPartsAndItsTextCanBeEditedInPlace() throws {
        let file = ChatAttachment(
            id: UUID(), kind: .image, filename: "a.jpg", utType: "public.jpeg", byteCount: 1, relativePath: "a.jpg")
        var message = ModelMessage(role: .user, content: "Hi", attachments: [file])
        #expect(message.parts == [.text("Hi"), .attachment(file)])
        #expect(message.content == "Hi" && message.attachments == [file])
        message.content = "Hello"
        #expect(message.parts == [.text("Hello"), .attachment(file)])
        message.content = ""
        #expect(message.parts == [.attachment(file)] && message.content.isEmpty)
        message.content = "Back"
        #expect(message.parts == [.text("Back"), .attachment(file)], "no text part: the text goes first")

        let call = ToolCall(id: "c1", name: "web_search", argumentsJSON: "{}")
        var asked = ModelMessage(role: .assistant, parts: [.toolCall(call), .text("Let me look. "), .text("Then answer.")])
        #expect(asked.content == "Let me look. Then answer." && asked.attachments.isEmpty)
        asked.content = "Looking."
        #expect(asked.parts == [.toolCall(call), .text("Looking.")])
        #expect(ModelMessage(role: .user, content: "").parts.isEmpty)
        #expect(try JSONDecoder().decode(ModelMessage.self, from: JSONEncoder().encode(asked)) == asked)
    }

    /// Agent v2 U5b: a reply sent with its run costs its calls and results too, so token counts include them.
    @Test func aModelReadsEveryCallAndResultOfAMessage() {
        #expect(ModelMessage(role: .user, content: "Hi").readTexts == ["Hi"])
        let call = ToolCall(id: "c1", name: "web_search", argumentsJSON: #"{"q":"x"}"#)
        let result = ToolResult(callID: "c1", name: "web_search", text: "found", isError: false)
        let reply = ModelMessage(
            role: .assistant, parts: [.text("Looking. "), .toolCall(call), .toolResult(result), .attachment(sampleAttachment()), .text("Done.")])
        #expect(reply.readTexts == ["Looking. Done.", #"{"q":"x"}"#, "found"])
    }

    @Test func roleRawValuesAreStableBecauseTheyArePersisted() {
        #expect(ModelMessage.Role.allCases_rawValues == ["system", "user", "assistant"])
        #expect(ModelSource.anyrouter.rawValue == "anyrouter")
    }
}

private extension ModelMessage.Role {
    static var allCases_rawValues: [String] { [Self.system, .user, .assistant].map(\.rawValue) }
}
