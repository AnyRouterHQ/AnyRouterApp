import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct ThreadActionsTests {
    private func context() throws -> ModelContext {
        ModelContext(try ModelContainer.anyRouter(inMemory: true))
    }

    @Test func togglePinFlipsAndRestores() {
        let thread = ThreadRecord(title: "A")
        ThreadActions.togglePin(thread)
        #expect(thread.isPinned)
        ThreadActions.togglePin(thread)
        #expect(!thread.isPinned)
    }

    @Test func renameTrimsAndBlankKeepsOldTitle() {
        let thread = ThreadRecord(title: "Old")
        ThreadActions.rename(thread, to: "  New  ")
        #expect(thread.title == "New")
        ThreadActions.rename(thread, to: "   ")
        #expect(thread.title == "New")
    }

    @Test func renameMakesTheTitleTheUsersAndABlankNameDoesNot() {
        let thread = ThreadRecord(title: "Old")
        thread.titleSource = .firstMessage
        ThreadActions.rename(thread, to: "   ")
        #expect(thread.titleSource == .firstMessage, "a blank name changes nothing")
        ThreadActions.rename(thread, to: "Mine")
        #expect(thread.titleSource == .user)
    }

    /// A deleted chat takes its unpublished artifacts and their files; a published one stays for the Artifacts list.
    @Test func deletingAChatDeletesItsUnpublishedArtifactsOnly() throws {
        let context = try context()
        let files = ArtifactFiles(root: makeTempDirectory())
        let thread = ThreadRecord(title: "A")
        context.insert(thread)
        let reply = MessageRecord(role: .assistant, content: "Made two.")
        thread.messages.append(reply)
        let draft = ArtifactRecord(title: "Draft", entryPath: "index.html", filePaths: ["index.html"])
        let published = ArtifactRecord(title: "Live", entryPath: "index.html", filePaths: ["index.html"])
        published.remoteID = "k3Vx9TqLm2Ab7Zcd"
        for artifact in [draft, published] {
            context.insert(artifact)
            artifact.message = reply
            try files.write("<p>x</p>", to: "index.html", in: artifact.localID)
        }
        try context.save()
        ThreadActions.delete(thread, in: context, artifacts: files)
        try context.save()
        let left = try context.fetch(FetchDescriptor<ArtifactRecord>())
        #expect(left.map(\.localID) == [published.localID])
        #expect(files.data(of: "index.html", in: draft.localID) == nil)
        #expect(files.data(of: "index.html", in: published.localID) != nil)
    }

    @Test func deleteAllConversationsDeletesEveryArtifactOnTheDevice() throws {
        let context = try context()
        let files = ArtifactFiles(root: makeTempDirectory().appending(path: "Artifacts"))
        let artifact = ArtifactRecord(title: "Live", entryPath: "index.html", filePaths: ["index.html"])
        artifact.remoteID = "k3Vx9TqLm2Ab7Zcd"
        context.insert(artifact)
        try files.write("<p>x</p>", to: "index.html", in: artifact.localID)
        try context.save()
        ThreadActions.deleteAll(in: context, artifacts: files)
        #expect(try context.fetch(FetchDescriptor<ArtifactRecord>()).isEmpty)
        #expect(files.data(of: "index.html", in: artifact.localID) == nil)
    }

    @Test func deleteAllConversationsRemovesTheSavedPreviewPages() throws {
        let context = try context()
        let previews = ArtifactPreviewCache(root: makeTempDirectory().appending(path: "ArtifactPreviews"))
        previews.store(Data("<p>private</p>".utf8), for: "k3Vx9TqLm2Ab7Zcd")
        ThreadActions.deleteAll(in: context, previews: previews)
        #expect(previews.page(of: "k3Vx9TqLm2Ab7Zcd") == nil)
    }

    @Test func deleteAllConversationsRemovesTheFilesOfChatsButNotThoseOfABot() throws {
        let base = makeTempDirectory()
        let folders = WorkspaceFolders(base: { base })
        let ofChats = try folders.chats().appending(path: "notes.txt"), ofBot = try folders.bot("a").appending(path: "notes.txt")
        for file in [ofChats, ofBot] { try Data("x".utf8).write(to: file) }
        ThreadActions.deleteAll(in: try context(), folders: folders)
        #expect(!FileManager.default.fileExists(atPath: ofChats.path))
        #expect(FileManager.default.fileExists(atPath: ofBot.path))
    }

    @Test func deleteRemovesOnlyThatThread() throws {
        let context = try context()
        let a = ThreadRecord(title: "A"), b = ThreadRecord(title: "B")
        context.insert(a); context.insert(b)
        ThreadActions.delete(a, in: context)
        let titles = try context.fetch(FetchDescriptor<ThreadRecord>()).map(\.title)
        #expect(titles == ["B"])
    }

    /// A reply that is still held must say that it is gone before anything saves.
    @Test func deletingAChatDeletesItsMessagesAtOnce() throws {
        let context = try context()
        let thread = ThreadRecord(title: "A")
        context.insert(thread)
        let reply = MessageRecord(role: .assistant, content: "hi")
        thread.messages.append(reply)
        try context.save()
        ThreadActions.delete(thread, in: context)
        #expect(ChatViewModel.isGone(reply))
        #expect(try context.fetch(FetchDescriptor<MessageRecord>()).isEmpty)
    }

    @Test func deleteAllRemovesThreadsAndTheirMessages() throws {
        let context = try context()
        let thread = ThreadRecord(title: "A")
        context.insert(thread)
        thread.messages.append(MessageRecord(role: .user, content: "hi"))
        try context.save()
        ThreadActions.deleteAll(in: context)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<ThreadRecord>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<MessageRecord>()).isEmpty)
    }

    @Test func deleteAllEmptiesAChannelAndKeepsIt() throws {
        let context = try context()
        let channel = ChannelRecord(name: "Trip", topic: "", leadID: "a")
        let request = ChannelRequestRecord(channelID: channel.id, questionID: UUID())
        context.insert(channel)
        context.insert(request)
        context.insert(ChannelTaskRecord(requestID: request.id, kind: .part, position: 0, ownerID: "a"))
        try context.save()
        ThreadActions.deleteAll(in: context)
        #expect(try context.fetch(FetchDescriptor<ChannelRequestRecord>()).isEmpty, "it would show work for a message that is gone")
        #expect(try context.fetch(FetchDescriptor<ChannelTaskRecord>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<ChannelRecord>()).map(\.name) == ["Trip"])
    }
}
