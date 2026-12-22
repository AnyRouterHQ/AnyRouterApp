import Foundation
import Testing
@testable import AnyRouter

struct ReplyFeederTests {
    private let first = UUID()

    @Test func aGrowingReplyGivesEachSentenceOnce() {
        var feeder = ReplyFeeder()
        let full = "The first sentence is long enough to speak. The second one follows right after it. Done."
        var heard: [String] = []
        for end in stride(from: 10, through: full.count, by: 10) { heard += feeder.update(messageID: first, text: String(full.prefix(end)), isFinal: false) }
        heard += feeder.update(messageID: first, text: full, isFinal: true)
        #expect(heard == ["The first sentence is long enough to speak.", "The second one follows right after it.", "Done."])
        #expect(feeder.update(messageID: first, text: full, isFinal: true).isEmpty, "a repeated final adds nothing")
    }

    private func heard(_ reply: String, isWhole: Bool = true) -> [String] {
        var feeder = ReplyFeeder()
        var heard: [String] = []
        for end in 1...reply.count { heard += feeder.update(messageID: first, text: String(reply.prefix(end)), isFinal: false) }
        return isWhole ? heard + feeder.update(messageID: first, text: reply, isFinal: true) : heard
    }

    private let card = "```card\n{\"kind\":\"figures\",\"items\":[{\"value\":\"€412\",\"label\":\"for two people\"}]}\n"

    /// Letter by letter, as a model writes it.
    @Test func aCardIsReadAsItsWordsAndNothingIsReadTwice() {
        let start = "Here is what the trip costs.\n\n"
        let end = "```\nThat is all there is to pay."
        #expect(heard(start + card + end) == ["Here is what the trip costs.", "€412 for two people. That is all there is to pay."])
        #expect(heard(start + card, isWhole: false) == ["Here is what the trip costs."], "a card that is still arriving is not read")
        #expect(heard(start + card) == ["Here is what the trip costs.", "€412 for two people."], "the reply ended before the card did")
    }

    @Test func aBrokenCardIsReadWithoutItsCode() {
        let said = heard("Look:\n```card\n{\"kind\":\"hologram\",\"title\":\"A trip to the sea\"}\n```\n").joined(separator: " ")
        #expect(said.contains("A trip to the sea") && !said.contains("{") && !said.contains("kind"))
    }

    @Test func otherCodeStaysSilentAlsoWhenItShowsACard() {
        #expect(heard("This is the code you asked for:\n```json\n{\"kind\": 1}\n```\nUse `git status` after it, please.")
            == ["This is the code you asked for:", "Use git status after it, please."])
        #expect(heard("One ~~old~~ price.\n   \n~~~text\n```card\n{}\n```\n~~~\n").first == "One old price.")
    }

    @Test func anotherMessageOrAShorterTextStartsOver() {
        var feeder = ReplyFeeder()
        let text = "The first sentence is long enough to speak. And more."
        #expect(feeder.update(messageID: first, text: text, isFinal: true).count == 2)
        #expect(feeder.update(messageID: UUID(), text: text, isFinal: true).count == 2)
        let id = UUID()
        _ = feeder.update(messageID: id, text: text, isFinal: false)
        #expect(feeder.update(messageID: id, text: "Hello there my friend.", isFinal: true) == ["Hello there my friend."])
    }
}

@MainActor
private final class BrokenTextToSpeech: TextToSpeech {
    let id = "broken"
    private(set) var spoken: [String] = []

    func supports(_ language: VoiceLanguage) async -> Bool { true }

    func speak(_ text: String, language: VoiceLanguage) async throws {
        spoken.append(text)
        throw NSError(domain: "speech", code: 1)
    }

    func stop() {}
}

@MainActor
struct ReplySpeakerTests {
    @MainActor private struct Rig {
        let speaker = ReplySpeaker()
        let hub: VoiceHub
        let voice: FakeTextToSpeech
    }

    private func rig(supported: Set<VoiceLanguage> = [.english, .vietnamese]) -> Rig {
        let voice = FakeTextToSpeech(id: "system", supported: supported)
        let hub = VoiceHub(
            settings: VoiceSettings(defaults: UserDefaults(suiteName: UUID().uuidString)!), catalog: { [] },
            systemSTT: { FakeSpeechToText() }, systemTTS: { voice })
        return Rig(hub: hub, voice: voice)
    }

    private let english = "The weather is lovely today, so we will walk to the park together."
    private let vietnamese = "Hôm nay trời đẹp quá, chúng ta hãy cùng nhau đi dạo trong công viên nhé."

    @Test func aWholeMessageIsReadSentenceBySentenceEachInItsOwnLanguage() async {
        let r = rig()
        let id = UUID()
        r.speaker.toggle(messageID: id, text: english + " " + vietnamese, hub: r.hub)
        #expect(r.speaker.isSpeaking && r.speaker.speakingID == id)
        await settle { r.speaker.speakingID == nil }
        #expect(r.voice.spoken.map(\.text) == [english, vietnamese])
        #expect(r.voice.spoken.map(\.language) == [.english, .vietnamese])
    }

    @Test func theSpeakerButtonStopsTheMessageItIsReading() async {
        let r = rig()
        r.voice.holds = true
        let id = UUID()
        r.speaker.toggle(messageID: id, text: english + " " + english + " Again.", hub: r.hub)
        await settle { r.voice.spoken.count == 1 }
        r.speaker.toggle(messageID: id, text: english, hub: r.hub)
        #expect(r.speaker.speakingID == nil)
        #expect(r.voice.stopCount >= 1)
        try? await Task.sleep(for: .milliseconds(30))
        #expect(r.voice.spoken.count == 1, "nothing queued is spoken after stop")
    }

    @Test func aStreamingReplyIsSpokenAsSentencesCompleteAndEndsWithTheLastOne() async {
        let r = rig()
        let id = UUID()
        r.speaker.follow(messageID: id, text: english + " The second sentence is still arr", isFinal: false, hub: r.hub)
        await settle { r.voice.spoken.count == 1 }
        #expect(r.voice.spoken[0].text == english)
        #expect(r.speaker.speakingID == id, "still waiting for the rest of the reply")
        r.speaker.follow(messageID: id, text: english + " The second sentence is still arriving, then it ends.", isFinal: true, hub: r.hub)
        await settle { r.speaker.speakingID == nil }
        #expect(r.voice.spoken.map(\.text) == [english, "The second sentence is still arriving, then it ends."])
    }

    @Test func aReplyThatEndsWithNothingNewLeavesNoSpeakingMessage() async {
        let r = rig()
        let id = UUID()
        r.speaker.follow(messageID: id, text: english + " ", isFinal: false, hub: r.hub)
        await settle { r.voice.spoken.count == 1 && r.speaker.speakingID == id }
        r.speaker.follow(messageID: id, text: english + " ", isFinal: true, hub: r.hub)
        await settle { r.speaker.speakingID == nil }
        #expect(r.speaker.speakingID == nil)
    }

    @Test func aLanguageWithNoVoiceIsSkippedWithANoticeAndTheRestIsStillRead() async {
        let r = rig(supported: [.english])
        r.speaker.toggle(messageID: UUID(), text: vietnamese + " " + english, hub: r.hub)
        await settle { r.speaker.speakingID == nil }
        #expect(r.voice.spoken.map(\.text) == [english])
        #expect(r.speaker.notice == ReplySpeaker.missingVoiceNotice(.vietnamese))
        r.speaker.dismissNotice()
        #expect(r.speaker.notice == nil)
    }

    @Test func aFailureThatIsNotAVoiceErrorDropsTheQueueAndLeavesNoSpeakingMessage() async {
        let voice = BrokenTextToSpeech()
        let hub = VoiceHub(
            settings: VoiceSettings(defaults: UserDefaults(suiteName: UUID().uuidString)!), catalog: { [] },
            systemSTT: { FakeSpeechToText() }, systemTTS: { voice })
        let speaker = ReplySpeaker()
        speaker.toggle(messageID: UUID(), text: english + " " + vietnamese, hub: hub)
        await settle { speaker.speakingID == nil }
        #expect(speaker.speakingID == nil, "the row must not stay speaking with nothing playing")
        #expect(voice.spoken == [english], "the sentence left in the queue is dropped, not tried")
        #expect(speaker.notice != nil)
    }

    @Test func aNewMessageCutsOffTheOldOne() async {
        let r = rig()
        r.voice.holds = true
        let old = UUID()
        let new = UUID()
        r.speaker.follow(messageID: old, text: english + " More text follows here.", isFinal: false, hub: r.hub)
        await settle { r.voice.spoken.count == 1 }
        r.speaker.follow(messageID: new, text: english, isFinal: true, hub: r.hub)
        #expect(r.speaker.speakingID == new)
        #expect(r.voice.stopCount >= 1)
        r.speaker.stop()
        #expect(!r.speaker.isSpeaking)
    }

    @Test func aReplyThatFollowsAFinishedOneIsReadAfterItsLastSentence() async {
        let r = rig()
        r.voice.holds = true
        let old = UUID()
        let new = UUID()
        r.speaker.follow(messageID: old, text: english + " And these are the last words", isFinal: true, hub: r.hub)
        await settle { r.voice.spoken.count == 1 }
        r.speaker.follow(messageID: new, text: vietnamese + " ", isFinal: false, hub: r.hub)
        #expect(r.voice.stopCount == 0, "the finished reply is not cut off")
        #expect(r.speaker.speakingID == new)
        await settle {
            r.voice.release()
            return r.voice.spoken.count == 3
        }
        #expect(r.voice.spoken.map(\.text) == [english, "And these are the last words.", vietnamese])
        r.speaker.stop()
    }

    @Test func theNoticeNamesTheLanguageAndWhereToGetTheVoice() {
        let notice = ReplySpeaker.missingVoiceNotice(.vietnamese)
        #expect(notice.contains(VoiceLanguage.vietnamese.name) && notice.contains("Spoken Content"))
    }

    @Test func stoppingWhileIdleIsHarmless() {
        let speaker = ReplySpeaker()
        speaker.stop()
        #expect(!speaker.isSpeaking && speaker.notice == nil)
    }
}
