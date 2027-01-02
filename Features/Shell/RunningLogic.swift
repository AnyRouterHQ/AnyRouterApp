import Foundation

enum RunningLogic {
    /// The models that answer on this device. Apple's larger model is made by Apple but runs on its servers.
    static func readyHere(_ models: [ModelDescriptor]) -> Int {
        models.filter { $0.isInstalled && $0.source != .anyrouter && $0.id != ApplePCCLogic.modelID }.count
    }

    static func modelsTitle(ready: Int) -> String {
        switch ready {
        case 0: String(localized: "No models yet")
        case 1: String(localized: "1 model ready")
        default: String(localized: "\(ready) models ready")
        }
    }

    static func modelsLine(ready: Int) -> String {
        ready == 0 ? String(localized: "Download one to chat without the network") : String(localized: "Free and private")
    }
}
