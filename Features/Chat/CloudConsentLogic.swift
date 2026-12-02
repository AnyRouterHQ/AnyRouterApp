import Foundation

/// App Review 5.1.2(i): before the first message goes to a cloud model, the person agrees that it is sent to AnyRouter and
/// to the company that runs the model. Asked once; Settings > Privacy can take the answer back.
enum CloudConsentLogic {
    static let title = String(localized: "Send messages to cloud models?")
    static let message = String(localized: """
        Messages and attachments you send to an AnyRouter model go to AnyRouter and to the company that runs the model, \
        such as OpenAI, Anthropic or Google, so it can answer. Chats with models on this device stay on it.
        """)
    static let allowTitle = String(localized: "Allow")

    static func needsConsent(source: ModelSource?, accepted: Bool) -> Bool {
        source == .anyrouter && !accepted
    }
}
