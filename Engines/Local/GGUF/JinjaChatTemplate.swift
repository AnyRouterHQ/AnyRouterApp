import Foundation
import Jinja

/// A GGUF model's own chat template, rendered with the Jinja engine the MLX path already uses.
/// llama.cpp's C API only knows a fixed list of templates; a newer model's template is jinja-only, and ChatML would be
/// the wrong format for it.
struct JinjaChatTemplate: @unchecked Sendable {
    private let template: Template
    /// The header the template writes before a past reply, and the longer text its generation prompt opens a reply with.
    /// Nil when the two are the same, as in most templates. Qwen3 and Qwen3.5 with thinking off open a reply with an empty
    /// think block and write a past reply without it.
    private let replyHead: ReplyHead?

    /// `opensLonger`: the prompt's opening is the past header plus more (Qwen3, LFM 3). Otherwise the two differ in
    /// another way: Minico M2 writes a past reply after `<think></think>` and opens a reply with `<think>` alone.
    private struct ReplyHead {
        let past: [UInt8]
        let opened: [UInt8]
        var opensLonger: Bool { opened.count > past.count && opened.starts(with: past) }
    }

    /// Nil when the template does not compile (syntax this engine does not support).
    init?(source: String) {
        guard let compiled = try? Template(source) else { return nil }
        template = compiled
        replyHead = Self.replyHead(of: compiled)
    }

    /// The prompt text for the conversation, ending where the model's reply starts unless `addGenerationPrompt` is false.
    /// Nil when the template fails on it (for example it calls `raise_exception`) or renders nothing.
    func render(
        _ messages: [PromptMessage], bos: String?, eos: String?, addGenerationPrompt: Bool = true, thinking: Bool = false
    ) -> String? {
        Self.render(template, messages, bos: bos, eos: eos, addGenerationPrompt: addGenerationPrompt, thinking: thinking)
    }

    /// `render`, with each past reply after the text its prompt opened it with, as the model wrote it (agent v2 K3b2). The
    /// next request is then the request before plus its answer, which a kept context reads as a pure append. A template
    /// whose opening is its past-reply header gets the bytes of `render`. A reply that kept its reasoning inline goes
    /// back as the template writes it, without the reasoning. A reply with its `written` text goes back as those bytes,
    /// whatever the template would cut from it (agent v2 K3b4): LFM 3 can write a second `</think>` its template drops.
    func renderAsWritten(
        _ messages: [PromptMessage], bos: String?, eos: String?, addGenerationPrompt: Bool = true, thinking: Bool = false
    ) -> String? {
        // Each written reply renders as a marker the template has no reason to touch, then the marker becomes the bytes.
        var marked = messages
        var markers: [(marker: String, text: String)] = []
        for index in marked.indices where marked[index].role == "assistant" {
            guard let written = marked[index].written else { continue }
            let marker = "\u{E000}\(index)\u{E001}"
            marked[index].content = marker
            markers.append((marker, written))
        }
        if !markers.isEmpty,
            let rendered = withOpenedHeads(marked, bos: bos, eos: eos, addGenerationPrompt: addGenerationPrompt, thinking: thinking),
            markers.allSatisfy({ rendered.components(separatedBy: $0.marker).count == 2 }) {
            return markers.reduce(rendered) { substitute($1.marker, with: $1.text, in: $0) }
        }
        return withOpenedHeads(messages, bos: bos, eos: eos, addGenerationPrompt: addGenerationPrompt, thinking: thinking)
    }

    /// Puts a written reply where its marker is. When the prompt opens a reasoning block that the template writes closed
    /// before a past reply (Minico M2: `<think>` against `<think></think>`), the reply goes back after the opening the
    /// model was given, not after the closed block. The text the app saved already starts with the tag the prompt left
    /// open, so that tag is not written twice.
    private func substitute(_ marker: String, with text: String, in rendered: String) -> String {
        guard let replyHead, !replyHead.opensLonger else {
            return rendered.replacingOccurrences(of: marker, with: text)
        }
        let past = String(decoding: replyHead.past, as: UTF8.self) + marker
        guard rendered.components(separatedBy: past).count == 2 else {
            return rendered.replacingOccurrences(of: marker, with: text)
        }
        var opened = String(decoding: replyHead.opened, as: UTF8.self)
        if let tail = PromptBuilder.openedReasoning(in: opened), text.hasPrefix(tail) { opened.removeLast(tail.count) }
        return rendered.replacingOccurrences(of: past, with: opened + text)
    }

    private func withOpenedHeads(
        _ messages: [PromptMessage], bos: String?, eos: String?, addGenerationPrompt: Bool, thinking: Bool
    ) -> String? {
        guard let whole = render(messages, bos: bos, eos: eos, addGenerationPrompt: addGenerationPrompt, thinking: thinking)
        else { return nil }
        guard let replyHead, replyHead.opensLonger else { return whole }
        let text = Array(whole.utf8)
        var written: [UInt8] = []
        var copied = 0
        for index in messages.indices.dropFirst()
        where messages[index].role == "assistant" && !messages[index].content.contains("</think>") {
            // The template writes a chat that ends before a reply as the start of the chat with it.
            guard let before = render(Array(messages[..<index]), bos: bos, eos: eos, addGenerationPrompt: false, thinking: thinking),
                  text.starts(with: before.utf8), before.utf8.count >= copied
            else { return whole }
            let start = before.utf8.count
            let reply = text[start...]
            // The template already opened this reply as the prompt did (the last reply of a chat, or a round of a tool run).
            guard !reply.starts(with: replyHead.opened), reply.starts(with: replyHead.past) else { continue }
            written.append(contentsOf: text[copied..<start])
            written.append(contentsOf: replyHead.opened)
            copied = start + replyHead.past.count
        }
        written.append(contentsOf: text[copied...])
        return String(decoding: written, as: UTF8.self)
    }

    private static func render(
        _ template: Template, _ messages: [PromptMessage], bos: String?, eos: String?, addGenerationPrompt: Bool, thinking: Bool
    ) -> String? {
        do {
            let list = try messages.map { try Value(any: ["role": $0.role, "content": $0.content] as [String: Any]) }
            let context: [String: Value] = [
                "messages": .array(list),
                "add_generation_prompt": .boolean(addGenerationPrompt),
                "enable_thinking": .boolean(thinking),
                "bos_token": .string(bos ?? ""),
                "eos_token": .string(eos ?? ""),
            ]
            let text = try template.render(context)
            return text.isEmpty ? nil : text
        } catch {
            return nil
        }
    }

    /// Reads the reply header from a one-question chat and the same chat answered and asked again. Nil unless the
    /// opening is the past header plus more. Read with thinking off, so the switch leaves the replies before as they were.
    private static func replyHead(of template: Template) -> ReplyHead? {
        let question = PromptMessage(role: "user", content: "u")
        let marker = "\u{E000}"
        let answered = [question, PromptMessage(role: "assistant", content: marker), question]
        guard let asked = render(template, [question], bos: nil, eos: nil, addGenerationPrompt: false, thinking: false).map({ Array($0.utf8) }),
              let opening = render(template, [question], bos: nil, eos: nil, addGenerationPrompt: true, thinking: false).map({ Array($0.utf8) }),
              let next = render(template, answered, bos: nil, eos: nil, addGenerationPrompt: false, thinking: false).map({ Array($0.utf8) }),
              opening.starts(with: asked), next.starts(with: asked),
              let answer = next[asked.count...].firstRange(of: Array(marker.utf8))
        else { return nil }
        let past = Array(next[asked.count..<answer.lowerBound])
        let opened = Array(opening[asked.count...])
        guard !past.isEmpty, !opened.isEmpty, opened != past else { return nil }
        return ReplyHead(past: past, opened: opened)
    }
}
