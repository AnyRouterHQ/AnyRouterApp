import Foundation

/// What the "Shortcuts & Controls" page lists: the ways to reach AnyRouter from outside the app, each with how to add it.
/// Names match the App Shortcuts, controls and share extension in the repo.
enum ShortcutsLogic {
    struct Feature: Identifiable, Equatable {
        var id: String { title }
        let title: String
        let symbol: String
        let summary: String
        let howToAdd: String
    }

    struct Phrase: Identifiable, Equatable {
        var id: String { phrase }
        let phrase: String
        let action: String
    }

    /// The phrases of `AnyRouterShortcuts` (Features/Inbound/AskAnyRouterIntent.swift), with the app name filled in.
    /// Keep the two lists in the same order when one changes.
    static let siriPhrases: [Phrase] = [
        Phrase(phrase: "Ask AnyRouter", action: "Start a new chat with your text"),
        Phrase(phrase: "Fix my English with AnyRouter", action: "Correct the grammar, spelling and wording of a text"),
        Phrase(phrase: "New chat in AnyRouter", action: "Open a new chat"),
        Phrase(phrase: "Start voice with AnyRouter", action: "Talk to AnyRouter"),
        Phrase(phrase: "Read text with AnyRouter", action: "Read the text in a photo on this device"),
    ]

    static let features: [Feature] = [
        Feature(
            title: "Siri and Shortcuts",
            symbol: "square.stack.3d.up",
            summary: "Ask AnyRouter, Fix my English, New chat, Start voice and Read text work with Siri and Spotlight. Shortcuts also gets Run preset, Summarize, Translate and Ask with model.",
            howToAdd: "Say \"Ask AnyRouter\" to Siri, or open Shortcuts and search for AnyRouter."),
        Feature(
            title: "Control Center and Lock Screen",
            symbol: "switch.2",
            summary: "Controls for New chat, Voice and Paste & fix.",
            howToAdd: "Touch and hold Control Center or the Lock Screen, tap Add a Control, then choose AnyRouter."),
        Feature(
            title: "Action Button",
            symbol: "button.horizontal.top.press",
            summary: "Start a new chat or start voice with one press.",
            howToAdd: "Open the Settings app, tap Action Button, choose Shortcut, then pick New chat or Start voice from AnyRouter."),
        Feature(
            title: "Share sheet",
            symbol: "square.and.arrow.up",
            summary: "Send text, links, PDFs and images from any app to AnyRouter.",
            howToAdd: "Tap Share in an app and choose Ask AnyRouter. If it is missing, tap More and turn it on."),
        Feature(
            title: "Read text from a photo",
            symbol: "text.viewfinder",
            summary: "Read the text in a photo, a scan or a PDF on the device, then copy it, translate it, summarize it or split a bill.",
            howToAdd: "In a chat tap the plus button and choose Read text, or open Paper in Apps. In Shortcuts, add Read Text from Image."),
    ]
}
