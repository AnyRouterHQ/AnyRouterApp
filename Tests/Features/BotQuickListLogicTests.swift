import Foundation
import Testing
import UIKit
@testable import AnyRouter

struct BotQuickListLogicTests {
    private func row(_ id: String, _ status: AgentListLogic.Status, date: TimeInterval = 0) -> AgentListLogic.Row {
        AgentListLogic.Row(id: id, name: id.capitalized, status: status, line: "line of \(id)", date: Date(timeIntervalSince1970: date))
    }

    @Test func botsThatNeedTheUserComeFirstAndSayWhy() {
        let entries = BotQuickListLogic.entries([
            row("news", .idle, date: 9), row("rest", .paused), row("prices", .failed(.other), date: 1), row("trip", .waiting),
        ])
        #expect(entries.map(\.id) == ["trip", "prices", "news", "rest"])
        #expect(entries.map(\.note) == ["line of trip", "line of prices", nil, nil])
        #expect(entries.first?.name == "Trip")
    }

    @Test func theListIsShortAndEmptyWithoutBots() {
        #expect(BotQuickListLogic.entries([]).isEmpty)
        let many = (0..<20).map { row("bot\($0)", .idle) }
        #expect(BotQuickListLogic.entries(many).count == BotQuickListLogic.limit)
    }

    /// A name that iOS does not have would leave the tab without a picture.
    @Test func theBotSymbolExists() {
        #expect(UIImage(systemName: RootTab.bots.systemImage) != nil)
    }
}
