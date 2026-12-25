import Foundation

/// What Private Cloud Compute (Apple Intelligence on Apple's servers, iOS 27) can report, in the app's own values, so the
/// picker row, its reason and the error words are tested without the iOS 27 SDK.
/// API: developer.apple.com/documentation/foundationmodels/privatecloudcomputelanguagemodel
enum ApplePCCStatus: Equatable, Sendable {
    case available(contextSize: Int?)
    case deviceNotEligible
    /// `.unavailable(.systemNotReady)`: Apple Intelligence is off or still setting up, or PCC is not serving yet.
    case systemNotReady
    case unavailable
    case needsNewerSystem
    /// This install is not signed with `com.apple.developer.private-cloud-compute`.
    case notEntitled
}

protocol ApplePCCProbing: Sendable {
    func status() async -> ApplePCCStatus
}

enum ApplePCCLogic {
    static let modelID = "apple/pcc"
    static let displayName = "Apple Intelligence (Cloud)"
    /// Where it runs, said wherever another model says "on device": what is sent leaves the phone.
    static let place = "Apple's Private Cloud Compute"
    static let detail = "Free · \(place)"
    static let entitlementKey = "com.apple.developer.private-cloud-compute"

    /// A readable signature without the entitlement wins over what the framework says: the app may not call it.
    static func status(framework: ApplePCCStatus, entitled: Bool?) -> ApplePCCStatus {
        entitled == false ? .notEntitled : framework
    }

    static func reason(_ status: ApplePCCStatus) -> String? {
        switch status {
        case .available: nil
        case .deviceNotEligible: "This device does not support Apple Intelligence"
        case .systemNotReady: "Turn on Apple Intelligence, or wait until it finishes setting up"
        case .unavailable: "Private Cloud Compute is not available right now"
        case .needsNewerSystem: "Needs iOS 27"
        case .notEntitled: "This build is not yet allowed to use Private Cloud Compute"
        }
    }

    static func descriptor(_ status: ApplePCCStatus) -> ModelDescriptor {
        var contextSize: Int?
        if case .available(let size) = status { contextSize = size }
        let ready = reason(status) == nil
        return ModelDescriptor(
            id: modelID, source: .apple, displayName: displayName, contextLength: contextSize,
            capabilities: ready ? [.chat, .tools] : [.chat], sizeBytes: nil, isInstalled: ready, summary: reason(status))
    }

    static func contextText(_ tokens: Int?) -> String? {
        tokens.map { "\($0 / 1000)K context" }
    }

    enum Failure: Equatable, Sendable {
        case quotaLimitReached
        case networkFailure
        case serviceUnavailable
    }

    static func text(_ failure: Failure) -> String {
        switch failure {
        case .quotaLimitReached: "You reached today's Private Cloud Compute limit. It resets tomorrow; the on-device model still works."
        case .networkFailure: "Private Cloud Compute needs the internet. Try again, or use the on-device model."
        case .serviceUnavailable: "Private Cloud Compute is busy. Try again in a moment."
        }
    }
}
