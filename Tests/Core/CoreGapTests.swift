import Foundation
import SwiftData
import Testing
@testable import AnyRouter

@MainActor
struct CoreGapTests {
    @Test func aSourceWithoutAnEngineGivesItsModelBackAndSaysWhy() async throws {
        let model = EngineRegistry().model(for: descriptor("gguf/r/f", .gguf))
        #expect(model.descriptor.id == "gguf/r/f")
        #expect(EngineNotRegisteredError(source: .gguf).errorDescription == "No engine registered for gguf.")
    }

    @Test func changingAMessageRoleUpdatesWhatIsStored() {
        let record = MessageRecord(role: .user, content: "x")
        record.role = .system
        #expect(record.roleRaw == "system")
        #expect(record.chatMessage.role == .system)
    }
}
