import CryptoKit
import Foundation
import Synchronization

/// A photo scaled for a model that reads images, with the sha256 of those bytes as its id. The kept context tells photos
/// apart by the id, so two photos with the same token count never match (agent v2 U13).
struct ScaledPhoto: Equatable, Sendable {
    let data: Data
    let id: String

    init(data: Data) {
        self.data = data
        id = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Scales the photos of a request and keeps those of the last one, so a photo sent again in the next round has the same
/// bytes and the same id. Only the last request's photos are kept.
final class PhotoScaler: Sendable {
    private struct Key: Hashable {
        var attachment: UUID
        var side: Int
    }

    private let last = Mutex<[Key: ScaledPhoto]>([:])

    func photos(_ images: [ChatAttachment], side: Int, store: AttachmentStore) throws -> [ScaledPhoto] {
        let kept = last.withLock { $0 }
        var now: [Key: ScaledPhoto] = [:]
        let photos = try images.map { image in
            let key = Key(attachment: image.id, side: side)
            if let photo = now[key] ?? kept[key] {
                now[key] = photo
                return photo
            }
            guard let data = store.data(for: image), let scaled = ImageProcessing.jpeg(from: data, maxSide: side) else {
                throw GGUFError.imageUnreadable
            }
            let photo = ScaledPhoto(data: scaled)
            now[key] = photo
            return photo
        }
        last.withLock { $0 = now }
        return photos
    }
}
