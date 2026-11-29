import Foundation
import Testing
@testable import AnyRouter

private final class PromptTemplateFixtureAnchor {}

/// The chat template of a model, as its tokenizer_config.json holds it (Qwen3 and Llama 3 Instruct). The GGUF file carries
/// the same text, and it is what the app hands to `JinjaChatTemplate`.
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

/// One way the app writes a chat for a local model.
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
    /// False when the history writes a finished answer under a different header than the prompt opened it with.
    var keepsTheOpening = true
    /// False when a chat that ends on an assistant message is written differently from the same chat with a user message after it.
    var stableAtAnAssistantEnd = true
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

    /// Qwen3's own template, rendered the way the app renders it: thinking off.
    static func qwen3() throws -> ChatFormat {
        let template = try #require(JinjaChatTemplate(source: templateFixture("qwen3-chat-template")))
        return ChatFormat(
            name: "Qwen3 (Jinja)", render: { messages, opens in
                template.render(messages, bos: nil, eos: "<|im_end|>", addGenerationPrompt: opens) ?? "<render failed>"
            },
            replyOpening: "<|im_start|>assistant\n<think>\n\n</think>\n\n", modelHeader: "",
            answerHead: "<|im_start|>assistant\n", sharedHead: "<|im_start|>assistant\n", turnEnd: "<|im_end|>\n",
            keepsTheOpening: false, stableAtAnAssistantEnd: false)
    }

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

    static func all() throws -> [ChatFormat] {
        [chatML, gemma4, inkling, try qwen3(), try llama3(), llama3BuiltIn()]
    }
}

private enum Chats {
    static let system = "Be brief."
    /// What a model that thinks writes before its answer.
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

    /// The first `count` messages of the chat as a local model's request writes them, system prompt first.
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
                let counts = (0...chat.count).filter { format.stableAtAnAssistantEnd || $0 == 0 || chat[$0 - 1].role != .assistant }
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
            for count in [0, 1, 3, 5] {
                let messages = Chats.messages(chat, count)
                #expect(
                    format.render(messages, true) == format.render(messages, false) + format.replyOpening,
                    "\(format.name) with \(count) messages")
            }
        }
    }

    @Test func aRequestPlusTheAnswerItGotIsTheStartOfTheNextRequest() throws {
        let chat = Chats.make()
        for format in try ChatFormats.all() where format.keepsTheOpening {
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

    /// Qwen3's own template, not the app's: with thinking off it opens the reply with an empty think block and then writes
    /// a finished reply without one. The app does not change a model's template, so the cache keeps the prompt up to
    /// the reply's header and the empty block and the answer are read again (a trim on a dense model, a reset elsewhere).
    @Test func qwen3WritesAnEmptyThinkBlockToOpenAReplyAndNotInTheHistory() throws {
        let qwen = try ChatFormats.qwen3()
        let chat = Chats.make()
        let asked = qwen.render(Chats.messages(chat, 1), false)
        let opened = qwen.render(Chats.messages(chat, 1), true)
        #expect(opened == asked + "<|im_start|>assistant\n<think>\n\n</think>\n\n")
        let next = qwen.render(Chats.messages(chat, 3), false)
        let sent = opened + chat[1].content
        #expect(!isPrefix(sent, of: next))
        #expect(commonBytes(sent, next) == (asked + "<|im_start|>assistant\n").utf8.count)
    }

    @Test func qwen3WritesTheLastReplyOfAChatWithAnEmptyThinkBlock() throws {
        // A request never ends on an assistant message, so the app does not meet this. The template does it.
        let qwen = try ChatFormats.qwen3()
        let chat = Chats.make()
        let ended = qwen.render(Chats.messages(chat, 2), false)
        #expect(ended.hasSuffix("<|im_start|>assistant\n<think>\n\n</think>\n\nIt is 4.<|im_end|>\n"))
        #expect(!isPrefix(ended, of: qwen.render(Chats.messages(chat, 3), false)))
    }

    @Test func qwen3DropsTheReasoningOfAPastReplyAsTheAppsRuleSays() throws {
        let qwen = try ChatFormats.qwen3()
        let inline = Chats.make(firstReply: Chats.reasoning + "It is 4.")
        let next = qwen.render(Chats.messages(inline, 3), false)
        #expect(!next.contains("Two plus two"))
        #expect(next.contains("<|im_start|>assistant\nIt is 4.<|im_end|>\n"))
    }

    /// Gemma 4's formatter and Llama 3's template trim each message, so an answer that ends in a line break is cut at
    /// the break in the next prompt. ChatML and Inkling keep it. The cache stops where the text changes.
    @Test func formatsThatTrimAMessageCutAnAnswerAtItsTrailingWhitespace() throws {
        let chat = Chats.make(firstReply: "It is 4.\n")
        let trimming = try [ChatFormats.gemma4, ChatFormats.llama3()]
        for format in trimming {
            let asked = format.render(Chats.messages(chat, 1), true)
            let next = format.render(Chats.messages(chat, 3), false)
            #expect(isPrefix(asked + format.modelHeader + "It is 4.", of: next), "\(format.name) keeps the answer up to the break")
            #expect(!isPrefix(asked + format.modelHeader + "It is 4.\n", of: next), "\(format.name) trims the break")
        }
        for format in [ChatFormats.chatML, ChatFormats.inkling] {
            let sent = format.render(Chats.messages(chat, 1), true) + format.modelHeader + "It is 4.\n" + format.turnEnd
            #expect(isPrefix(sent, of: format.render(Chats.messages(chat, 3), false)), "\(format.name) keeps the break")
        }
    }

    @Test func singleTurnPromptsOfTheJinjaFormatsAreUnchanged() throws {
        let messages = [PromptMessage(role: "system", content: "S"), PromptMessage(role: "user", content: "u")]
        let qwen = try ChatFormats.qwen3().render(messages, true)
        #expect(qwen == "<|im_start|>system\nS<|im_end|>\n<|im_start|>user\nu<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n")
        let llama = try ChatFormats.llama3().render(messages, true)
        #expect(
            llama == "<|begin_of_text|><|start_header_id|>system<|end_header_id|>\n\nS<|eot_id|>"
                + "<|start_header_id|>user<|end_header_id|>\n\nu<|eot_id|><|start_header_id|>assistant<|end_header_id|>\n\n")
    }
}
