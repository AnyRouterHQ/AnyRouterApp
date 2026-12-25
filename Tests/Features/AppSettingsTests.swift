import Foundation
import Testing
@testable import AnyRouter

@MainActor
struct AppSettingsTests {
    @Test func defaultsMatchTheContract() {
        let p = AppSettings(defaults: testDefaults()).generationParams
        #expect(p.temperature == 0.7)
        #expect(p.topP == 0.95)
        #expect(p.maxTokens == nil)
    }

    @Test func zeroMaxTokensMeansUnlimitedAndBlankPromptIsDropped() {
        let s = AppSettings(defaults: testDefaults())
        s.maxTokens = 256
        s.systemPrompt = "  Be brief.  "
        #expect(s.generationParams.maxTokens == 256)
        #expect(InstructionsLogic.effective(chat: nil, global: s.systemPrompt) == "Be brief.")
        s.maxTokens = 0
        s.systemPrompt = "   "
        #expect(s.generationParams.maxTokens == nil)
        #expect(InstructionsLogic.effective(chat: nil, global: s.systemPrompt) == nil)
    }

    @Test func hapticsAreOnUntilTurnedOff() {
        let defaults = testDefaults()
        let s = AppSettings(defaults: defaults)
        #expect(s.haptics)
        s.haptics = false
        #expect(!AppSettings(defaults: defaults).haptics)
    }

    @Test func appearanceMapsToWindowInterfaceStyle() {
        #expect(AppSettings.Appearance.system.userInterfaceStyle == .unspecified)
        #expect(AppSettings.Appearance.light.userInterfaceStyle == .light)
        #expect(AppSettings.Appearance.dark.userInterfaceStyle == .dark)
    }

    @Test func keyboardOnLaunchIsOffByDefaultAndPersists() {
        let d = testDefaults()
        #expect(!AppSettings(defaults: d).showKeyboardOnLaunch)
        AppSettings(defaults: d).showKeyboardOnLaunch = true
        #expect(AppSettings(defaults: d).showKeyboardOnLaunch)
    }

    @Test func onDeviceToolsAreOnUntilTurnedOff() {
        let d = testDefaults()
        #expect(AppSettings(defaults: d).onDeviceTools)
        #expect(AppSettings.onDeviceToolsOn(defaults: d))
        AppSettings(defaults: d).onDeviceTools = false
        #expect(!AppSettings(defaults: d).onDeviceTools)
        #expect(!AppSettings.onDeviceToolsOn(defaults: d))
    }

    @Test func valuesPersistInTheirDefaults() {
        let d = testDefaults()
        AppSettings(defaults: d).temperature = 0.2
        AppSettings(defaults: d).appearance = .dark
        let reread = AppSettings(defaults: d)
        #expect(reread.temperature == 0.2)
        #expect(reread.appearance == .dark)
    }
}
