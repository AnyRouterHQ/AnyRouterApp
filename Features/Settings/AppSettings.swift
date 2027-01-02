import Foundation
import Observation
import SwiftUI
import UIKit

@MainActor @Observable
final class AppSettings {
    enum Appearance: String, CaseIterable, Identifiable, Sendable {
        case system, light, dark
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var userInterfaceStyle: UIUserInterfaceStyle {
            switch self {
            case .system: .unspecified
            case .light: .light
            case .dark: .dark
            }
        }
    }

    private enum Key {
        static let temperature = "settings.temperature"
        static let topP = "settings.topP"
        static let maxTokens = "settings.maxTokens"
        static let systemPrompt = "settings.systemPrompt"
        static let appearance = "settings.appearance"
        static let haptics = "settings.haptics"
        static let showKeyboard = "settings.showKeyboardOnLaunch"
        static let shareDiagnostics = "settings.shareDiagnostics"
        static let cloudSharingAccepted = "settings.cloudSharingAccepted"
        static let appleCloudAccepted = "settings.appleCloudAccepted"
        static let diagnosticsAsked = "settings.diagnosticsAsked"
        static let showResponseDetails = "settings.showResponseDetails"
        static let replyTextStep = "settings.replyTextStep"
        static let replyFont = "settings.replyFont"
        static let newChatDelay = "settings.newChatDelay"
        static let newChatDelayMigrated = "settings.newChatDelayMigrated"
        static let backgroundedAt = "settings.backgroundedAt"
        static let everythingID = "settings.everythingID"
        static let useMemory = "settings.useMemory"
        static let saveMemoriesAutomatically = "settings.saveMemoriesAutomatically"
        static let deviceMemoriesInCloudChats = "settings.deviceMemoriesInCloudChats"
    }

    nonisolated static let onDeviceToolsKey = "settings.onDeviceTools"

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        Self.migrateNewChatDelay(defaults)
    }

    /// "Start a new chat after" used to default to one minute. A stored one minute is that old default, not a choice
    /// (the picker writes whatever row is tapped), so once it is dropped and the new default, Never, applies.
    /// A one minute chosen after this stays.
    nonisolated static func migrateNewChatDelay(_ defaults: UserDefaults) {
        guard !defaults.bool(forKey: Key.newChatDelayMigrated) else { return }
        if defaults.string(forKey: Key.newChatDelay) == NewChatDelay.oneMinute.rawValue {
            defaults.removeObject(forKey: Key.newChatDelay)
        }
        defaults.set(true, forKey: Key.newChatDelayMigrated)
    }

    /// Tools for models that run on this device (llama.cpp and MLX). On until the person turns it off; such a model is
    /// offered four tools at most (`ToolProfile.compact`), so the list fits its small context.
    var onDeviceTools: Bool {
        get { access(keyPath: \.onDeviceTools); return Self.onDeviceToolsOn(defaults: defaults) }
        set { withMutation(keyPath: \.onDeviceTools) { defaults.set(newValue, forKey: Self.onDeviceToolsKey) } }
    }

    nonisolated static func onDeviceToolsOn(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: onDeviceToolsKey) as? Bool ?? true
    }

    var temperature: Double {
        get { access(keyPath: \.temperature); return defaults.object(forKey: Key.temperature) as? Double ?? 0.7 }
        set { withMutation(keyPath: \.temperature) { defaults.set(newValue, forKey: Key.temperature) } }
    }

    var topP: Double {
        get { access(keyPath: \.topP); return defaults.object(forKey: Key.topP) as? Double ?? 0.95 }
        set { withMutation(keyPath: \.topP) { defaults.set(newValue, forKey: Key.topP) } }
    }

    var maxTokens: Int {
        get { access(keyPath: \.maxTokens); return defaults.integer(forKey: Key.maxTokens) }
        set { withMutation(keyPath: \.maxTokens) { defaults.set(newValue, forKey: Key.maxTokens) } }
    }

    var systemPrompt: String {
        get { access(keyPath: \.systemPrompt); return defaults.string(forKey: Key.systemPrompt) ?? "" }
        set { withMutation(keyPath: \.systemPrompt) { defaults.set(newValue, forKey: Key.systemPrompt) } }
    }

    var appearance: Appearance {
        get {
            access(keyPath: \.appearance)
            return defaults.string(forKey: Key.appearance).flatMap(Appearance.init(rawValue:)) ?? .system
        }
        set { withMutation(keyPath: \.appearance) { defaults.set(newValue.rawValue, forKey: Key.appearance) } }
    }

    var haptics: Bool {
        get { access(keyPath: \.haptics); return defaults.object(forKey: Key.haptics) as? Bool ?? true }
        set { withMutation(keyPath: \.haptics) { defaults.set(newValue, forKey: Key.haptics) } }
    }

    /// True while the one-time "Help improve AnyRouter?" alert should show. Not stored: it is set after the first good chat.
    var isAskingDiagnostics = false

    var diagnosticsAsked: Bool {
        get { access(keyPath: \.diagnosticsAsked); return defaults.bool(forKey: Key.diagnosticsAsked) }
        set { withMutation(keyPath: \.diagnosticsAsked) { defaults.set(newValue, forKey: Key.diagnosticsAsked) } }
    }

    func noteSuccessfulChat(configured: Bool = Diagnostics.isConfigured) {
        if DiagnosticsConfig.shouldAskToShare(configured: configured, asked: diagnosticsAsked) {
            isAskingDiagnostics = true
        }
    }

    func answerDiagnostics(share: Bool) {
        shareDiagnostics = share
        diagnosticsAsked = true
        isAskingDiagnostics = false
    }

    /// "Share anonymous diagnostics". Off until the user says yes, even when this build has a Sentry DSN.
    var shareDiagnostics: Bool {
        get { access(keyPath: \.shareDiagnostics); return Self.sharesDiagnostics(defaults: defaults) }
        set { withMutation(keyPath: \.shareDiagnostics) { defaults.set(newValue, forKey: Key.shareDiagnostics) } }
    }

    nonisolated static func sharesDiagnostics(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: Key.shareDiagnostics) as? Bool ?? false
    }

    var cloudSharingAccepted: Bool {
        get { access(keyPath: \.cloudSharingAccepted); return defaults.bool(forKey: Key.cloudSharingAccepted) }
        set { withMutation(keyPath: \.cloudSharingAccepted) { defaults.set(newValue, forKey: Key.cloudSharingAccepted) } }
    }

    /// The same answer for Apple Intelligence (Cloud), whose messages go to Apple.
    var appleCloudAccepted: Bool {
        get { access(keyPath: \.appleCloudAccepted); return defaults.bool(forKey: Key.appleCloudAccepted) }
        set { withMutation(keyPath: \.appleCloudAccepted) { defaults.set(newValue, forKey: Key.appleCloudAccepted) } }
    }

    var showKeyboardOnLaunch: Bool {
        get { access(keyPath: \.showKeyboardOnLaunch); return defaults.bool(forKey: Key.showKeyboard) }
        set { withMutation(keyPath: \.showKeyboardOnLaunch) { defaults.set(newValue, forKey: Key.showKeyboard) } }
    }

    var showResponseDetails: Bool {
        get { access(keyPath: \.showResponseDetails); return defaults.object(forKey: Key.showResponseDetails) as? Bool ?? true }
        set { withMutation(keyPath: \.showResponseDetails) { defaults.set(newValue, forKey: Key.showResponseDetails) } }
    }

    var replyTextStep: Int {
        get { access(keyPath: \.replyTextStep); return ReplyText.clamped(defaults.integer(forKey: Key.replyTextStep)) }
        set { withMutation(keyPath: \.replyTextStep) { defaults.set(ReplyText.clamped(newValue), forKey: Key.replyTextStep) } }
    }

    var replyFont: ReplyFont {
        get {
            access(keyPath: \.replyFont)
            return defaults.string(forKey: Key.replyFont).flatMap(ReplyFont.init(rawValue:)) ?? .system
        }
        set { withMutation(keyPath: \.replyFont) { defaults.set(newValue.rawValue, forKey: Key.replyFont) } }
    }

    /// How long the app can stay in the background before it opens on a new chat. Never by default: switching apps and
    /// coming back keeps the open conversation.
    var newChatDelay: NewChatDelay {
        get {
            access(keyPath: \.newChatDelay)
            return defaults.string(forKey: Key.newChatDelay).flatMap(NewChatDelay.init(rawValue:)) ?? .standard
        }
        set { withMutation(keyPath: \.newChatDelay) { defaults.set(newValue.rawValue, forKey: Key.newChatDelay) } }
    }

    /// When the app last went to the background. Kept on disk so a quit and relaunch counts as time away too.
    var lastBackgroundedAt: Date? {
        get { access(keyPath: \.lastBackgroundedAt); return defaults.object(forKey: Key.backgroundedAt) as? Date }
        set { withMutation(keyPath: \.lastBackgroundedAt) { defaults.set(newValue, forKey: Key.backgroundedAt) } }
    }

    /// The chat that Everything is. Every window has the same one.
    var everythingID: UUID? {
        get { access(keyPath: \.everythingID); return defaults.string(forKey: Key.everythingID).flatMap(UUID.init(uuidString:)) }
        set { withMutation(keyPath: \.everythingID) { defaults.set(newValue?.uuidString, forKey: Key.everythingID) } }
    }

    var useMemory: Bool {
        get { access(keyPath: \.useMemory); return defaults.object(forKey: Key.useMemory) as? Bool ?? true }
        set { withMutation(keyPath: \.useMemory) { defaults.set(newValue, forKey: Key.useMemory) } }
    }

    var saveMemoriesAutomatically: Bool {
        get { access(keyPath: \.saveMemoriesAutomatically); return defaults.object(forKey: Key.saveMemoriesAutomatically) as? Bool ?? true }
        set { withMutation(keyPath: \.saveMemoriesAutomatically) { defaults.set(newValue, forKey: Key.saveMemoriesAutomatically) } }
    }

    var deviceMemoriesInCloudChats: Bool {
        get { access(keyPath: \.deviceMemoriesInCloudChats); return defaults.bool(forKey: Key.deviceMemoriesInCloudChats) }
        set { withMutation(keyPath: \.deviceMemoriesInCloudChats) { defaults.set(newValue, forKey: Key.deviceMemoriesInCloudChats) } }
    }

    var generationParams: GenerationParams {
        GenerationParams(temperature: temperature, topP: topP, maxTokens: maxTokens > 0 ? maxTokens : nil)
    }

    func resetGenerationDefaults() {
        temperature = 0.7
        topP = 0.95
        maxTokens = 0
        systemPrompt = ""
    }
}
