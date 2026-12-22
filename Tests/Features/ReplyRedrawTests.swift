import Observation
import SwiftData
import Testing
import UIKit
@testable import AnyRouter

/// While a reply is written, the rest of the screen stays as it is, and so does a selection in the text.
@MainActor
struct ReplyRedrawTests {
    @Test func aGrowingReplyChangesNothingThatTheListAndTheComposerRead() async throws {
        let script = LiveScript()
        let registry = ModelRegistry()
        registry.register(script)
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let chat = ChatViewModel(
            thread: nil, context: ModelContext(try ModelContainer.anyRouter(inMemory: true)), registry: registry,
            settings: AppSettings(defaults: testDefaults()), models: models)
        let presets = PresetStore(fileURL: FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).json"), builtIns: [])
        chat.input = "Hello"
        chat.send()
        let isAsked = await waitUntil { script.count == 1 }
        try #require(isAsked)
        let reply = try #require(chat.messages.last)
        script.write("What do you want?")
        #expect(await waitUntil { reply.content == "What do you want?" })

        let isChanged = Flag()
        withObservationTracking {
            _ = ChatEvents.make(messages: chat.messages, compactions: chat.compactions)
            _ = (chat.canRegenerate, chat.isStreaming, chat.loadingModelName, chat.statusNote, chat.queue)
            _ = chat.suggestions(presets: presets, clipboardKind: nil, clipboardContent: nil, isDictating: false, mentionPanelOpen: false)
        } onChange: { isChanged.value = true }
        script.write(" And when?")
        #expect(await waitUntil { reply.content == "What do you want? And when?" })
        #expect(!isChanged.value)
        script.finish()
        await chat.finishReplying()
        #expect(isChanged.value, "the end of the reply does redraw them")
    }

    private func selected(_ words: String, in view: UITextView) -> NSRange { (view.text as NSString).range(of: words) }

    @Test func aSelectionStaysWhileTheTextGrowsAfterIt() {
        let (view, coordinator) = (UITextView(), SelectableReplyText.Coordinator())
        coordinator.show(ReplyAttributedText.make("The fast train takes three hours 🚄 and"), in: view)
        view.selectedRange = selected("three hours", in: view)
        for text in ["The fast train takes three hours 🚄 and a **half**", "The fast train takes three hours 🚄 and a **half**.\n\n- one"] {
            let grown = ReplyAttributedText.make(text)
            coordinator.show(grown, in: view)
            #expect(view.selectedRange == selected("three hours", in: view) && view.text == grown.string)
        }
        let bold = view.textStorage.attribute(.font, at: selected("half", in: view).location, effectiveRange: nil) as? UIFont
        #expect(bold?.fontDescriptor.symbolicTraits.contains(.traitBold) == true, "the new end keeps its look")
    }

    @Test func aTextThatChangedInsideTheSelectionIsShownAnew() {
        let (view, coordinator) = (UITextView(), SelectableReplyText.Coordinator())
        coordinator.show(ReplyAttributedText.make("It costs 20 euros"), in: view)
        view.selectedRange = selected("20 euros", in: view)
        coordinator.show(ReplyAttributedText.make("It costs 25 dollars"), in: view)
        #expect(view.text == "It costs 25 dollars")
    }

    @Test func theSharedStartEndsWhereTheLookChanges() {
        let plain = NSAttributedString(string: "one two")
        let marked = NSMutableAttributedString(string: "one two three")
        #expect(ReplyAttributedText.sharedStart(plain, marked) == 7)
        marked.addAttribute(.foregroundColor, value: UIColor.red, range: NSRange(location: 4, length: 3))
        #expect(ReplyAttributedText.sharedStart(plain, marked) == 4)
        #expect(ReplyAttributedText.sharedStart(plain, NSAttributedString(string: "two")) == 0)
    }
}
