import Foundation
import Photos

/// The live photo library. It reads each match's date, size and kind and keeps nothing of the picture. The Simulator has
/// no library the tests can rely on, so `FindPhotosTool` runs on a fake in tests.
struct PhotoKitLibrary: PhotoLibrarySearching {
    func search(_ query: PhotoQuery) async throws -> PhotoSearchResult {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = Self.predicate(for: query)
        let assets = PHAsset.fetchAssets(with: options)
        let hits = (0..<min(assets.count, query.limit)).map { Self.hit(for: assets.object(at: $0)) }
        return PhotoSearchResult(hits: hits, total: assets.count)
    }

    private static func predicate(for query: PhotoQuery) -> NSPredicate {
        var clauses: [NSPredicate] = []
        if let from = query.from { clauses.append(NSPredicate(format: "creationDate >= %@", from as NSDate)) }
        if let before = query.before { clauses.append(NSPredicate(format: "creationDate < %@", before as NSDate)) }
        if query.favoritesOnly { clauses.append(NSPredicate(format: "favorite == YES")) }
        let image = Int(PHAssetMediaType.image.rawValue)
        let special = Int(PHAssetMediaSubtype.photoScreenshot.rawValue | PHAssetMediaSubtype.photoLive.rawValue | PHAssetMediaSubtype.photoPanorama.rawValue)
        switch query.kind {
        case .photo: clauses.append(NSPredicate(format: "mediaType == %d AND (mediaSubtypes & %d) == 0", image, special))
        case .video: clauses.append(NSPredicate(format: "mediaType == %d", Int(PHAssetMediaType.video.rawValue)))
        case .screenshot: clauses.append(subtype(.photoScreenshot))
        case .live: clauses.append(subtype(.photoLive))
        case .panorama: clauses.append(subtype(.photoPanorama))
        case nil: break
        }
        return NSCompoundPredicate(andPredicateWithSubpredicates: clauses)
    }

    private static func subtype(_ subtype: PHAssetMediaSubtype) -> NSPredicate {
        NSPredicate(format: "mediaType == %d AND (mediaSubtypes & %d) != 0", Int(PHAssetMediaType.image.rawValue), Int(subtype.rawValue))
    }

    private static func hit(for asset: PHAsset) -> PhotoHit {
        let kind: PhotoQuery.Kind
        if asset.mediaType == .video {
            kind = .video
        } else if asset.mediaSubtypes.contains(.photoScreenshot) {
            kind = .screenshot
        } else if asset.mediaSubtypes.contains(.photoLive) {
            kind = .live
        } else if asset.mediaSubtypes.contains(.photoPanorama) {
            kind = .panorama
        } else {
            kind = .photo
        }
        return PhotoHit(
            date: asset.creationDate, kind: kind, width: asset.pixelWidth, height: asset.pixelHeight,
            duration: asset.duration, isFavorite: asset.isFavorite)
    }
}
