import Foundation

/// Turns a chat history into what the on-device model takes: instructions plus one prompt.
/// Kept free of FoundationModels so it is testable anywhere.
enum ApplePrompt {
    struct Built: Equatable {
        var instructions: String?
        var prompt: String
    }

    /// One message of the chat as the model reads it: its text trimmed, its attachments written in.
    struct Turn: Hashable, Sendable {
        var isUser: Bool
        var text: String

        fileprivate var labelled: String { (isUser ? "User: " : "Assistant: ") + text }
    }

    /// A chat split the way a kept session wants it (agent v2 U15): the system text, the turns before the question, and the
    /// question, which is the last turn and always the user's.
    struct Conversation: Equatable, Sendable {
        var instructions: String?
        var history: [Turn]
        var question: String

        /// What a new session reads: the question alone, or the chat so far as a labelled transcript.
        var transcript: String {
            if history.isEmpty { return question }
            // Earlier turns are replayed as a labelled transcript; the model answers the last user turn.
            return (history + [Turn(isUser: true, text: question)]).map(\.labelled).joined(separator: "\n\n")
        }
    }

    enum Failure: Error, Equatable {
        case noUserMessage
    }

    static func build(_ prompt: ModelPrompt) throws -> Built {
        let conversation = try split(prompt)
        return Built(instructions: conversation.instructions, prompt: conversation.transcript)
    }

    static func split(_ prompt: ModelPrompt) throws -> Conversation {
        var instructions: [String] = []
        if let system = prompt.system?.trimmingCharacters(in: .whitespacesAndNewlines), !system.isEmpty {
            instructions.append(system)
        }
        var turns: [ModelMessage] = []
        for message in prompt.messages {
            let text = AttachmentPrompt.text(for: message, sendsImages: false).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            if message.role == .system {
                instructions.append(text)
            } else {
                var copy = message
                copy.content = text
                turns.append(copy)
            }
        }
        guard let last = turns.last, last.role == .user else { throw Failure.noUserMessage }
        return Conversation(
            instructions: instructions.isEmpty ? nil : instructions.joined(separator: "\n\n"),
            history: turns.dropLast().map { Turn(isUser: $0.role == .user, text: $0.content) },
            question: last.content
        )
    }
}
