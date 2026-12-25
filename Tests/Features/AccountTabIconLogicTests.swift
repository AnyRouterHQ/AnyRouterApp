import Foundation
import Testing
@testable import AnyRouter

struct AccountTabIconLogicTests {
    @Test func theSettingsTabShowsTheAccountOnlyWhileThereIsOne() {
        var summary = AccountSummary(displayName: "Ada Lovelace")
        #expect(AccountTabIconLogic.icon(.signedOut, summary) == .gear)
        #expect(AccountTabIconLogic.icon(.signedIn, nil) == .gear, "nobody's initials until the name is known")
        #expect(AccountTabIconLogic.icon(.signedIn, summary) == .person(initials: "AL", picture: nil))
        summary.avatarURL = URL(string: "https://example.com/a.png")
        #expect(AccountTabIconLogic.icon(.signingIn, summary) == .person(initials: "AL", picture: summary.avatarURL))
    }

    @MainActor @Test func theAccountsPictureIsReadWithoutAWebCache() {
        #expect(AccountTabIcon.session.configuration.urlCache == nil, "it would stay there after a sign-out")
    }
}
