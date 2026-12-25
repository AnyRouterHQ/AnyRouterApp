import Testing
import UIKit
@testable import AnyRouter

struct SettingsDestinationTests {
    @Test func everyDestinationIsListedOnce() {
        let listed: [SettingsDestination] = [.account] + SettingsDestination.Group.allCases.flatMap(\.destinations)
            + SettingsDestination.chatPages + SettingsDestination.aboutPages
        #expect(Set(listed) == Set(SettingsDestination.allCases))
        #expect(listed.count == SettingsDestination.allCases.count)
    }

    @Test func rootRowsAndTheirOrderFitOneScreen() {
        let rows = SettingsDestination.Group.allCases.map { group in group.destinations.map(\.title) }
        #expect(rows == [
            ["On-Device Models", "AnyRouter Models", "Tools", "Chat"], ["Appearance"], ["Privacy", "Diagnostics", "About"],
        ])
        #expect(SettingsDestination.account.title == "Account" && SettingsDestination.account.group == nil)
    }

    @Test func chatAndAboutHoldTheirPages() {
        #expect(SettingsDestination.chatPages.map(\.title)
            == ["Responses", "Presets", "Memory", "Skills", "Chat Behavior", "Shortcuts & Controls"])
        #expect(SettingsDestination.aboutPages == [.terms, .licenses])
        for page in SettingsDestination.chatPages + SettingsDestination.aboutPages { #expect(page.group == nil) }
        #expect(SettingsDestination.about.group == .app)
        #expect(SettingsDestination.chat.group == .models)
    }

    @Test func modelsComeFirstAsLocalThenAnyRouter() {
        #expect(SettingsDestination.localModels.title == "On-Device Models")
        #expect(SettingsDestination.anyRouterModels.title == "AnyRouter Models")
        #expect(SettingsDestination.localModels.group == .models)
    }

    @Test func shortcutsPageNamesEveryEntryPointWithHowToAddIt() {
        let titles = ShortcutsLogic.features.map(\.title)
        #expect(titles == ["Siri and Shortcuts", "Control Center and Lock Screen", "Action Button", "Share sheet", "Read text from a photo"])
        for feature in ShortcutsLogic.features {
            #expect(!feature.summary.isEmpty && !feature.howToAdd.isEmpty && !feature.symbol.isEmpty)
            #expect(feature.id == feature.title)
        }
    }

    @Test func shortcutsPageListsTheSiriPhrasesOfTheAppShortcuts() {
        #expect(ShortcutsLogic.siriPhrases.map(\.phrase) == [
            "Ask AnyRouter", "Fix my English with AnyRouter", "New chat in AnyRouter", "Start voice with AnyRouter",
            "Read text with AnyRouter",
        ])
        for phrase in ShortcutsLogic.siriPhrases {
            #expect(!phrase.action.isEmpty)
            #expect(phrase.id == phrase.phrase)
        }
    }

    @Test func titlesAndIconsAreFilled() {
        for destination in SettingsDestination.allCases {
            #expect(!destination.title.isEmpty)
            #expect(!destination.systemImage.isEmpty)
        }
    }

    @Test func anyRouterModelsShowsTheAnyRouterMarkAndOtherPagesTheirSymbol() {
        #expect(SettingsDestination.anyRouterModels.glyph == .asset(ModelBrand.anyRouterMark))
        #expect(SettingsDestination.localModels.glyph == .symbol("cube"))
    }

    @Test func versionAndDiagnosticsText() {
        #expect(SettingsLogic.versionText(version: "1.2", build: "7") == "1.2 (7)")
        #expect(SettingsLogic.versionText(version: "1.2", build: "7", commit: "abc1234") == "1.2 (7) · abc1234")
        #expect(SettingsLogic.versionText(version: "1.2", build: "7", commit: "") == "1.2 (7)")
        let text = SettingsLogic.diagnostics(version: "1.2", build: "7", system: "26.0")
        #expect(text == "AnyRouter 1.2 (7) · \(SettingsLogic.appCommit)\niOS 26.0")
        #expect(SettingsLogic.diagnosticsTapCount == 7)
    }
}
