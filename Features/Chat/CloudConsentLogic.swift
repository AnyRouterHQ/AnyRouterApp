import Foundation

/// App Review 5.1.2(i): before the first message goes to a cloud model, the person agrees to who receives it. AnyRouter and
/// Apple are asked about apart, each once; Settings > Privacy can take an answer back.
enum CloudConsentLogic {
    enum Receiver: Equatable, Sendable {
        /// AnyRouter, and the company that runs the model.
        case anyRouter
        /// Apple Intelligence (Cloud), which runs on Private Cloud Compute.
        case apple

        var title: String {
            switch self {
            case .anyRouter: CloudConsentLogic.title
            case .apple: String(localized: "Send messages to Apple?")
            }
        }

        var message: String {
            switch self {
            case .anyRouter: CloudConsentLogic.message
            case .apple: String(localized: """
                Messages you send to Apple Intelligence (Cloud) leave this device and go to Apple's Private Cloud Compute, \
                so it can answer. They do not go to AnyRouter. Chats with models on this device stay on it.
                """)
            }
        }

        /// The switch in Settings > Privacy with the answer.
        var switchTitle: String {
            switch self {
            case .anyRouter: String(localized: "Send messages to cloud models")
            case .apple: String(localized: "Send messages to Apple Intelligence (Cloud)")
            }
        }
    }

    static let title = String(localized: "Send messages to cloud models?")
    static let message = String(localized: """
        Messages and attachments you send to an AnyRouter model go to AnyRouter and to the company that runs the model, \
        such as OpenAI, Anthropic or Google, so it can answer. Chats with models on this device stay on it.
        """)
    static let decisionMessage = String(localized: """
        The text and photos of a decision, like messages and attachments you send to an AnyRouter model, go to AnyRouter \
        and to the company that runs the model, such as OpenAI, Anthropic or Google, so it can answer.
        """)
    static let allowTitle = String(localized: "Allow")

    /// Nil for a model that runs on the device.
    static func receiver(of model: ModelDescriptor) -> Receiver? {
        if model.source == .anyrouter { return .anyRouter }
        return model.id == ApplePCCLogic.modelID ? .apple : nil
    }

    static func needsConsent(source: ModelSource?, accepted: Bool) -> Bool {
        source == .anyrouter && !accepted
    }
}

/// A request that nobody can be asked about on screen, such as a Shortcut's, stops with this.
struct CloudNotAllowed: Error, Equatable, LocalizedError, CustomLocalizedStringResourceConvertible {
    let receiver: CloudConsentLogic.Receiver

    var message: String {
        String(localized: "Open AnyRouter and turn on \"\(receiver.switchTitle)\" in Settings, Privacy, or choose another model.")
    }
    var errorDescription: String? { message }
    var localizedStringResource: LocalizedStringResource { LocalizedStringResource(stringLiteral: message) }
}

extension AppSettings {
    /// Who the person has to be asked about before this model gets a message. Nil when nothing is to be asked.
    func consentNeeded(for model: ModelDescriptor?) -> CloudConsentLogic.Receiver? {
        guard let receiver = model.flatMap(CloudConsentLogic.receiver) else { return nil }
        let isAllowed = switch receiver {
        case .anyRouter: cloudSharingAccepted
        case .apple: appleCloudAccepted
        }
        return isAllowed ? nil : receiver
    }

    func cloudRefusal(for model: ModelDescriptor) -> CloudNotAllowed? {
        consentNeeded(for: model).map { CloudNotAllowed(receiver: $0) }
    }

    func allow(_ receiver: CloudConsentLogic.Receiver) {
        switch receiver {
        case .anyRouter: cloudSharingAccepted = true
        case .apple: appleCloudAccepted = true
        }
    }
}
