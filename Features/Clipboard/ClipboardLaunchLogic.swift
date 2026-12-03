import Foundation

protocol PasteboardProbe: Sendable {
    var changeCount: Int { get }
    var hasStrings: Bool { get }
    var hasURLs: Bool { get }
    var hasImages: Bool { get }
    func hasProbableWebURL() async -> Bool
}

extension PasteboardProbe {
    var hasURLs: Bool { false }
    var hasImages: Bool { false }
    func hasProbableWebURL() async -> Bool { false }
}

enum ClipboardKind: String, Equatable, Sendable {
    case text, link, image

    var title: String {
        switch self {
        case .text: "Clipboard Paste"
        case .link: "Copied link"
        case .image: "Copied image"
        }
    }

    var symbol: String {
        switch self {
        case .text: "doc.on.clipboard"
        case .link: "link"
        case .image: "photo"
        }
    }
}

enum ClipboardLaunchLogic {
    static func shouldOffer(changeCount: Int, lastSeen: Int?, hasStrings: Bool, composerEmpty: Bool) -> Bool {
        hasStrings && composerEmpty && changeCount != lastSeen
    }

    static func kind(hasStrings: Bool, hasURLs: Bool, hasImages: Bool) -> ClipboardKind? {
        if hasImages { return .image }
        if hasURLs { return .link }
        return hasStrings ? .text : nil
    }
}
