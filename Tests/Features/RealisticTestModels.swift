import Foundation
@testable import AnyRouter

/// Models built the way the app lists them, so a test that asserts a message asserts what a person reads.
enum RealisticModels {
    static func apple(installed: Bool = true) -> ModelDescriptor {
        ModelDescriptor(
            id: AppleFoundationEngine.modelID, source: .apple, displayName: "Apple Intelligence", contextLength: 4096,
            capabilities: [.chat], sizeBytes: nil, isInstalled: installed)
    }

    static func router() -> ModelDescriptor {
        testModel(id: ModelDescriptor.autoRouterID, source: .anyrouter)
    }
}
