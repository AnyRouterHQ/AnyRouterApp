import Foundation
import SwiftData

/// Who can open a published artifact (https://anyrouter.dev/artifacts.md, Visibility). A publish from the app is private.
enum ArtifactVisibility: String, Codable, Sendable, CaseIterable {
    case `private`, unlisted, `public`
}

@Model
final class ArtifactRecord {
    @Attribute(.unique) var localID: UUID
    var title: String
    var entryPath: String
    var filePaths: [String] = []
    var revision = 1
    var createdAt: Date
    var updatedAt: Date
    var remoteID: String?
    var remoteVersion: Int?
    var visibilityRaw: String?
    var message: MessageRecord?

    init(localID: UUID = UUID(), title: String, entryPath: String, filePaths: [String], createdAt: Date = Date()) {
        self.localID = localID
        self.title = title
        self.entryPath = entryPath
        self.filePaths = filePaths
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    /// A saved entry always has a kind (`ArtifactPaths` checks it); one published from elsewhere may not, and shows as code.
    var kind: ArtifactKind { ArtifactKind.of(entryPath: entryPath) ?? .code }

    var visibility: ArtifactVisibility? {
        get { visibilityRaw.flatMap(ArtifactVisibility.init(rawValue:)) }
        set { visibilityRaw = newValue?.rawValue }
    }

    var url: URL? { remoteID.flatMap { URL(string: "https://anyrouter.dev/a/\($0)") } }
}
