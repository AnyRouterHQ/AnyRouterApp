import Foundation
import Testing
@testable import AnyRouter

private final class PromptTemplateFixtureAnchor {}

/// The chat template of a model, as its tokenizer_config.json holds it (Qwen3 and Llama 3 Instruct) or its GGUF file does
/// (Qwen3.5 0.8B). The GGUF file carries the same text, and it is what the app hands to `JinjaChatTemplate`.
private func templateFixture(_ name: String) -> String {
    guard let url = Bundle(for: PromptTemplateFixtureAnchor.self).url(forResource: name, withExtension: "txt"),
        let text = try? String(contentsOf: url, encoding: .utf8)
    else { fatalError("Missing the \(name).txt fixture in the test bundle") }
    return text
}

/// Compared as bytes, as a token cache would see them: `String.hasPrefix` compares characters, and a combining mark
/// can make two different byte strings equal.
private func isPrefix(_ prefix: String, of text: String) -> Bool {
    text.utf8.starts(with: prefix.utf8)
}

private func commonBytes(_ a: String, _ b: String) -> Int {
    zip(a.utf8, b.utf8).prefix(while: { $0.0 == $0.1 }).count
}

private struct ChatFormat {
    let name: String
    /// The prompt for a chat. `opensReply` adds the text that asks the model to answer.
    let render: ([PromptMessage], _ opensReply: Bool) -> String
    /// What the prompt adds after the last message to open the reply. Empty when the model writes its own header.
    let replyOpening: String
    /// What the model writes before its answer text, after the prompt.
    let modelHeader: String
    /// What the history writes before a finished answer.
    let answerHead: String
    /// How much of `answerHead` a reply with reasoning shares with a reply without: the reasoning sits after it.
    let sharedHead: String
    /// What the history writes after an answer. The model's end token is not decoded, so the cache stops before it.
    let turnEnd: String
    /// False when a chat that ends on an assistant message is written differently from the same chat with a user message after it.
    var stableAtAnAssistantEnd = true
    /// False when the template refuses a chat with no user message, as Qwen3.5's does.
    var rendersAChatWithoutAQuestion = true
}

private enum ChatFormats {
    static func withoutOpening(_ text: String, _ opening: String) -> String {
        String(decoding: Array(text.utf8.dropLast(opening.utf8.count)), as: UTF8.self)
    }

    static var chatML: ChatFormat {
        let opening = "<|im_start|>assistant\n"
        return ChatFormat(
            name: "ChatML", render: { messages, opens in
                let text = ChatMLFormatter.format(messages)
                return opens ? text : withoutOpening(text, opening)
            },
            replyOpening: opening, modelHeader: "", answerHead: opening, sharedHead: opening, turnEnd: "<|im_end|>\n")
    }

    static var gemma4: ChatFormat {
        let opening = "<|turn>model\n"
        return ChatFormat(
            name: "Gemma 4", render: { messages, opens in
                let text = Gemma4Formatter.format(messages)
                return opens ? text : withoutOpening(text, opening)
            },
            replyOpening: opening, modelHeader: "", answerHead: opening, sharedHead: opening, turnEnd: "<turn|>\n")
    }

    /// The prompt has no reply header: the model writes `<|message_model|>`, then `<|content_text|>` or `<|content_thinking|>`.
    static var inkling: ChatFormat {
        ChatFormat(
            name: "Inkling", render: { messages, _ in InklingFormatter.format(messages) },
            replyOpening: "", modelHeader: "<|message_model|><|content_text|>",
            answerHead: "<|message_model|><|content_text|>", sharedHead: "<|message_model|>",
            turnEnd: "<|end_message|><|content_model_end_sampling|>")
    }

    static let qwenOpening = "<|im_start|>assistant\n<think>\n\n</think>\n\n"

    static func qwenTemplate(_ fixture: String) throws -> JinjaChatTemplate {
        try #require(JinjaChatTemplate(source: templateFixture(fixture)))
    }

    /// A Qwen template, rendered the way the app renders it: thinking off, each past reply after the empty think block the
    /// prompt opened it with. A reply that kept its reasoning inline goes back without it, and without the block, so a
    /// chat that ends on one is written differently once a question follows.
    static func qwen(_ name: String, fixture: String) throws -> ChatFormat {
        let template = try qwenTemplate(fixture)
        return ChatFormat(
            name: name, render: { messages, opens in
                template.renderAsWritten(messages, bos: nil, eos: "<|im_end|>", addGenerationPrompt: opens) ?? "<render failed>"
            },
            replyOpening: qwenOpening, modelHeader: "", answerHead: qwenOpening, sharedHead: "<|im_start|>assistant\n",
            turnEnd: "<|im_end|>\n", stableAtAnAssistantEnd: false, rendersAChatWithoutAQuestion: fixture == "qwen3-chat-template")
    }

    static func qwen3() throws -> ChatFormat { try qwen("Qwen3 (Jinja)", fixture: "qwen3-chat-template") }

    static func qwen35() throws -> ChatFormat { try qwen("Qwen3.5 (Jinja)", fixture: "qwen3_5-chat-template") }

    private static let llama3Opening = "<|start_header_id|>assistant<|end_header_id|>\n\n"

    /// A short template in the Llama 3 chat format, written for this test (the published one is under Meta's license).
    static func llama3() throws -> ChatFormat {
        let template = try #require(JinjaChatTemplate(source: templateFixture("llama3-chat-template")))
        return ChatFormat(
            name: "Llama 3 (Jinja)", render: { messages, opens in
                template.render(messages, bos: "<|begin_of_text|>", eos: "<|eot_id|>", addGenerationPrompt: opens) ?? "<render failed>"
            },
            replyOpening: llama3Opening, modelHeader: "", answerHead: llama3Opening, sharedHead: llama3Opening,
            turnEnd: "<|eot_id|>")
    }

    /// The same Llama 3 template through llama.cpp's built-in list, which the app uses when the Jinja render fails.
    static func llama3BuiltIn() -> ChatFormat {
        let source = templateFixture("llama3-chat-template")
        return ChatFormat(
            name: "Llama 3 (built in)", render: { messages, opens in
                LlamaModel.applyBuiltInTemplate(source, to: messages, addGenerationPrompt: opens) ?? "<render failed>"
            },
            replyOpening: llama3Opening, modelHeader: "", answerHead: llama3Opening, sharedHead: llama3Opening,
            turnEnd: "<|eot_id|>")
    }

    static let lfm3Opening = "<|im_start|>assistant\n<think></think>"

    /// A short template in the LFM3 chat format, written for this test (the published one is under the LFM Open License).
    /// It keeps what decides the bytes: `{% generation %}`, a past reply written after an empty think block, a reply with
    /// reasoning cut after `</think>` and trimmed, and the same block opening the reply, left open when `enable_thinking`
    /// is true. With Python's jinja2 it renders the test's chats as LiquidAI/LFM3-1.7B's template does, and the one-question prompt equals model-smoke's.
    static func lfm3Template() throws -> JinjaChatTemplate {
        try #require(JinjaChatTemplate(source: templateFixture("lfm3-chat-template")))
    }

    /// LFM3 opens a reply with the header its history writes before a past reply, so `renderAsWritten` keeps the bytes.
    static func lfm3() throws -> ChatFormat {
        let template = try lfm3Template()
        return ChatFormat(
            name: "LFM3 (Jinja)", render: { messages, opens in
                template.renderAsWritten(messages, bos: "<|startoftext|>", eos: "<|im_end|>", addGenerationPrompt: opens) ?? "<render failed>"
            },
            replyOpening: lfm3Opening, modelHeader: "", answerHead: lfm3Opening, sharedHead: lfm3Opening,
            turnEnd: "<|im_end|>\n", stableAtAnAssistantEnd: false)
    }

    static func all() throws -> [ChatFormat] {
        [chatML, gemma4, inkling, try qwen3(), try qwen35(), try llama3(), llama3BuiltIn(), try lfm3()]
    }
}

private enum Chats {
    static let system = "Be brief."
    static let reasoning = "<think>\nTwo plus two.\n</think>\n\n"

    /// user, assistant, user, assistant, user. The system prompt is added by `messages`, as a request does.
    static func make(firstReply: String = "It is 4.") -> [ModelMessage] {
        [
            ModelMessage(role: .user, content: "Hi, what is 2+2?"),
            ModelMessage(role: .assistant, content: firstReply),
            ModelMessage(role: .user, content: "And 3+3? Show it:\n3 + 3"),
            ModelMessage(role: .assistant, content: "It is 6."),
            ModelMessage(role: .user, content: "Thanks, café ☕"),
        ]
    }

    static func messages(_ chat: [ModelMessage], _ count: Int) -> [PromptMessage] {
        PromptBuilder.promptMessages(from: Array(chat.prefix(count)), systemPrompt: system)
    }
}

/// The append law (agent v2 U12). A kept llama.cpp context (U11) reuses the cached prompt as far as the next prompt
/// starts with it, so every format must write the history of a chat as the start of the history of the same chat
/// one message later.
struct AppendOnlyPromptTests {
    @Test func everyRequestOfAGrowingChatStartsWithTheRequestBefore() throws {
        // The second chat keeps the reasoning inline in the reply, as the rounds of a tool run do.
        for chat in [Chats.make(), Chats.make(firstReply: Chats.reasoning + "It is 4.")] {
            for format in try ChatFormats.all() {
                let counts = (0...chat.count).filter {
                    $0 == 0 ? format.rendersAChatWithoutAQuestion : format.stableAtAnAssistantEnd || chat[$0 - 1].role != .assistant
                }
                for (index, shorter) in counts.enumerated() {
                    let before = format.render(Chats.messages(chat, shorter), false)
                    for longer in counts[(index + 1)...] {
                        let after = format.render(Chats.messages(chat, longer), false)
                        #expect(
                            isPrefix(before, of: after),
                            "\(format.name): \(shorter) messages are not the start of \(longer): they split at byte \(commonBytes(before, after)) of \(before.utf8.count)")
                    }
                }
            }
        }
    }

    @Test func aRequestOpensTheReplyWithTheTextTheFormatSays() throws {
        let chat = Chats.make()
        for format in try ChatFormats.all() {
            for count in [0, 1, 3, 5] where count > 0 || format.rendersAChatWithoutAQuestion {
                let messages = Chats.messages(chat, count)
                #expect(
                    format.render(messages, true) == format.render(messages, false) + format.replyOpening,
                    "\(format.name) with \(count) messages")
            }
        }
    }

    @Test func aRequestPlusTheAnswerItGotIsTheStartOfTheNextRequest() throws {
        let chat = Chats.make()
        for format in try ChatFormats.all() {
            for asked in [1, 3] {
                let sent = format.render(Chats.messages(chat, asked), true) + format.modelHeader + chat[asked].content + format.turnEnd
                let next = format.render(Chats.messages(chat, asked + 2), false)
                #expect(
                    isPrefix(sent, of: next),
                    "\(format.name), answer \(asked): the next request splits at byte \(commonBytes(sent, next)) of \(sent.utf8.count)")
            }
        }
    }

    @Test func aReplyThatThoughtGoesBackWithoutItsReasoning() throws {
        let raw = Chats.reasoning + "It is 4."
        let stored = ReasoningSplitter.answer(raw)
        #expect(stored == "It is 4.", "the history holds the answer only")
        let chat = Chats.make(firstReply: stored)
        for format in try ChatFormats.all() {
            let asked = format.render(Chats.messages(chat, 1), false)
            let next = format.render(Chats.messages(chat, 3), false)
            #expect(!next.contains("Two plus two"), "\(format.name) sent the reasoning back")
            // The reply's header is as far as the cache can reach: the reasoning the model wrote is gone from the new text.
            #expect(isPrefix(asked + format.sharedHead, of: next), "\(format.name) lost the start of the reply")
        }
    }

    /// Agent v2 K3b4: a local reply goes back as the model generated it. LFM 3 can write a second `</think>` after the one
    /// its prompt opened with; its template would cut the reply there, so the next request would no longer start with the
    /// kept one and a hybrid model would read the chat again from the start.
    @Test func aReplyGoesBackAsTheModelWroteItStrayTagIncluded() throws {
        let raw = "</think>It is 4.\n"
        var chat = Chats.make(firstReply: ReasoningSplitter.answer(raw))
        chat[1].written = raw
        for format in [try ChatFormats.lfm3(), try ChatFormats.qwen3(), try ChatFormats.qwen35()] {
            let sent = format.render(Chats.messages(chat, 1), true) + format.modelHeader + raw + format.turnEnd
            let next = format.render(Chats.messages(chat, 3), false)
            #expect(isPrefix(sent, of: next), "\(format.name): the next request splits at byte \(commonBytes(sent, next)) of \(sent.utf8.count)")
        }
    }

    /// Minico M2's prompt always ends inside an open `<think>`, and its history writes a past reply after `<think></think>`.
    /// The engine writes the open tag first, so the reply splits into reasoning and answer, and the saved text goes back
    /// after the opening the model was given: the next request is the request before plus the reply, a pure append.
    @Test func anOpenThinkBlockInThePromptIsReasoningAndThePrefixSurvives() throws {
        let template = try #require(JinjaChatTemplate(source: templateFixture("minico-chat-template")))
        let chat = Chats.make()
        let asked = try #require(template.renderAsWritten(Chats.messages(chat, 1), bos: nil, eos: nil))
        #expect(asked.hasSuffix("<|im_start|>assistant\n<think>"))
        #expect(PromptBuilder.openedReasoning(in: asked) == "<think>")
        #expect(PromptBuilder.openedReasoning(in: "<think>\n") == "<think>\n")
        #expect(PromptBuilder.openedReasoning(in: "<|im_start|>assistant\n<think>\n\n</think>\n\n") == nil)
        // What the engine streams: the tag the prompt left open, then what the model wrote.
        let streamed = "<think>Two plus two.</think>It is 4."
        var splitter = ReasoningSplitter()
        let split = splitter.feed(streamed)
        #expect(split.reasoning == "Two plus two." && split.text == "It is 4.")
        var reply = ModelMessage(role: .assistant, content: ReasoningSplitter.answer(streamed))
        reply.written = streamed
        var again = Chats.make()
        again[1] = reply
        let sent = asked + String(streamed.dropFirst("<think>".count)) + "<|im_end|>\n"
        let next = try #require(template.renderAsWritten(Chats.messages(again, 3), bos: nil, eos: nil))
        #expect(isPrefix(sent, of: next), "splits at byte \(commonBytes(sent, next)) of \(sent.utf8.count)")
        // A past reply with no written text keeps the template's own closed block.
        let plain = try #require(template.renderAsWritten(Chats.messages(chat, 3), bos: nil, eos: nil))
        #expect(plain.contains("<|im_start|>assistant\n<think></think>It is 4."))
    }

    /// Qwen's own template, with thinking off, opens a reply with an empty think block and writes a past reply without it,
    /// so its next request splits from the request before plus the answer right after the reply header. A hybrid model
    /// cannot trim there and reads the whole prompt again. The app writes the past reply after the block, as the model
    /// wrote it, and the next request is a pure append (agent v2 K3b2).
    @Test func qwenHistoryKeepsTheEmptyThinkBlockTheReplyWasOpenedWith() throws {
        let chat = Chats.make()
        for fixture in ["qwen3-chat-template", "qwen3_5-chat-template"] {
            let template = try ChatFormats.qwenTemplate(fixture)
            let opened = try #require(template.renderAsWritten(Chats.messages(chat, 1), bos: nil, eos: nil))
            #expect(opened.hasSuffix(ChatFormats.qwenOpening), "\(fixture)")
            let sent = opened + chat[1].content + "<|im_end|>\n"
            let next = try #require(template.renderAsWritten(Chats.messages(chat, 3), bos: nil, eos: nil))
            #expect(isPrefix(sent, of: next), "\(fixture): splits at byte \(commonBytes(sent, next)) of \(sent.utf8.count)")
            let own = try #require(template.render(Chats.messages(chat, 3), bos: nil, eos: nil))
            let asked = try #require(template.render(Chats.messages(chat, 1), bos: nil, eos: nil, addGenerationPrompt: false))
            #expect(commonBytes(sent, own) == (asked + "<|im_start|>assistant\n").utf8.count, "\(fixture): the template alone splits")
            let emptyBlock = "<think>\n\n</think>\n\n"
            #expect(
                own.replacingOccurrences(of: emptyBlock, with: "") == next.replacingOccurrences(of: emptyBlock, with: ""),
                "\(fixture): the empty think blocks are the only bytes the app adds")
        }
    }

    @Test func qwenWritesTheLastReplyOfAChatAsTheHistoryLaterWritesIt() throws {
        let chat = Chats.make()
        for qwen in try [ChatFormats.qwen3(), ChatFormats.qwen35()] {
            let ended = qwen.render(Chats.messages(chat, 2), false)
            #expect(ended.hasSuffix(ChatFormats.qwenOpening + "It is 4.<|im_end|>\n"), "\(qwen.name)")
            #expect(isPrefix(ended, of: qwen.render(Chats.messages(chat, 3), false)), "\(qwen.name)")
        }
    }

    /// Turns 2 and 3 of a Qwen chat on a kept context, as `KVReuse` plans them. Each byte stands for a token: the cells hold
    /// the prompt the model read and the answer it wrote, without the end token, which is sampled but not decoded.
    @Test func aQwenChatPlansAnAppendOnItsSecondAndThirdTurn() throws {
        func cells(_ text: String) -> KVLedger { KVLedger(tokens: text.utf8.map { Int32($0) }) }
        let chat = Chats.make()
        for fixture in ["qwen3-chat-template", "qwen3_5-chat-template"] {
            let template = try ChatFormats.qwenTemplate(fixture)
            let firstQuestion = try #require(template.render(Chats.messages(chat, 1), bos: nil, eos: nil, addGenerationPrompt: false))
            let firstReplyHeader = (firstQuestion + "<|im_start|>assistant\n").utf8.count
            for asked in [1, 3] {
                let prompt = try #require(template.renderAsWritten(Chats.messages(chat, asked), bos: nil, eos: nil))
                let cached = cells(prompt + chat[asked].content)
                let next = try #require(template.renderAsWritten(Chats.messages(chat, asked + 2), bos: nil, eos: nil))
                #expect(KVReuse.plan(cached: cached, next: cells(next)) == .append(from: cached.tokens.count), "\(fixture), turn \((asked + 3) / 2)")
                // The template's own render goes back to the first reply's header: a reset on a hybrid model.
                let own = try #require(template.render(Chats.messages(chat, asked + 2), bos: nil, eos: nil))
                #expect(KVReuse.plan(cached: cached, next: cells(own)) == .trim(to: firstReplyHeader), "\(fixture), turn \((asked + 3) / 2)")
            }
        }
    }

    /// Templates that open a reply with their past-reply header keep their bytes: Llama 3, and LFM3, whose past reply and
    /// opening both carry the empty think block.
    @Test func aTemplateThatOpensAReplyWithItsHistoryHeaderIsUnchanged() throws {
        let llama3 = try #require(JinjaChatTemplate(source: templateFixture("llama3-chat-template")))
        let lfm3 = try ChatFormats.lfm3Template()
        for (template, bos, eos) in [(llama3, "<|begin_of_text|>", "<|eot_id|>"), (lfm3, "<|startoftext|>", "<|im_end|>")] {
            for chat in [Chats.make(), Chats.make(firstReply: Chats.reasoning + "It is 4.")] {
                for count in 1...chat.count {
                    let messages = Chats.messages(chat, count)
                    #expect(template.renderAsWritten(messages, bos: bos, eos: eos) == template.render(messages, bos: bos, eos: eos))
                }
            }
        }
    }

    /// Turns 2 and 3 of an LFM3 chat on a kept context plan an append, as model-smoke's LFM3 run did with the real template
    /// (tokens 150, 168, 186 on dd7a7ef). It still read every turn whole: the cause was the sliding-window check in
    /// `LlamaModel`, not the prompt (`KVReuseTests.aHybridModelSkipsTheSlidingWindowCheck`).
    @Test func anLFM3ChatPlansAnAppendOnItsSecondAndThirdTurn() throws {
        func cells(_ text: String) -> KVLedger { KVLedger(tokens: text.utf8.map { Int32($0) }) }
        let chat = Chats.make()
        let lfm3 = try ChatFormats.lfm3()
        for asked in [1, 3] {
            let cached = cells(lfm3.render(Chats.messages(chat, asked), true) + chat[asked].content)
            let next = cells(lfm3.render(Chats.messages(chat, asked + 2), true))
            #expect(KVReuse.plan(cached: cached, next: next) == .append(from: cached.tokens.count), "turn \((asked + 3) / 2)")
        }
    }

    @Test func qwen3DropsTheReasoningOfAPastReplyAsTheAppsRuleSays() throws {
        let qwen = try ChatFormats.qwen3()
        let inline = Chats.make(firstReply: Chats.reasoning + "It is 4.")
        let next = qwen.render(Chats.messages(inline, 3), false)
        #expect(!next.contains("Two plus two"))
        #expect(next.contains("<|im_start|>assistant\nIt is 4.<|im_end|>\n"))
    }

    /// Gemma 4's formatter and the Llama 3 and Qwen3.5 templates trim each message, so an answer that ends in a line break
    /// is cut at the break in the next prompt. ChatML, Inkling, Qwen3 and LFM3 keep it. The cache stops where the text changes.
    @Test func formatsThatTrimAMessageCutAnAnswerAtItsTrailingWhitespace() throws {
        let chat = Chats.make(firstReply: "It is 4.\n")
        let trimming = try [ChatFormats.gemma4, ChatFormats.llama3(), ChatFormats.qwen35()]
        for format in trimming {
            let asked = format.render(Chats.messages(chat, 1), true)
            let next = format.render(Chats.messages(chat, 3), false)
            #expect(isPrefix(asked + format.modelHeader + "It is 4.", of: next), "\(format.name) keeps the answer up to the break")
            #expect(!isPrefix(asked + format.modelHeader + "It is 4.\n", of: next), "\(format.name) trims the break")
        }
        for format in try [ChatFormats.chatML, ChatFormats.inkling, ChatFormats.qwen3(), ChatFormats.lfm3()] {
            let sent = format.render(Chats.messages(chat, 1), true) + format.modelHeader + "It is 4.\n" + format.turnEnd
            #expect(isPrefix(sent, of: format.render(Chats.messages(chat, 3), false)), "\(format.name) keeps the break")
        }
    }

    /// The Thinking switch changes only how the prompt opens the reply. The chat before it, a reply kept as the model wrote
    /// it included, stays the bytes that thinking off sends, so a kept context is read again from there and no further.
    @Test(arguments: [
        ("qwen3-chat-template", ""), ("qwen3_5-chat-template", "<think>\n"), ("lfm3-chat-template", "<think>"),
    ])
    func theThinkingSwitchChangesOnlyHowTheReplyIsOpened(fixture: String, opening: String) throws {
        let template = try #require(JinjaChatTemplate(source: templateFixture(fixture)))
        var kept = Chats.make()
        kept[1].written = "It is 4.\n"
        for chat in [Chats.make(), kept] {
            for count in [1, 3, 5] {
                let messages = Chats.messages(chat, count)
                func prompt(_ thinking: Bool, opens: Bool = true) throws -> String {
                    try #require(template.renderAsWritten(messages, bos: "", eos: "<|im_end|>", addGenerationPrompt: opens, thinking: thinking))
                }
                let on = try prompt(true)
                let off = try prompt(false)
                let history = try prompt(false, opens: false)
                #expect(on == history + "<|im_start|>assistant\n" + opening, "\(fixture), \(count) messages")
                #expect(PromptBuilder.openedReasoning(in: on) == (opening.isEmpty ? nil : opening), "what is open is streamed as thinking")
                #expect(template.renderAsWritten(messages, bos: "", eos: "<|im_end|>") == off, "off is the default")
                #expect(off != on && PromptBuilder.openedReasoning(in: off) == nil, "off opens with a closed block")
            }
        }
    }

    @Test func singleTurnPromptsOfTheJinjaFormatsAreUnchanged() throws {
        let messages = [PromptMessage(role: "system", content: "S"), PromptMessage(role: "user", content: "u")]
        let qwen = try ChatFormats.qwen3().render(messages, true)
        #expect(qwen == "<|im_start|>system\nS<|im_end|>\n<|im_start|>user\nu<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n")
        let lfm3 = try ChatFormats.lfm3().render([PromptMessage(role: "user", content: "hi")], true)
        #expect(lfm3 == "<|startoftext|><|im_start|>user\nhi<|im_end|>\n<|im_start|>assistant\n<think></think>", "model-smoke's prompt for \"hi\"")
        let llama = try ChatFormats.llama3().render(messages, true)
        #expect(
            llama == "<|begin_of_text|><|start_header_id|>system<|end_header_id|>\n\nS<|eot_id|>"
                + "<|start_header_id|>user<|end_header_id|>\n\nu<|eot_id|><|start_header_id|>assistant<|end_header_id|>\n\n")
    }
}
