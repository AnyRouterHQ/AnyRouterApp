import Foundation
import SwiftData
import Testing
import UIKit
@testable import AnyRouter

struct SlashLogicTests {
    private func words(_ text: String, _ state: SlashLogic.State = .init()) -> [String] {
        SlashLogic.items(for: text, state: state).map(\.trailing)
    }

    @Test func aSlashListsTheSixCommandsAndTypingNarrowsThem() {
        let rows = SlashLogic.items(for: "/", state: .init())
        #expect(rows.map(\.title) == ["Model", "Mode", "Context", "Compact", "Voice", "New chat"])
        #expect(rows.map(\.trailing) == ["/model", "/mode", "/context", "/compact", "/voice", "/new"])
        #expect(rows.map(\.detail) == rows.map(\.trailing) && rows.allSatisfy(\.isAvailable))
        #expect(rows.first?.id == "command/model" && rows.first?.forcedSourceID == nil)
        #expect(words("/mo") == ["/model", "/mode"])
        #expect(words("/COMP") == ["/compact"])
        #expect(words("/compact ") == ["/compact"], "autocorrect adds a space")
        #expect(words("/usr/bin").isEmpty && words("/compact the chat").isEmpty, "other text is sent as text")
    }

    @Test func modeListsTheModesInTheSameList() {
        #expect(words("/mode") == ["/model", "/mode"] && SlashLogic.command(in: "/mode") == .mode)
        let rows = SlashLogic.items(for: SlashLogic.modePrefix, state: .init(thinkingEnabled: false))
        #expect(rows.map(\.title) == ["Chat", "Task", "Thinking"])
        #expect(rows.map(\.detail) == ["/mode chat", "/mode task · On", "/mode thinking · Off"])
        #expect(words("/mode t") == ["/mode task", "/mode thinking"])
        #expect(SlashLogic.items(for: "/mode c", state: .init(toolsEnabled: false)).map(\.detail) == ["/mode chat · On"])
    }

    @Test func onlyAWholeCommandRuns() {
        #expect(SlashLogic.command(in: "/compact") == .compact)
        #expect(SlashLogic.command(in: " /New \n") == .new)
        #expect(SlashLogic.command(in: "/mode Task") == .task)
        #expect(SlashLogic.command(in: "/comp") == nil && SlashLogic.command(in: "/compact it") == nil)
        #expect(Set(SlashCommand.allCases.map(\.word)).count == SlashCommand.allCases.count)
    }

    @Test func aCommandThatCannotRunSaysWhy() {
        func reasons(_ state: SlashLogic.State) -> [SlashCommand: String] {
            Dictionary(uniqueKeysWithValues: SlashCommand.allCases.compactMap { command in
                SlashLogic.unavailableReason(command, state: state).map { (command, $0) }
            })
        }
        #expect(reasons(.init()).isEmpty)
        #expect(reasons(.init(hasContext: false, canCompact: false)) == [.context: "No messages yet", .compact: "Nothing to compact yet"])
        #expect(reasons(.init(canCompact: false, isStreaming: true)) == [.compact: "After this reply", .voice: "After this reply"])
        let noTools = ComposerMention.noToolsReason
        #expect(reasons(.init(supportsTools: false)) == [.chat: noTools, .task: noTools], "Mode still has thinking")
        #expect(reasons(.init(supportsTools: false, supportsThinking: false))
            == [.mode: noTools, .chat: noTools, .task: noTools, .thinking: "This model has no thinking switch"])
        #expect(SlashLogic.items(for: "/mode ", state: .init(supportsTools: false, supportsThinking: false)).map(\.isOn) == [nil, nil, nil])
    }

    @Test func voiceOverHearsTheRows() {
        #expect(SlashLogic.announcement(SlashLogic.items(for: "/mo", state: .init())) == "2 commands: Model, Mode")
        #expect(SlashLogic.announcement(SlashLogic.items(for: "/new", state: .init())) == "1 command: New chat")
    }

    @Test func everyRowHasASymbolOfTheSystem() {
        for item in SlashLogic.items(for: "/", state: .init()) + SlashLogic.items(for: "/mode ", state: .init()) {
            guard case .symbol(let name) = item.icon else { Issue.record("\(item.title) has no symbol"); continue }
            #expect(UIImage(systemName: name) != nil, "\(name)")
        }
    }
}

/// A command changes the chat, so only the user's own typing runs one.
@MainActor
struct TypedCommandTests {
    private func emptyChat() throws -> ChatViewModel {
        let registry = ModelRegistry()
        return ChatViewModel(
            thread: nil, context: ModelContext(try ModelContainer.anyRouter(inMemory: true)), registry: registry,
            settings: AppSettings(defaults: testDefaults()), models: ModelStore(registry: registry, defaults: testDefaults()))
    }

    private func change(_ chat: ChatViewModel, to text: String) {
        let old = chat.input
        chat.input = text
        chat.inputChanged(from: old, to: text)
    }

    @Test func whatTheUserTypesIsACommand() throws {
        let chat = try emptyChat()
        change(chat, to: "/")
        #expect(chat.typesCommand)
        change(chat, to: "/compact ")
        #expect(chat.typesCommand, "a word that the keyboard finished")
        change(chat, to: "")
        #expect(!chat.typesCommand)
        change(chat, to: "and/or")
        #expect(!chat.typesCommand)
    }

    @Test func aPastedCommandIsText() throws {
        let chat = try emptyChat()
        change(chat, to: "/compact")
        #expect(!chat.typesCommand)
    }

    @Test func aDictatedCommandIsText() throws {
        let chat = try emptyChat()
        for words in ["/", "/ne", "/new"] {
            let old = chat.input
            chat.dictate(words)
            chat.inputChanged(from: old, to: words)
            #expect(!chat.typesCommand, "dictation writes a few characters at a time, like typing")
        }
        #expect(chat.input == "/new")
        #expect(!chat.pasteOffered)
    }

    @Test func wordsOfTheAppOrOfAModelAreText() throws {
        let chat = try emptyChat()
        chat.fill("/new")
        chat.inputChanged(from: "", to: "/new")
        #expect(!chat.typesCommand, "a Shortcut can fill the field")
        change(chat, to: "")
        chat.fillOffered("/ne")
        chat.inputChanged(from: "", to: "/ne")
        change(chat, to: "/n")
        #expect(!chat.typesCommand, "a follow-up that a model wrote, also after an edit")
    }
}
