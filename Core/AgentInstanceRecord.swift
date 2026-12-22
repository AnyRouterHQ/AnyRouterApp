import Foundation
import SwiftData

/// One persistent agent instance as AnyRouter stores it (`/api/v1/agent/instances`). Timestamps are integer
/// milliseconds since 1970. The auth secret is write-only: it never appears here, only `authConfigured`/`authHint`.
///
/// The open-ended documents (`config`, `memory`, `metadata`) stay untyped as `JSONValue`, so a field the app does not
/// know yet still decodes and is sent back unchanged. Missing or null fields fall back to the defaults, so old and new
/// payloads both decode.
struct AgentInstanceDTO: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var description: String? = nil
    var icon: String? = nil
    var modelRef: String? = nil
    var config: [String: JSONValue] = [:]
    /// Normally a JSON array; kept as a whole document so an object-shaped `memory` decodes as well.
    var memory: JSONValue = .array([])
    var metadata: [String: JSONValue] = [:]
    var authConfigured: Bool = false
    var authHint: String? = nil
    var createdAt: Int64 = 0
    var updatedAt: Int64 = 0

    enum CodingKeys: String, CodingKey {
        case id, name, description, icon, modelRef, config, memory, metadata
        case authConfigured, authHint, createdAt, updatedAt
    }
}

extension AgentInstanceDTO {
    /// Stored JSON outlives app versions: a field the server omits (or sends null)
    /// falls back to its default instead of failing the whole decode. Mirrors the
    /// `decodeIfPresent` pattern in ChatAttachment and PromptPreset.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            name: try c.decode(String.self, forKey: .name),
            description: try c.decodeIfPresent(String.self, forKey: .description),
            icon: try c.decodeIfPresent(String.self, forKey: .icon),
            modelRef: try c.decodeIfPresent(String.self, forKey: .modelRef),
            config: try c.decodeIfPresent([String: JSONValue].self, forKey: .config) ?? [:],
            memory: try c.decodeIfPresent(JSONValue.self, forKey: .memory) ?? .array([]),
            metadata: try c.decodeIfPresent([String: JSONValue].self, forKey: .metadata) ?? [:],
            authConfigured: try c.decodeIfPresent(Bool.self, forKey: .authConfigured) ?? false,
            authHint: try c.decodeIfPresent(String.self, forKey: .authHint),
            createdAt: try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0,
            updatedAt: try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0)
    }
}

/// Millisecond <-> `Date` conversion for the agent instance wire timestamps. The record keeps `Date`, as the other
/// SwiftData records do; the DTO keeps the server's integer milliseconds.
enum AgentInstanceClock {
    static func millis(from date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    static func date(fromMillis ms: Int64) -> Date {
        Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
    }
}

/// The local SwiftData copy of an agent instance, plus the sync state the merge layer uses. The JSON documents are
/// stored as encoded blobs, like `AgentRunRecord.stateData`; new fields are all defaulted for lightweight migration.
@Model final class AgentInstanceRecord {
    @Attribute(.unique) var id: String
    var name: String
    var detailDescription: String?
    var icon: String?
    var modelRef: String?
    var configJSON: Data?
    var memoryJSON: Data?
    var metadataJSON: Data?
    var authConfigured: Bool
    var authHint: String?
    var createdAt: Date
    var updatedAt: Date
    /// Unpushed local create/update/delete. A pull preserves and pushes a dirty record instead of overwriting it.
    var isDirty: Bool
    /// Non-nil while a local delete is waiting to reach the server; the record is purged once the server confirms it.
    var deletedAt: Date?
    var lastSyncedAt: Date?

    init(
        id: String, name: String, detailDescription: String? = nil, icon: String? = nil, modelRef: String? = nil,
        configJSON: Data? = nil, memoryJSON: Data? = nil, metadataJSON: Data? = nil,
        authConfigured: Bool = false, authHint: String? = nil,
        createdAt: Date = Date(), updatedAt: Date = Date(),
        isDirty: Bool = false, deletedAt: Date? = nil, lastSyncedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.detailDescription = detailDescription
        self.icon = icon
        self.modelRef = modelRef
        self.configJSON = configJSON
        self.memoryJSON = memoryJSON
        self.metadataJSON = metadataJSON
        self.authConfigured = authConfigured
        self.authHint = authHint
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDirty = isDirty
        self.deletedAt = deletedAt
        self.lastSyncedAt = lastSyncedAt
    }

    var config: [String: JSONValue] {
        get { configJSON.flatMap { try? JSONDecoder().decode([String: JSONValue].self, from: $0) } ?? [:] }
        set { configJSON = try? JSONEncoder().encode(newValue) }
    }

    var memory: JSONValue {
        get { memoryJSON.flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) } ?? .array([]) }
        set { memoryJSON = try? JSONEncoder().encode(newValue) }
    }

    var metadata: [String: JSONValue] {
        get { metadataJSON.flatMap { try? JSONDecoder().decode([String: JSONValue].self, from: $0) } ?? [:] }
        set { metadataJSON = try? JSONEncoder().encode(newValue) }
    }

    func makeDTO() -> AgentInstanceDTO {
        AgentInstanceDTO(
            id: id, name: name, description: detailDescription, icon: icon, modelRef: modelRef,
            config: config, memory: memory, metadata: metadata,
            authConfigured: authConfigured, authHint: authHint,
            createdAt: AgentInstanceClock.millis(from: createdAt),
            updatedAt: AgentInstanceClock.millis(from: updatedAt))
    }

    /// Writes a remote document onto the record and clears local sync state: the server is now the source of truth.
    func apply(_ dto: AgentInstanceDTO, syncedAt: Date = Date()) {
        name = dto.name
        detailDescription = dto.description
        icon = dto.icon
        modelRef = dto.modelRef
        config = dto.config
        memory = dto.memory
        metadata = dto.metadata
        authConfigured = dto.authConfigured
        authHint = dto.authHint
        createdAt = AgentInstanceClock.date(fromMillis: dto.createdAt)
        updatedAt = AgentInstanceClock.date(fromMillis: dto.updatedAt)
        isDirty = false
        deletedAt = nil
        lastSyncedAt = syncedAt
    }

    static func make(from dto: AgentInstanceDTO, syncedAt: Date = Date()) -> AgentInstanceRecord {
        let record = AgentInstanceRecord(id: dto.id, name: dto.name)
        record.apply(dto, syncedAt: syncedAt)
        return record
    }
}
