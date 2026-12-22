import SwiftUI
import Testing
@testable import AnyRouter

private struct FixedGenerator: RandomNumberGenerator {
    var state: UInt64 = 7
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state
    }
}

struct AvatarLogicTests {
    @Test func aFaceComesBackAsItWasStored() {
        for body in AvatarBody.allCases {
            for color in BotAvatar.colors(for: body) {
                for eyes in AvatarEyes.allCases {
                    let plain = BotAvatar(body, color, eyes), marked = plain.with(mark: "books.vertical")
                    #expect(BotAvatar(icon: plain.code, id: "x") == plain)
                    #expect(BotAvatar(icon: marked.code, id: "x") == marked)
                }
            }
        }
        #expect(BotAvatar(.round, .teal, .tall, mark: "newspaper").code == "a1.round.teal.tall.newspaper")
    }

    /// AnyRouter refuses a longer icon, and then the bot would not sync at all.
    @Test func theStoredTextFitsWhatAnyRouterTakes() {
        let long = BotAvatar(.bubble, .graphite, .square, mark: "chart.line.uptrend.xyaxis")
        #expect(long.code.hasSuffix(".chart.line.uptrend.xyaxis"))
        for body in AvatarBody.allCases {
            for symbol in BotAvatar.marks { #expect(BotAvatar(body, .graphite, .square, mark: symbol).code.count <= 64) }
        }
        #expect(BotAvatar(.round, .teal, mark: String(repeating: "x", count: 60)).code == "a1.round.teal.tall")
    }

    /// A newer version may add shapes. This one shows what it knows and does not touch the stored text.
    @Test func anUnknownPartComesFromTheStandardFace() {
        let standard = BotAvatar.standard(for: "bot-1")
        #expect(BotAvatar(icon: "a2.octopus.teal.wide", id: "bot-1") == BotAvatar(standard.body, .teal, .wide))
        #expect(BotAvatar(icon: "a1.leaf.neon.sleepy.tag", id: "bot-1") == BotAvatar(.leaf, standard.color, standard.eyes, mark: "tag"))
        #expect(BotAvatar(icon: "a1.leaf", id: "bot-1") == BotAvatar(.leaf, standard.color, standard.eyes))
    }

    @Test func aBotFromBeforeThereWereFacesGetsOneFromItsID() {
        let standard = BotAvatar.standard(for: "bot-1")
        #expect(BotAvatar(icon: nil, id: "bot-1") == standard)
        #expect(BotAvatar(icon: "newspaper", id: "bot-1") == standard.with(mark: "newspaper"), "its symbol stays as the mark")
        #expect(BotAvatar(icon: AgentFormLogic.defaultSymbol, id: "bot-1") == standard, "nobody chose that symbol")
        #expect(!BotAvatar.isCode("a.circle"))
        #expect(!BotAvatar.isCode("airplane"))
        let faces = Set((0..<200).map { BotAvatar.standard(for: "bot-\($0)") })
        #expect(faces.count > 15, "the ids spread over the faces")
        // Another device works out the same face, so the number behind it may never change.
        #expect(BotAvatar.standard(for: "") == BotAvatar.readyMade[5])
    }

    /// The red cross is a protected emblem.
    @Test func thePlusIsNeverRedOrOrange() {
        let emblem: Set<AvatarColor> = [.red, .orange]
        #expect(BotAvatar.colors(for: .plus).allSatisfy { !emblem.contains($0) })
        #expect(BotAvatar(icon: "a1.plus.orange.tall", id: "x").color == .teal)
        #expect(BotAvatar.colors(for: .round).contains(.red))
        #expect(BotAvatar(icon: "a1.plus.red.tall", id: "x").color == .teal)
        #expect(BotAvatar(.round, .red).with(body: .plus).color == .teal)
        #expect(BotAvatar(.plus, .blue).with(color: .orange).color == .teal)
        for avatar in BotAvatar.readyMade where avatar.body == .plus { #expect(!emblem.contains(avatar.color)) }
        #expect(BotAvatar(.house, .red).copy(besides: []).body != .plus, "a copy keeps its color")
        var generator = FixedGenerator(), sawPlus = false
        for _ in 0..<500 {
            let avatar = BotAvatar(.round, .red).surprise(besides: [], using: &generator)
            sawPlus = sawPlus || avatar.body == .plus
            #expect(avatar.body != .plus || !emblem.contains(avatar.color))
        }
        #expect(sawPlus)
    }

    @Test func eachNewBotGetsABodyOfItsOwn() {
        var team: [BotAvatar] = []
        for _ in AvatarBody.allCases { team.append(.free(besides: team)) }
        #expect(Set(team.map(\.body)).count == AvatarBody.allCases.count)
        #expect(Set(team.prefix(6).map(\.color)).count == 6, "the first few differ in color too")
        #expect(BotAvatar.readyMade.contains(.free(besides: team)), "a team that has every body gets one again")
    }

    @Test func aCopyKeepsItsColorOnAnotherBody() {
        let original = BotAvatar(.block, .violet, .wide, mark: "tag")
        let copy = original.copy(besides: [original, BotAvatar(.round, .blue)])
        #expect(copy.color == .violet && copy.eyes == .wide && copy.mark == "tag")
        #expect(copy.body != .block && copy.body != .round)
        #expect(!original.looksLike(copy))
        #expect(original.looksLike(BotAvatar(.block, .violet)), "eyes and marks do not tell two bots apart in a list")
    }

    @Test func theNoteNamesABotThatLooksTheSame() {
        let block = BotAvatar(.block, .violet), team = [
            NamedFace(name: "Scout", avatar: block.with(eyes: .wide)), NamedFace(name: "Penny", avatar: BotAvatar(.leaf, .green)),
        ]
        #expect(BotAvatar.note(for: block, besides: team) == "Looks like Scout.")
        #expect(BotAvatar.note(for: BotAvatar(.leaf, .teal), besides: team) == "Penny has the same shape in another color.")
        let leaves = team + [NamedFace(name: "Mia", avatar: BotAvatar(.leaf, .pink))]
        #expect(BotAvatar.note(for: BotAvatar(.leaf, .teal), besides: leaves)?.contains("have the same shape") == true)
        #expect(BotAvatar.note(for: BotAvatar(.crown, .teal), besides: team) == nil)
    }

    @Test func surpriseIsAnotherFaceThatIsFree() {
        let current = BotAvatar(.leaf, .green, mark: "tag")
        var generator = FixedGenerator()
        let team = AvatarBody.allCases.filter { $0 != .crown && $0 != .sign }.map { BotAvatar($0, .blue) }
        for _ in 0..<50 {
            let next = current.surprise(besides: team, using: &generator)
            #expect(next.body == .crown || next.body == .sign)
            #expect(next.mark == "tag")
        }
        let everyBody = AvatarBody.allCases.map { BotAvatar($0, .blue) }
        #expect(current.surprise(besides: everyBody, using: &generator).body != .leaf)
    }

    @Test func aFaceIsPutTogetherPartByPart() {
        let avatar = BotAvatar(.round, .blue).with(body: .leaf).with(color: .teal).with(eyes: .wide).with(mark: "tag")
        #expect(avatar == BotAvatar(.leaf, .teal, .wide, mark: "tag"))
    }

    // MARK: - Drawing

    /// Eyes that leave the body are white on white. Each corner of every eye has to lie inside, in every state.
    @Test func everyEyeLiesInsideItsBody() {
        for body in AvatarBody.allCases {
            let outline = AvatarDrawing.outline(body), bounds = outline.boundingRect
            #expect(bounds.width > 45 && bounds.height > 45, "\(body) has no outline")
            #expect(CGRect(x: -1, y: -1, width: 102, height: 102).contains(bounds), "\(body)")
            for mood in BotMood.allCases {
                for eyes in AvatarEyes.allCases {
                    let drawing = AvatarDrawing.eyes(eyes, in: body, mood: mood)
                    #expect(!drawing.isEmpty)
                    #expect(drawing.subtracting(outline).boundingRect.width < 1, "\(body) \(eyes) \(mood)")
                }
            }
            #expect(AvatarDrawing.mouth(in: body).subtracting(outline).boundingRect.width < 1, "\(body) mouth")
        }
    }

    /// Three to one is what a symbol needs against its background.
    @Test func whiteEyesStandOutOnEveryColor() {
        func luminance(_ value: UInt32) -> Double {
            func part(_ shift: UInt32) -> Double {
                let part = Double(value >> shift & 0xFF) / 255
                return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * part(16) + 0.7152 * part(8) + 0.0722 * part(0)
        }
        for color in AvatarColor.allCases {
            for value in [color.values.light, color.values.dark] { #expect(1.05 / (luminance(value) + 0.05) >= 3, "\(color)") }
        }
    }

    @Test func eachStateLooksDifferentAndHasItsWord() {
        #expect(Set(BotMood.allCases.map(\.word)).count == BotMood.allCases.count)
        let drawings = BotMood.allCases.map { AvatarDrawing.eyes(.tall, in: .round, mood: $0).description }
        #expect(Set(drawings).count == BotMood.allCases.count)
        #expect(BotMood.allCases.filter(\.isBusy) == [.listening, .thinking, .working, .talking], "a bot at rest does not move")
    }
}
