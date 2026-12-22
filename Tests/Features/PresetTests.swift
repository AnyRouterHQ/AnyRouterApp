import Foundation
import SwiftData
import Testing
import UIKit
@testable import AnyRouter

@MainActor
struct PresetTests {
    private func sample(_ n: Int) -> [PromptPreset] {
        (0..<n).map { PromptPreset(id: "p\($0)", title: "T\($0)", prompt: "Prompt \($0)",
                                   category: $0.isMultiple(of: 2) ? .learn : .code, symbol: "sparkles") }
    }

    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("presets-\(UUID().uuidString).json")
    }

    @Test func bundledPresetsAreUsable() throws {
        let items = try PresetStore.bundled(bundle: Bundle(for: PresetStore.self))
        #expect(items.count >= 12)
        #expect(Set(items.map(\.id)).count == items.count)
        for item in items {
            #expect(!item.title.trimmingCharacters(in: .whitespaces).isEmpty, "\(item.id) title")
            #expect(item.action != nil || !item.prompt.trimmingCharacters(in: .whitespaces).isEmpty, "\(item.id) prompt")
            #expect(UIImage(systemName: item.symbol) != nil, "\(item.id) symbol \(item.symbol)")
        }
        #expect(Set(items.map(\.category)) == Set(PromptPreset.Category.allCases))
    }

    @Test func categoryFilterAndSearch() {
        let items = sample(6)
        #expect(PresetLogic.filter(items, category: .code).allSatisfy { $0.category == .code })
        #expect(PresetLogic.filter(items, category: nil).count == 6)
        #expect(PresetLogic.filter(items, category: nil, query: "prompt 3").map(\.id) == ["p3"])
        #expect(PresetLogic.filter(items, category: .learn, query: "prompt 3").isEmpty)
    }

    @Test func anUnreadablePresetsFileIsKeptNotOverwritten() throws {
        let url = tempURL()
        let garbage = Data("{ not json".utf8)
        try garbage.write(to: url)
        let store = PresetStore(fileURL: url, builtIns: sample(2))
        #expect(store.custom.isEmpty)
        #expect(store.saveError != nil)
        store.add(title: "Mine", prompt: "Prompt", category: .write)
        let siblings = try FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(url.deletingPathExtension().lastPathComponent + ".unreadable-") }
        #expect(siblings.count == 1)
        #expect(try Data(contentsOf: siblings[0]) == garbage)
        #expect(PresetStore(fileURL: url, builtIns: sample(2)).custom.map(\.title) == ["Mine"])
    }

    @Test func customCRUDPersistsAcrossReload() {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = PresetStore(fileURL: url, builtIns: sample(3))
        let added = store.add(title: "Mine", prompt: "Do it", category: .write)
        var edited = added
        edited.title = "Mine 2"
        store.update(edited)
        store.setBuiltInHidden("p1", hidden: true)

        let reloaded = PresetStore(fileURL: url, builtIns: sample(3))
        #expect(reloaded.custom.map(\.title) == ["Mine 2"])
        #expect(reloaded.all.first?.id == added.id)
        #expect(!reloaded.all.contains { $0.id == "p1" })

        reloaded.delete(id: added.id)
        reloaded.resetBuiltIns()
        let again = PresetStore(fileURL: url, builtIns: sample(3))
        #expect(again.custom.isEmpty)
        #expect(again.all.count == 3)
    }

    @Test func undoingADeletePutsThePresetBackInItsPlaceAndKeepsItAfterAReload() {
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = PresetStore(fileURL: url, builtIns: [])
        let last = store.add(title: "Last", prompt: "P", category: .write)
        let middle = store.add(title: "Middle", prompt: "P", category: .write)
        let first = store.add(title: "First", prompt: "P", category: .write)
        store.delete(id: middle.id)
        #expect(store.custom == [first, last])
        store.restore(middle, at: 1)
        #expect(PresetStore(fileURL: url, builtIns: []).custom == [first, middle, last])

        store.delete(id: last.id)
        store.delete(id: first.id)
        store.restore(last, at: 2)
        #expect(store.custom == [middle, last], "its place can be gone by the time of the undo")
    }

    @Test func tapFillsComposerAndSendNowSends() async throws {
        let context = ModelContext(try ModelContainer.anyRouter(inMemory: true))
        let registry = ModelRegistry()
        registry.register(ScriptedEngine(chunks: ["ok"]))
        let models = ModelStore(registry: registry, defaults: testDefaults())
        await models.refresh()
        let vm = ChatViewModel(thread: nil, context: context, registry: registry,
                               settings: AppSettings(defaults: testDefaults()), models: models)
        let preset = sample(1)[0]

        vm.usePreset(preset)
        #expect(vm.input == preset.prompt)
        #expect(vm.focusTick == 1)
        #expect(vm.messages.isEmpty)

        vm.input = ""
        await vm.sendNow(preset)?.value
        #expect(vm.messages.map(\.role) == [.user, .assistant])
        #expect(vm.messages.first?.content == preset.prompt)
        #expect(vm.input.isEmpty)
    }
}
