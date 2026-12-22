import Foundation
import SwiftData
import Testing
@testable import AnyRouter

/// What the Bots screens do with the user's bots, on a store that sends nothing.
@MainActor
struct BotScreensTests {
    private let context: ModelContext
    private let store: AgentStore
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    init() throws {
        context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        store = AgentStore(context: context)
    }

    private func makeBot(_ name: String, icon: String? = nil) throws -> AgentInstanceRecord {
        var draft = store.newBotDraft()
        draft.name = name
        if let icon { draft.icon = icon }
        return try store.create(draft, now: now)
    }

    // MARK: - Faces

    @Test func eachNewBotStartsWithAFaceOfItsOwn() throws {
        let bots = try ["One", "Two", "Three"].map { try makeBot($0) }
        #expect(Set(bots.map { store.avatar(of: $0).body }).count == 3)
        #expect(store.faces(besides: bots[0].id).map(\.name).sorted() == ["Three", "Two"], "a bot is not compared with itself")
    }

    /// A face with a shape from a newer version survives an edit of the name.
    @Test func editingABotKeepsAFaceThisVersionCannotDraw() throws {
        let bot = try makeBot("One", icon: "a2.octopus.teal.wide")
        var draft = AgentDraft(bot)
        draft.name = "Uno"
        try store.update(bot.id, with: draft, now: now)
        #expect(bot.icon == "a2.octopus.teal.wide" && store.avatar(of: bot).color == .teal)
    }
}
