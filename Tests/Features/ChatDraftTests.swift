import Foundation
import SwiftData
import Testing
@testable import AnyRouter

struct TempDrafts {
    let store = ChatDraftStore(root: FileManager.default.temporaryDirectory.appending(path: "drafts-\(UUID().uuidString)", directoryHint: .isDirectory))

    func cleanup() { store.removeAll() }
}

struct ChatDraftStoreTests {
    @Test func eachChatKeepsItsOwnDraft() {
        let temp = TempDrafts()
        defer { temp.cleanup() }
        let (a, b) = (UUID(), UUID())
        temp.store.save(ChatDraft(text: "Buy bread", presetSkill: "shop"), for: a)
        temp.store.save(ChatDraft(text: "More salt", mentions: [.preset(presetID: "p")]), for: b)
        #expect(temp.store.draft(for: a) == ChatDraft(text: "Buy bread", presetSkill: "shop"))
        #expect(temp.store.draft(for: b)?.text == "More salt" && temp.store.draft(for: b)?.mentions == [.preset(presetID: "p")])
        #expect(temp.store.draft(for: UUID()) == nil)
    }

    @Test func aDraftWithNothingInItIsRemoved() {
        let temp = TempDrafts()
        defer { temp.cleanup() }
        let chat = UUID()
        temp.store.save(ChatDraft(text: "Buy bread"), for: chat)
        temp.store.save(ChatDraft(text: " \n"), for: chat)
        #expect(temp.store.draft(for: chat) == nil)
    }

    @Test func newChatShowsTheUnsentNewChatWrittenLast() throws {
        let temp = TempDrafts()
        defer { temp.cleanup() }
        #expect(temp.store.unsentNewChat() == nil, "nothing was ever saved")
        let (older, newer, thread) = (UUID(), UUID(), UUID())
        temp.store.save(ChatDraft(text: "one", isNewChat: true), for: older)
        temp.store.save(ChatDraft(text: "two", isNewChat: true), for: newer)
        temp.store.save(ChatDraft(text: "in a chat that has messages"), for: thread)
        let files = try FileManager.default.contentsOfDirectory(at: temp.store.root, includingPropertiesForKeys: nil)
        for file in files where file.lastPathComponent.hasPrefix(older.uuidString) {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60)], ofItemAtPath: file.path)
        }
        try Data("x".utf8).write(to: temp.store.root.appending(path: "notes.txt"))
        #expect(temp.store.unsentNewChat() == newer)
        #expect(temp.store.unsentNewChat(except: [newer]) == older, "another window shows the newer one")
        #expect(temp.store.unsentNewChat(except: [newer, older]) == nil)
    }

    @Test func aStartKeepsTheFilesThatADraftNamesAndRemovesTheOthers() throws {
        let temp = TempDrafts()
        let files = TempAttachments()
        defer { temp.cleanup(); files.cleanup() }
        let (drafted, forgotten) = (try files.attachment(), try files.attachment())
        temp.store.save(ChatDraft(attachments: [drafted]), for: UUID())
        files.store.purgePending { temp.store.attachmentPaths }
        #expect(files.exists(drafted) && !files.exists(forgotten))
    }

    @Test func theAppKeepsDraftsInApplicationSupport() {
        #expect(ChatDraftStore.shared.root.path.hasSuffix("Application Support/drafts"))
    }
}

@MainActor
struct ChatDraftTests {
    @MainActor private struct Rig {
        let context: ModelContext
        let container: ModelContainer
        let registry = ModelRegistry()
        let models: ModelStore
        let drafts = TempDrafts()
        let files = TempAttachments()

        init() async throws {
            container = try ModelContainer.anyRouter(inMemory: true)
            context = ModelContext(container)
            registry.register(ScriptedEngine(chunks: ["ok"]))
            models = ModelStore(registry: registry, defaults: testDefaults())
            await models.refresh()
        }

        func open(_ thread: ThreadRecord? = nil, newChatID: UUID = UUID()) -> ChatViewModel {
            ChatViewModel(thread: thread, newChatID: newChatID, context: context, registry: registry,
                          settings: AppSettings(defaults: testDefaults()), models: models,
                          attachments: files.store, drafts: drafts.store)
        }

        func type(_ text: String, in chat: ChatViewModel) {
            let old = chat.input
            chat.input = text
            chat.inputChanged(from: old, to: text)
        }

        func cleanup() {
            drafts.cleanup()
            files.cleanup()
        }
    }

    @Test func whatIsWrittenIsThereWhenTheNewChatOpensAgain() async throws {
        let rig = try await Rig()
        defer { rig.cleanup() }
        let chat = rig.open()
        #expect(!chat.hasDraft)
        let text = String(repeating: "Buy bread and milk. ", count: 20)
        rig.type(text, in: chat)
        #expect(chat.pasteOffered)
        chat.leave()
        let id = try #require(rig.drafts.store.unsentNewChat())
        let again = rig.open(newChatID: id)
        #expect(again.input == text && again.hasDraft && again.id == chat.id)
        again.inputChanged(from: "", to: text)
        #expect(!again.pasteOffered, "a draft that comes back is not a paste")
        chat.comeBack()
        chat.inputChanged(from: "", to: text)
        #expect(!chat.pasteOffered, "nor is one of a chat that was still open")
    }

    @Test func anUnsentNewChatKeepsItsModel() async throws {
        let rig = try await Rig()
        defer { rig.cleanup() }
        let chat = rig.open()
        rig.type("Buy bread", in: chat)
        chat.choose(testModel(id: "b"))
        chat.leave()
        #expect(rig.open(newChatID: chat.id).preferredModelID == "b")
        #expect(rig.open().preferredModelID == nil, "another new chat starts with the default")
    }

    @Test func typingIsSavedOnItsOwnAfterAMoment() async throws {
        let rig = try await Rig()
        defer { rig.cleanup() }
        let chat = rig.open()
        rig.type("Buy", in: chat)
        rig.type("Buy bread", in: chat)
        #expect(await waitUntil { rig.drafts.store.draft(for: chat.id)?.text == "Buy bread" })
    }

    @Test func goingToTheBackgroundSavesAtOnce() async throws {
        let rig = try await Rig()
        defer { rig.cleanup() }
        let chat = rig.open()
        rig.type("Buy bread", in: chat)
        chat.setForeground(false)
        #expect(rig.drafts.store.draft(for: chat.id)?.text == "Buy bread")
    }

    @Test func aSentMessageIsNoDraftAndTheChatKeepsItsId() async throws {
        let rig = try await Rig()
        defer { rig.cleanup() }
        let chat = rig.open()
        rig.type("Buy bread", in: chat)
        chat.saveDraft()
        await chat.send()?.value
        #expect(rig.drafts.store.draft(for: chat.id) == nil && rig.drafts.store.unsentNewChat() == nil)
        #expect(chat.thread?.id == chat.id)

        rig.type("And milk", in: chat)
        chat.leave()
        #expect(rig.drafts.store.unsentNewChat() == nil, "this chat is in the list, New Chat does not show it")
        #expect(rig.open(chat.thread).input == "And milk")
    }

    @Test func filesAndMentionsComeBackAndAFileThatIsGoneDoesNot() async throws {
        let rig = try await Rig()
        defer { rig.cleanup() }
        let chat = rig.open()
        let source = FileManager.default.temporaryDirectory.appending(path: "keys-\(UUID().uuidString).txt")
        try Data("Pick up the keys.".utf8).write(to: source)
        chat.attachFiles([source, source])
        await chat.finishIngesting()
        let plugin = MentionItem(kind: .plugin(sourceID: "exa"), title: "Exa", trailing: "", icon: .symbol("at"))
        chat.addMention(plugin)
        chat.leave()
        let lost = try #require(chat.pending.last)
        rig.files.store.remove(lost)

        let again = rig.open(newChatID: chat.id)
        #expect(again.pending == [chat.pending[0]] && again.mentions.map(\.kind) == [plugin.kind])
        let (mention, file) = (try #require(again.mentions.first), try #require(again.pending.first))
        again.removeMention(mention)
        again.removePending(file)
        #expect(rig.drafts.store.draft(for: chat.id) == nil, "nothing is left to keep")
    }

    @Test func deletingAChatDeletesItsDraftAndTheFilesOfIt() async throws {
        let rig = try await Rig()
        defer { rig.cleanup() }
        let thread = ThreadRecord(title: "Shopping")
        rig.context.insert(thread)
        try rig.context.save()
        let file = try rig.files.attachment()
        rig.drafts.store.save(ChatDraft(text: "x", attachments: [file]), for: thread.id)
        let chat = rig.open(thread)
        ThreadActions.delete(thread, in: rig.context, files: rig.files.store, drafts: rig.drafts.store)
        #expect(!rig.files.exists(file))
        rig.type("y", in: chat)
        chat.leave()
        #expect(rig.drafts.store.draft(for: chat.id) == nil, "leaving the deleted chat does not write it again")
    }

    @Test func aRequestToOpenANewChatKeepsWhatIsWrittenThere() async throws {
        let rig = try await Rig()
        defer { rig.cleanup() }
        let chat = rig.open()
        rig.type("Buy bread", in: chat)
        #expect(!InboundChatLogic.bringsContent(InboundChat(startsVoice: true)))
        chat.start(InboundChat(), preset: nil)
        #expect(chat.input == "Buy bread" && chat.focusTick == 1)
        let withContent = [InboundChat(text: "a"), InboundChat(presetID: "p"), InboundChat(files: [URL(filePath: "/a")]),
                           InboundChat(readsTextFrom: [URL(filePath: "/a")])]
        #expect(withContent.allSatisfy(InboundChatLogic.bringsContent))
    }
}
