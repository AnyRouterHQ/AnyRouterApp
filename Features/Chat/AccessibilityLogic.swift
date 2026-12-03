import Foundation

enum AccessibilityLogic {
    static func replyFinishedAnnouncement(wasStreaming: Bool, isStreaming: Bool, hasContent: Bool, failed: Bool) -> String? {
        guard wasStreaming, !isStreaming, hasContent, !failed else { return nil }
        return "Reply finished"
    }

    static func modelPillValue(name: String?, isLoading: Bool) -> String {
        name ?? (isLoading ? "Loading" : "None chosen")
    }
}
