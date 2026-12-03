import Foundation

enum EscalationLogic {
    static let noticeTitle = String(localized: "Ask a cloud model?")
    static let noticeMessage = String(localized: """
        This chat's messages go to AnyRouter so a cloud model can answer. Memories from chats on this device stay here \
        unless you allowed them in Settings > Memory.
        """)

    static func cloudModel(in models: [ModelDescriptor]) -> ModelDescriptor? {
        let cloud = models.filter { $0.source == .anyrouter && $0.isInstalled }
        return cloud.first { $0.id == ModelDescriptor.autoRouterID } ?? cloud.first
    }

    static func isDeviceReply(modelID: String?) -> Bool {
        modelID.map { !$0.hasPrefix(ModelSource.anyrouter.rawValue + "/") } ?? false
    }

    static func confirmTitle(for model: ModelDescriptor) -> String {
        String(localized: "Ask \(model.shortName)")
    }
}
