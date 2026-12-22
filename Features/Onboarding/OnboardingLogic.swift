import Foundation

enum OnboardingLogic {
    enum Choice: Hashable, Sendable { case apple, local, cloud }

    static let recommendedMaxBytes: Int64 = 1_500_000_000

    /// First catalog entry flagged for onboarding that fits the device; else the first small one that fits;
    /// else the smallest one. The fit estimate only orders the offer: when nothing seems to fit, the smallest model the
    /// engine can run is still offered, because the estimate is a guess and the phone decides.
    static func recommendedLocal(in catalog: [LocalModelEntry]) -> LocalModelEntry? {
        let runnable = catalog.filter { $0.unavailableReason == nil }
        let fitting = runnable.filter { $0.fit != .wontFit }
        let usable = fitting.isEmpty ? runnable : fitting
        if let flagged = usable.first(where: \.isOnboarding) { return flagged }
        if let small = usable.first(where: { ($0.descriptor.sizeBytes ?? .max) <= recommendedMaxBytes }) { return small }
        return usable.min { ($0.descriptor.sizeBytes ?? .max) < ($1.descriptor.sizeBytes ?? .max) }
    }

    struct WelcomeRow: Equatable, Sendable {
        let symbol: String
        let title: String
        let detail: String
    }

    /// The three engines in plain words, one row each, on the welcome page.
    static let welcomeRows = [
        WelcomeRow(symbol: "iphone", title: "Private on this device",
                   detail: "Apple Intelligence and downloaded models work offline."),
        WelcomeRow(symbol: "cloud", title: "Cloud models",
                   detail: "One sign-in for every provider. Free models included."),
        WelcomeRow(symbol: "wrench.and.screwdriver", title: "One assistant with tools",
                   detail: "It can search the web, read files and photos, and keep what it makes."),
    ]

    enum OnDeviceRoute: Equatable { case chat(Choice), pickLocal }

    static func onDeviceRoute(appleAvailable: Bool) -> OnDeviceRoute {
        appleAvailable ? .chat(.apple) : .pickLocal
    }

    /// The chosen model can answer now, so the chat can open without waiting for the lists that are still loading.
    static func isReady(_ choice: Choice, models: [ModelDescriptor], local: LocalModelEntry?) -> Bool {
        let id = modelID(for: choice, models: models, local: local)
        return models.contains { $0.id == id && $0.isInstalled }
    }

    static func modelID(for choice: Choice, models: [ModelDescriptor], local: LocalModelEntry?) -> String? {
        switch choice {
        case .apple: models.first { $0.source == .apple && $0.isInstalled }?.id
        case .local: local?.id
        case .cloud: models.first { $0.source == .anyrouter }?.id
        }
    }
}
