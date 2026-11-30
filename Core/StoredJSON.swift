import Foundation

/// One decode of a stored JSON blob, reused while the bytes are unchanged.
final class DecodedBlobs {
    var slots: [String: (data: Data, value: Any)] = [:]
}

enum StoredJSON {
    /// How many times a blob was actually decoded. Tests reset it.
    nonisolated(unsafe) static var decodes = 0

    static func value<T: Decodable>(_ type: T.Type, data: Data?, cache: DecodedBlobs, key: String) -> T? {
        guard let data else {
            cache.slots[key] = nil
            return nil
        }
        if let hit = cache.slots[key], hit.data == data {
            return hit.value as? T
        }
        decodes += 1
        guard let decoded = try? JSONDecoder().decode(T.self, from: data) else {
            cache.slots[key] = nil
            return nil
        }
        cache.slots[key] = (data, decoded)
        return decoded
    }
}
