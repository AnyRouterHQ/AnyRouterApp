import Foundation
import SwiftUI
import Testing
@testable import AnyRouter

struct EarlierMessagesTests {
    private let ids = (0..<200).map { _ in UUID() }

    @Test func aLongChatOpensWithItsNewestMessagesAndAShortOneWithAll() {
        #expect(EarlierMessages.start(from: nil, in: ids) == 170)
        #expect(EarlierMessages.start(from: nil, in: Array(ids.prefix(30))) == 0)
        #expect(EarlierMessages.start(from: nil, in: []) == 0)
    }

    /// The oldest row stays when messages are added at the end, or the text above would move with every send.
    @Test func newMessagesPushNothingOutAtTheTop() {
        let start = EarlierMessages.start(from: ids[170], in: ids + [UUID(), UUID()])
        #expect(start == 170)
    }

    @Test func pagesReachTheFirstMessage() {
        var start = EarlierMessages.start(from: nil, in: ids)
        var pages = 0
        while start > 0, pages < 20 {
            start = EarlierMessages.pageBefore(start)
            pages += 1
        }
        #expect(start == 0)
        #expect(pages == 6)
    }

    @Test func aFirstRowThatWasDeletedFallsBackToTheNewestPage() {
        #expect(EarlierMessages.start(from: UUID(), in: ids) == 170)
    }

    @Test func olderMessagesComeByThemselvesOnlyAtRestAtTheTop() {
        #expect(EarlierMessages.loadsByItself(buttonVisible: true, phase: .idle, following: false))
        #expect(!EarlierMessages.loadsByItself(buttonVisible: true, phase: .decelerating, following: false))
        #expect(!EarlierMessages.loadsByItself(buttonVisible: false, phase: .idle, following: false))
        #expect(!EarlierMessages.loadsByItself(buttonVisible: true, phase: .idle, following: true), "a chat that opens")
    }
}
