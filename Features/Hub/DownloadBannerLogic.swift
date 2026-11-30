import Foundation

/// What the shell shows while a model download is running. Derived from download states. A paused or failed
/// download is not shown: nothing is moving, so the rest of the app needs no reminder.
struct DownloadBanner: Equatable, Sendable {
    var title: String
    var detail: String
}

enum DownloadBannerLogic {
    struct Item: Equatable, Sendable {
        var name: String
        var state: DownloadState
    }

    static func banner(_ items: [Item]) -> DownloadBanner? {
        let running = items.filter(\.isRunning)
        guard let first = running.first else { return nil }
        if running.count > 1 {
            return DownloadBanner(title: "Downloading \(running.count) models", detail: "You can keep using the app")
        }
        switch first.state {
        case .verifying:
            return DownloadBanner(title: "Checking \(first.name)", detail: "You can keep using the app")
        case .downloading(let progress):
            return DownloadBanner(title: "Downloading \(first.name)", detail: HubLogic.percent(progress))
        default:
            return nil
        }
    }
}

private extension DownloadBannerLogic.Item {
    var isRunning: Bool {
        switch state {
        case .downloading, .verifying: true
        default: false
        }
    }
}
