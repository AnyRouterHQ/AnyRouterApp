import Foundation

struct CloudModelPrefs: Codable, Equatable, Sendable {
    var starred: [String] = []
    var hidden: Set<String> = []

    func isStarred(_ model: ModelDescriptor) -> Bool { starred.contains(model.wireID) }
    func isHidden(_ model: ModelDescriptor) -> Bool { hidden.contains(model.wireID) }

    /// Starring a hidden model brings it back.
    mutating func toggleStar(_ wireID: String) {
        if let index = starred.firstIndex(of: wireID) {
            starred.remove(at: index)
        } else {
            starred.append(wireID)
            hidden.remove(wireID)
        }
    }

    /// Hiding a starred model takes the star away.
    mutating func hide(_ wireID: String) {
        hidden.insert(wireID)
        starred.removeAll { $0 == wireID }
    }

    mutating func unhide(_ wireID: String) {
        hidden.remove(wireID)
    }

    func hiddenModels(in models: [ModelDescriptor]) -> [ModelDescriptor] {
        models.filter { $0.source == .anyrouter && hidden.contains($0.wireID) }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    func starredCount(in models: [ModelDescriptor]) -> Int {
        models.filter { $0.source == .anyrouter && starred.contains($0.wireID) }.count
    }

    static let defaultsKey = "models.cloudPrefs.v1"

    static func load(from defaults: UserDefaults) -> CloudModelPrefs {
        guard let data = defaults.data(forKey: defaultsKey),
              let prefs = try? JSONDecoder().decode(CloudModelPrefs.self, from: data) else { return CloudModelPrefs() }
        return prefs
    }

    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}
