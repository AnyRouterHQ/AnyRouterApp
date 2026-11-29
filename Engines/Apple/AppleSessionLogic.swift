import CryptoKit
import Foundation

/// Whose kept session it is (agent v2 U15): the chat, the system text it was built with, and the tools it was built with.
/// A session fixes its instructions and its tools when it is made, so a change in either is a different session.
struct AppleSessionKey: Hashable, Sendable {
    let sessionID: UUID
    /// SHA-256 of the instructions, so the key stays small however long the system text is.
    let instructionsDigest: String
    /// Every tool the session offers, by name. The whole spec, not the name alone: the session also fixes each tool's
    /// description and schema.
    let tools: [ToolSpec]

    init(sessionID: UUID, instructions: String?, tools: [ToolSpec]) {
        self.sessionID = sessionID
        instructionsDigest = SHA256.hash(data: Data((instructions ?? "").utf8)).map { String(format: "%02x", $0) }.joined()
        self.tools = tools.sorted { $0.name < $1.name }
    }
}

/// What a kept session has read: every turn in order, ending with its own last answer.
struct AppleSessionLedger: Equatable, Sendable {
    let key: AppleSessionKey
    let turns: [ApplePrompt.Turn]

    /// The record after `conversation` was answered with `answer`, the text the app stored. Nil, so that nothing is kept,
    /// unless the turn ended cleanly: a stopped or failed turn leaves a session that has read more or less than the app
    /// recorded. A turn that ran tools is not kept either. Apple runs its own tool loop, so the session's transcript then
    /// holds every call and result, which the app never sends again (a fresh session reads only the digest). A reused
    /// session would answer from more than the chat holds, and it would fill the 4,096-token window sooner.
    init?(key: AppleSessionKey, after conversation: ApplePrompt.Conversation, answer: String, completed: Bool, toolCalls: Int) {
        let reply = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard completed, toolCalls == 0, !reply.isEmpty else { return nil }
        self.key = key
        turns = conversation.history + [
            ApplePrompt.Turn(isUser: true, text: conversation.question), ApplePrompt.Turn(isUser: false, text: reply),
        ]
    }
}

/// Whether a request goes on in the kept session or starts a new one.
enum AppleSessionPlan: Equatable, Sendable {
    case fresh
    /// Send only the request's question to the kept session.
    case reuse

    /// Reuse needs the same key, and a history that is exactly what the session read, not a prefix of it. An edited or
    /// deleted message, a compaction, cleared tool results and a regenerated reply (the old history without the reply)
    /// each change the history, and the session would answer from a chat that no longer exists.
    static func make(kept: AppleSessionLedger?, key: AppleSessionKey, next: ApplePrompt.Conversation) -> AppleSessionPlan {
        guard let kept, kept.key == key, kept.turns == next.history else { return .fresh }
        return .reuse
    }
}

/// The one kept session of the app: the latest chat's. Weights are the system's, so a session is only a transcript, but
/// one slot keeps the cost bounded, as the MLX engine's does. The engine holds one keeper and every `AppleChatModel` it
/// makes shares it, because a model value is made for each reply.
actor AppleSessionKeeper<Session: Sendable> {
    private struct Kept {
        let session: Session
        let ledger: AppleSessionLedger
    }

    private let reuses: Bool
    private var kept: Kept?
    /// Turns that went on in a kept session, so a measurement can tell that reuse happened.
    private(set) var reusedTurns = 0

    /// `reuses` false keeps nothing, so every turn starts a new session.
    init(reuses: Bool) {
        self.reuses = reuses
    }

    /// The kept session when this turn goes on in it. A turn takes the slot for its duration and puts a session back only
    /// when it ends cleanly (`keep`), so a session never serves two turns at once. A request outside a chat (a title, a
    /// summary, a memory read: `key` nil) leaves the slot alone.
    func take(key: AppleSessionKey?, next: ApplePrompt.Conversation) -> Session? {
        guard reuses, let key else { return nil }
        let taken = kept
        kept = nil
        guard let taken, AppleSessionPlan.make(kept: taken.ledger, key: key, next: next) == .reuse else { return nil }
        reusedTurns += 1
        return taken.session
    }

    /// Puts `session` back after a turn. `ledger` is nil for a turn that did not end cleanly: nothing is kept.
    func keep(_ session: Session, ledger: AppleSessionLedger?) {
        guard reuses, let ledger else { return }
        kept = Kept(session: session, ledger: ledger)
    }

    /// The kept session of `chat`, left in place, for a prewarm.
    func session(for chat: UUID) -> Session? {
        guard let kept, kept.ledger.key.sessionID == chat else { return nil }
        return kept.session
    }
}
