import Foundation
import SwiftData

@Model
final class SavedDecisionApp {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var appJSON: Data

    init(app: DecisionApp, createdAt: Date = Date()) throws {
        id = UUID()
        self.createdAt = createdAt
        appJSON = try JSONEncoder().encode(app)
    }

    var app: DecisionApp? { try? JSONDecoder().decode(DecisionApp.self, from: appJSON) }
}
