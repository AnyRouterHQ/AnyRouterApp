import Foundation
import SwiftData

/// A custom decision the person saved as an app. The app is kept as JSON; one that no longer decodes is skipped.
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
