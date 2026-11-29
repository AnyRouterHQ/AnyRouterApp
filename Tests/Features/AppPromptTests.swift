import Foundation
import Testing
@testable import AnyRouter

/// Agent v2 U22: the app's base prompt is fixed bytes. Any change to it starts every prompt cache over, so it changes only
/// on purpose: this golden text and `AppPrompt.version` move together.
struct AppPromptTests {
    private let golden = "You are the assistant in the AnyRouter app. Answer clearly and briefly, in the language the user writes in. "
        + "Use a tool when it answers better than memory, and say what you used. Never guess today's date or the time: "
        + "ask the date tool. If you keep notes for a task, update them as you go. If a tool fails, say so, try another "
        + "way once, then answer with what you have."

    @Test func theBasePromptIsTheGoldenTextAtVersionOne() {
        #expect(AppPrompt.text == golden)
        #expect(AppPrompt.version == 1)
    }

    /// Apple advises one to three short paragraphs for its 4,096-token model, which also holds every tool and the chat.
    @Test func itFitsADeviceModel() {
        #expect(TokenCountLogic.estimate(AppPrompt.text) <= AppPrompt.maxTokens)
        #expect(AppPrompt.maxTokens == 150)
    }

    /// A date or a number that counts would change the bytes from one request to the next. The date comes from the tool.
    @Test func itHoldsNoDateOrCounter() {
        #expect(!AppPrompt.text.contains { $0.isNumber })
        #expect(AppPrompt.text.contains("date tool"))
        #expect(AppPrompt.text.contains("notes") && AppPrompt.text.contains("Use a tool"))
    }

    @Test func everyChatRequestStartsWithIt() {
        let turns = [ModelMessage(role: .user, content: "Hi")]
        for instructions in [nil, "Answer in Vietnamese."] {
            let prompt = PromptAssembler.assemble(instructions: instructions, profile: "Lives in Hue.", summary: nil, turns: turns)
            #expect(prompt.systemPrompt.hasPrefix(AppPrompt.text))
        }
    }
}
