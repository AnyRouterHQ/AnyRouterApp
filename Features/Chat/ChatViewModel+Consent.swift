import Foundation

/// What waits while the person is asked whether the model may get the chat.
enum HeldSend {
    case message
    case preset(PromptPreset)
    case regenerate
    case queue
    case shorten
}

extension ChatViewModel {
    /// The person agreed, so what waited goes on.
    func sendHeld(_ held: HeldSend) {
        switch held {
        case .message: send()
        case .preset(let preset): sendNow(preset)
        case .regenerate: regenerate()
        case .queue: resumeQueue()
        case .shorten: compactConversation()
        }
    }
}
