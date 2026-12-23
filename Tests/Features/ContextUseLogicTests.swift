import Foundation
import Testing
@testable import AnyRouter

@MainActor
struct ContextUseLogicTests {
    private func file(_ name: String, _ kind: ChatAttachment.Kind, text: String? = nil) -> ChatAttachment {
        ChatAttachment(id: UUID(), kind: kind, filename: name, utType: "public.data", byteCount: 1, relativePath: name, extractedText: text)
    }

    /// A reply that called one tool, as the next request replays it, and the step it was saved with.
    private func reply(
        _ tool: String, id: String = "c1", arguments: String = "{}", result: String, source: String? = "device"
    ) -> (message: ModelMessage, step: ToolStep) {
        let call = ToolCall(id: id, name: tool, argumentsJSON: arguments)
        let answer = ToolResult(callID: id, name: tool, text: result, isError: false)
        return (ModelMessage(role: .assistant, parts: [.toolCall(call), .toolResult(answer), .text("Done.")]),
                ToolStep(call: call, result: answer, sourceID: source))
    }

    private func share(_ part: ContextUse.Part, in use: ContextUse) -> ContextUse.Share? { use.shares.first { $0.part == part } }
    private func tokens(_ text: String) -> Int { TokenCountLogic.estimate(text) }

    @Test func aChatOfPlainTextHasOneShareAndNothingToTakeOut() {
        let use = ContextUseLogic.use(.init(
            messages: [ModelMessage(role: .user, content: "Hello there"), ModelMessage(role: .assistant, content: "Hi")]))
        #expect(use.shares == [
            ContextUse.Share(part: .messages, tokens: tokens("Hello there") + tokens("Hi") + 2 * PromptAssembler.perMessageTokens, count: 2),
        ])
        #expect(use.items.isEmpty)
        #expect(use.total == use.shares[0].tokens)
        #expect(use.fraction == nil, "the model did not say its window")
    }

    @Test func everyPartIsCountedAndTheySumToTheWhole() throws {
        let notes = file("notes.txt", .text, text: String(repeating: "word ", count: 40))
        let compaction = Compaction(lastMessageID: UUID(), summary: "They chose Lisbon.", droppedCount: 24, createdAt: Date())
        let spec = ToolSpec(name: "web_search", title: nil, description: "Searches the web", schema: "{}", sideEffect: .read)
        let use = ContextUseLogic.use(.init(
            messages: [ModelMessage(role: .user, content: "Read it", attachments: [notes])],
            compaction: compaction, rules: ["Be brief."], instructions: "Answer in French.",
            memory: "What you know about the user:\n- Lives in Porto\n- Likes trains", tools: [spec], window: 10_000))
        #expect(use.shares.map(\.part) == [.messages, .summary, .files, .tools, .memory, .instructions])
        #expect(use.shares.map(\.count) == [1, 24, 1, 1, 2, 1])
        #expect(share(.instructions, in: use)?.tokens == tokens("Be brief.") + tokens("Answer in French."))
        #expect(share(.summary, in: use)?.tokens == tokens(PromptAssembler.summaryNote("They chose Lisbon.")))
        #expect(share(.tools, in: use)?.tokens == tokens("web_search") + tokens("Searches the web") + tokens(spec.schema.json))
        #expect(use.total == use.shares.reduce(0) { $0 + $1.tokens })
        let fraction = try #require(use.fraction)
        #expect(fraction == Double(use.total) / 10_000)
    }

    @Test func whatAToolBroughtInIsAnItemAndTheAppsOwnAnswerIsPartOfTheMessages() throws {
        let page = reply("web_search", arguments: #"{"query":"trains"}"#, result: String(repeating: "page ", count: 60), source: nil)
        let sum = reply("calculator", id: "c2", arguments: #"{"expression":"2+2"}"#, result: "4")
        let unknown = reply("web_search", id: "c3", result: "no step was saved for this one")
        let use = ContextUseLogic.use(.init(
            messages: [page.message, sum.message, unknown.message],
            steps: [page.message.id: [page.step], sum.message.id: [sum.step]]))
        let item = try #require(use.items.first)
        #expect(use.items.count == 1)
        #expect(item.title == ToolRowLogic.title(for: page.step) && item.symbol == ToolRowLogic.symbol(for: "web_search"))
        #expect(item.id == "\(page.message.id.uuidString)/c1", "two replies can use the same call id")
        #expect(item.tokens == tokens(String(repeating: "page ", count: 60)))
        let texts = [#"{"query":"trains"}"#, #"{"expression":"2+2"}"#, "{}", "4", "no step was saved for this one", "Done.", "Done.", "Done."]
        #expect(share(.messages, in: use)?.tokens == texts.reduce(3 * PromptAssembler.perMessageTokens) { $0 + tokens($1) })
    }

    @Test func aFileAndTheAnswerThatReadItAreOneItem() throws {
        let plan = file("Plan.pdf", .pdf, text: "Day one")
        let read = reply("read_attachment", arguments: #"{"name":"plan.PDF"}"#, result: "Day one and the rest")
        let other = reply("read_attachment", id: "c2", arguments: #"{"name":"other.txt"}"#, result: "Something else")
        let use = ContextUseLogic.use(.init(
            messages: [ModelMessage(role: .user, content: "Read it", attachments: [plan]), read.message, other.message],
            steps: [read.message.id: [read.step], other.message.id: [other.step]]))
        #expect(use.items.map(\.keys) == [[plan.id.uuidString, "\(read.message.id.uuidString)/c1"], ["\(other.message.id.uuidString)/c2"]])
        let item = try #require(use.items.first)
        #expect(item.title == "Plan.pdf")
        #expect(item.tokens > tokens("Day one and the rest"), "the file and what the tool read from it")
        #expect(share(.files, in: use)?.count == 2)
    }

    @Test func eachKindOfFileHasItsSymbolAndAPhotoCostsMoreForAModelThatSees() {
        let files = [file("a.jpg", .image), file("b.pdf", .pdf), file("c.txt", .text), file("d.m4a", .audio)]
        let message = ModelMessage(role: .user, content: "", attachments: files)
        let blind = ContextUseLogic.use(.init(messages: [message]))
        #expect(blind.items.map(\.symbol) == ["photo", "doc.richtext", "doc.text", "waveform"])
        let sees = ContextUseLogic.use(.init(messages: [message], sendsImages: true))
        #expect(sees.items[0].tokens == VisionInput.tokensPerImage && blind.items[0].tokens < VisionInput.tokensPerImage)
        #expect(sees.items[1].tokens == blind.items[1].tokens)
    }

    @Test func aTakenOutItemStaysInTheListAndLeavesTheTotal() throws {
        let long = file("long.txt", .text, text: String(repeating: "word ", count: 400))
        let message = ModelMessage(role: .user, content: "Read it", attachments: [long])
        let whole = ContextUseLogic.use(.init(messages: [message]))
        let without = ContextUseLogic.use(.init(messages: [message], leftOut: [ContextUseLogic.key(of: long)]))
        #expect(!whole.items[0].isLeftOut)
        #expect(without.items.count == 1 && without.items[0].isLeftOut && without.items[0].tokens == whole.items[0].tokens)
        #expect(share(.files, in: without) == ContextUse.Share(part: .files, tokens: 0, count: 0), "the row stays, to put it back")
        #expect(without.total < whole.total)
    }

    @Test func aPartThatIsSwitchedOffStaysToBeSwitchedOnAgain() {
        let message = ModelMessage(role: .user, content: "Hi")
        #expect(ContextUseLogic.use(.init(messages: [message], switchedOff: [.tools, .memory])).shares.map(\.part) == [.messages, .tools, .memory])
        #expect(ContextUseLogic.use(.init(messages: [message])).shares.map(\.part) == [.messages])
    }

    @Test func theModelReadsANoteWhereSomethingWasTakenOut() {
        let kept = file("kept.txt", .text)
        let gone = file("gone.txt", .text)
        let ask = ModelMessage(role: .user, content: "Compare them", attachments: [kept, gone])
        let sent = ContextUseLogic.leaving([gone.id.uuidString], outOf: ask)
        #expect(sent.attachments == [kept])
        #expect(sent.content == "Compare them\n\n" + ContextUseLogic.takenOutNote)
        #expect(sent.id == ask.id)
        let bare = ModelMessage(role: .user, content: "", attachments: [gone])
        #expect(ContextUseLogic.leaving([gone.id.uuidString], outOf: bare).content == ContextUseLogic.takenOutNote)
        #expect(ContextUseLogic.leaving([], outOf: ask) == ask)
    }

    @Test func aTakenOutResultKeepsItsCallAndAnAnswer() {
        let page = reply("web_search", result: "A long page").message
        let sent = ContextUseLogic.leaving(["\(page.id.uuidString)/c1"], outOf: page)
        #expect(sent.parts.count == 3, "a provider refuses a call without an answer")
        #expect(sent.readTexts == ["Done.", "{}", ContextUseLogic.takenOutNote])
        #expect(ContextUseLogic.leaving(["\(UUID().uuidString)/c1"], outOf: page) == page, "the same call id in another reply")
    }

    // MARK: - Words

    private func filled(_ tokens: [Int], window: Int?) -> ContextUse {
        let parts: [ContextUse.Part] = [.messages, .files, .tools, .memory]
        return ContextUse(shares: zip(parts, tokens).map { ContextUse.Share(part: $0, tokens: $1, count: 1) }, items: [], window: window)
    }

    @Test func theSharesRoundToTheNumberInTheHeading() {
        let use = filled([125, 125, 3, 0], window: 1_000)
        #expect(ContextUseLogic.heading(use) == "About 25% full")
        #expect(ContextUseLogic.sizes(use) == [.messages: "13%", .files: "12%", .tools: "Under 1%", .memory: "0%"])
    }

    @Test func withoutAWindowTheSizesAreTokens() {
        let use = filled([1_200, 300], window: nil)
        #expect(ContextUseLogic.heading(use) == "About 1.5K tokens")
        #expect(ContextUseLogic.sizes(use) == [.messages: "1.2K tokens", .files: "300 tokens"])
        let item = ContextItem(keys: ["a"], title: "a.txt", symbol: "doc.text", tokens: 300, isLeftOut: false)
        #expect(ContextUseLogic.size(of: item, window: nil) == "300 tokens")
        #expect(ContextUseLogic.size(of: item, window: 1_000) == "30%")
    }

    @Test func aModelWithAPriceSaysWhatTheNextMessageCosts() {
        let use = filled([500_000], window: nil)
        #expect(ContextUseLogic.cost(use, pricing: CloudPricing(input: 3, output: 15, billing: .credits)) == "About $1.50 to send")
        #expect(ContextUseLogic.cost(use, pricing: CloudPricing(input: 0, output: 0, billing: .free)) == nil)
        #expect(ContextUseLogic.cost(use, pricing: CloudPricing(input: nil, output: nil, billing: .byok)) == nil)
        #expect(ContextUseLogic.cost(use, pricing: nil) == nil, "a model on this device")
    }

    @Test func eachPartHasItsWords() {
        let words: [(ContextUse.Part, String, String, String, String)] = [
            (.messages, "Messages", "0 messages", "1 message", "2 messages"),
            (.summary, "Summary", "0 earlier messages shortened", "1 earlier message shortened", "2 earlier messages shortened"),
            (.files, "Files and pages", "All taken out", "1 item", "2 items"),
            (.tools, "Tools", "Off", "1 tool", "2 tools"),
            (.memory, "Memory", "Off", "1 memory", "2 memories"),
            (.instructions, "Instructions", "The app’s", "The app’s and yours", "The app’s and yours"),
        ]
        for (part, title, none, one, two) in words {
            #expect(ContextUseLogic.title(of: part) == title)
            #expect([0, 1, 2].map { ContextUseLogic.detail(of: ContextUse.Share(part: part, tokens: 1, count: $0)) } == [none, one, two])
            #expect(ContextUse.Share(part: part, tokens: 1, count: 1).id == part)
        }
    }
}
