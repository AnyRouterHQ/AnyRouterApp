import Foundation
import SwiftData

/// One row of `GET /agent/instances`. The list carries no documents, so a summary has its own type: it can say that an
/// agent changed, and nothing can write it over the agent's stored `config` or `metadata`.
struct AgentInstanceSummary: Decodable, Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var updatedAt: Int64
}

/// One persistent agent as `GET /agent/instances/:id` returns it. Timestamps are integer milliseconds since 1970. The
/// auth secret is write-only: it never appears here, only `authConfigured`/`authHint`.
///
/// `config` and `metadata` stay untyped as `JSONValue`, so a field the app does not know yet still decodes and is sent
/// back unchanged.
struct AgentInstanceDTO: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var description: String? = nil
    var icon: String? = nil
    var modelRef: String? = nil
    var status = AgentStatus.active
    var config: [String: JSONValue] = [:]
    var metadata: [String: JSONValue] = [:]
    var authConfigured: Bool = false
    var authHint: String? = nil
    var createdAt: Int64 = 0
    var updatedAt: Int64 = 0

    enum CodingKeys: String, CodingKey {
        case id, name, description, icon, modelRef, status, config, metadata
        case authConfigured, authHint, createdAt, updatedAt
    }
}

extension AgentInstanceDTO {
    /// `config` must be there: a payload without it is a summary, and reading it as an empty document would erase the
    /// agent's setup. The other fields fall back to their defaults. A status this version does not know reads as paused,
    /// the one that runs nothing.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let status = try c.decodeIfPresent(String.self, forKey: .status).map { AgentStatus(rawValue: $0) ?? .paused }
        self.init(
            id: try c.decode(String.self, forKey: .id),
            name: try c.decode(String.self, forKey: .name),
            description: try c.decodeIfPresent(String.self, forKey: .description),
            icon: try c.decodeIfPresent(String.self, forKey: .icon),
            modelRef: try c.decodeIfPresent(String.self, forKey: .modelRef),
            status: status ?? .active,
            config: try c.decode([String: JSONValue].self, forKey: .config),
            metadata: try c.decodeIfPresent([String: JSONValue].self, forKey: .metadata) ?? [:],
            authConfigured: try c.decodeIfPresent(Bool.self, forKey: .authConfigured) ?? false,
            authHint: try c.decodeIfPresent(String.self, forKey: .authHint),
            createdAt: try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0,
            updatedAt: try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0)
    }

    /// The fields a user edits, without the ones the server owns.
    func hasSameContent(as other: AgentInstanceDTO) -> Bool {
        name == other.name && description == other.description && icon == other.icon && modelRef == other.modelRef
            && status == other.status && config == other.config && metadata == other.metadata
    }

    /// `local` and `remote` both started from `base`. A field only one side changed keeps that change; a field both sides
    /// changed goes to the later edit. `config` and `metadata` merge key by key, so a new goal on one device and a new
    /// tool list on another both survive.
    static func merged(base: AgentInstanceDTO, local: AgentInstanceDTO, remote: AgentInstanceDTO) -> AgentInstanceDTO {
        let localIsLater = local.updatedAt > remote.updatedAt
        func pick<T: Equatable>(_ base: T, _ local: T, _ remote: T) -> T {
            if local == base { return remote }
            if remote == base { return local }
            return localIsLater ? local : remote
        }
        func pickKeys(_ path: KeyPath<AgentInstanceDTO, [String: JSONValue]>) -> [String: JSONValue] {
            var result: [String: JSONValue] = [:]
            for key in Set(local[keyPath: path].keys).union(remote[keyPath: path].keys) {
                result[key] = pick(base[keyPath: path][key], local[keyPath: path][key], remote[keyPath: path][key])
            }
            return result
        }
        var result = remote
        result.name = pick(base.name, local.name, remote.name)
        result.description = pick(base.description, local.description, remote.description)
        result.icon = pick(base.icon, local.icon, remote.icon)
        result.modelRef = pick(base.modelRef, local.modelRef, remote.modelRef)
        result.status = pick(base.status, local.status, remote.status)
        result.config = pickKeys(\.config)
        result.metadata = pickKeys(\.metadata)
        return result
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
    var statusRaw: String = "active"
    var configJSON: Data?
    var metadataJSON: Data?
    var authConfigured: Bool
    var authHint: String?
    var createdAt: Date
    /// The last edit: this device's clock for a local edit, the server's time after a sync.
    var updatedAt: Date
    /// Unpushed local create or update. A sync merges into a dirty record instead of overwriting it.
    var isDirty: Bool
    /// Non-nil while a local delete is waiting to reach the server; the record is purged once the server confirms it.
    var deletedAt: Date?
    var lastSyncedAt: Date?
    /// The document as the server last had it, as JSON. Nil until the agent has reached the server.
    var baseJSON: Data?
    /// The AnyRouter account the agent is saved to. Nil for an agent of this device only, `AgentOwner.unclaimed` until the
    /// signed-in account is known. Only a sync of that account reads, sends or deletes anything for it.
    var accountID: String?
    /// The newest `updatedAt` among the memory items read for the agent, on the server's clock. The next read starts there.
    var memorySince: Int64 = 0
    /// When all of the agent's memory was last read, and not only what changed. Nil: never, as long as AnyRouter has the agent.
    /// This device's clock.
    var memoryListedAt: Date?
    /// Deleted memory items that came since a read of the changes last got to the end.
    var memoryDeletes: Int = 0
    /// The user stopped saving the agent and asked for its copy on AnyRouter to be deleted; the server has not confirmed yet.
    var isCopyDeletionPending: Bool = false
    /// When the agent's memory was last tidied on this device. Local only.
    var tidiedAt: Date?
    /// The notes that the last tidy changed or removed, as they were. Local only; see `AgentTidyLogic.Kept`.
    var tidiedNotesJSON: Data?
    var tooLargeEdit: Date?

    init(
        id: String, name: String, detailDescription: String? = nil, icon: String? = nil, modelRef: String? = nil,
        authConfigured: Bool = false, authHint: String? = nil,
        createdAt: Date = Date(), updatedAt: Date = Date(), isDirty: Bool = false, deletedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.detailDescription = detailDescription
        self.icon = icon
        self.modelRef = modelRef
        self.authConfigured = authConfigured
        self.authHint = authHint
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isDirty = isDirty
        self.deletedAt = deletedAt
    }

    /// An unknown raw value reads as paused, the status that runs nothing.
    var status: AgentStatus {
        get { AgentStatus(rawValue: statusRaw) ?? .paused }
        set { statusRaw = newValue.rawValue }
    }

    /// `config`, typed. Writing it keeps the keys this version does not know.
    var setup: AgentConfig {
        get { AgentConfig(document: config) }
        set { config = newValue.document }
    }

    var config: [String: JSONValue] {
        get { configJSON.flatMap { try? JSONDecoder().decode([String: JSONValue].self, from: $0) } ?? [:] }
        set { configJSON = try? JSONEncoder().encode(newValue) }
    }

    var metadata: [String: JSONValue] {
        get { metadataJSON.flatMap { try? JSONDecoder().decode([String: JSONValue].self, from: $0) } ?? [:] }
        set { metadataJSON = try? JSONEncoder().encode(newValue) }
    }

    var base: AgentInstanceDTO? {
        get { baseJSON.flatMap { try? JSONDecoder().decode(AgentInstanceDTO.self, from: $0) } }
        set { baseJSON = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    func makeDTO() -> AgentInstanceDTO {
        AgentInstanceDTO(
            id: id, name: name, description: detailDescription, icon: icon, modelRef: modelRef,
            status: status, config: config, metadata: metadata,
            authConfigured: authConfigured, authHint: authHint,
            createdAt: AgentInstanceClock.millis(from: createdAt),
            updatedAt: AgentInstanceClock.millis(from: updatedAt))
    }

    /// Brings the server's document in. Without a local change the record becomes that document; otherwise the two merge
    /// against what they both started from, and the record stays dirty while it holds something the server does not.
    /// A waiting delete is left waiting.
    func merge(_ remote: AgentInstanceDTO, base: AgentInstanceDTO? = nil, syncedAt: Date = Date()) {
        let local = makeDTO()
        let merged = AgentInstanceDTO.merged(
            base: base ?? self.base ?? (isDirty ? remote : local), local: local, remote: remote)
        name = merged.name
        detailDescription = merged.description
        icon = merged.icon
        modelRef = merged.modelRef
        status = merged.status
        config = merged.config
        metadata = merged.metadata
        authConfigured = remote.authConfigured
        authHint = remote.authHint
        createdAt = AgentInstanceClock.date(fromMillis: remote.createdAt)
        isDirty = !merged.hasSameContent(as: remote)
        if !isDirty { updatedAt = AgentInstanceClock.date(fromMillis: remote.updatedAt) }
        // Merged with another device's changes it may be smaller.
        tooLargeEdit = nil
        self.base = remote
        lastSyncedAt = syncedAt
    }

    static func make(from dto: AgentInstanceDTO, syncedAt: Date = Date()) -> AgentInstanceRecord {
        let record = AgentInstanceRecord(id: dto.id, name: dto.name)
        record.merge(dto, syncedAt: syncedAt)
        return record
    }
}
