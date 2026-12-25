import Foundation
import Testing
@testable import AnyRouter

/// Agent v2 U23: a device model's four tool slots go to the tools a chat's question needs. Eight tools a device chat can
/// have, a fixed case set in English and Vietnamese, and today's fixed four (the clock, the calculator, search and the
/// page reader) as the baseline.
struct ToolPickLogicTests {
    private static func spec(_ name: String, _ description: String) -> ToolSpec {
        ToolSpec(name: name, title: nil, description: description, schema: "{}", isReadOnly: true)
    }

    private let candidates = [
        spec("current_date_time", "Get the current local date and time on this device. Call it without arguments unless the user names another time zone."),
        spec("calculator", "Evaluate an arithmetic expression. Supports + - * / % ^, parentheses, sqrt, abs, round, floor, ceil, ln, exp, and the constants pi and e."),
        spec("web_search", "Search the web. Returns the top results with titles, links and snippets."),
        spec("fetch_url", "Fetch a web page over https and return its text. Use it for a link the user gave you or a search found. Never guess an address: search first."),
        spec("read_attachment", "Read the text of a file the user attached to this chat. Call it without a name to list the attachments."),
        spec("ocr_image", "Read the text in a photo attached to this chat, with tables kept as rows. Call it without a name to read the newest photos."),
        spec("decide", "Ask a decision model one question about a text and get a calibrated answer: yes or no, or one of the options you give, with probabilities. Use it to classify or judge a text, not to look things up."),
        spec("weather_forecast", "Get the weather forecast for a city: temperature, rain and wind for the next days."),
    ]

    private let cases: [(question: String, tool: String)] = [
        ("What day is it today?", "current_date_time"),
        ("Hôm nay là ngày mấy?", "current_date_time"),
        ("What time is it in Tokyo now?", "current_date_time"),
        ("How many days until Tet?", "current_date_time"),
        ("What is 18% of 2,450?", "calculator"),
        ("Split a 1.2 million dong bill between 3 friends", "calculator"),
        ("Convert 250 USD to VND at 25,400", "calculator"),
        ("Latest news about the Hanoi metro", "web_search"),
        ("Tin tức mới nhất về giá vàng", "web_search"),
        ("Who won the AFF Cup final?", "web_search"),
        ("Summarize https://example.com/blog/post", "fetch_url"),
        ("Read this article for me: www.vnexpress.net/abc", "fetch_url"),
        ("What does the PDF I attached say about refunds?", "read_attachment"),
        ("Tóm tắt tài liệu đính kèm", "read_attachment"),
        ("What's the total on this receipt photo?", "ocr_image"),
        ("Đọc chữ trong ảnh chụp màn hình này", "ocr_image"),
        ("Is this review positive or negative: the food was cold", "decide"),
        ("Classify this email as spam or not", "decide"),
        ("Will it rain in Da Lat this weekend?", "weather_forecast"),
        ("Thời tiết Đà Lạt cuối tuần này thế nào?", "weather_forecast"),
    ]

    private func hits(_ shape: (String) -> [ToolSpec]) -> Int {
        cases.filter { item in shape(item.question).contains { $0.name == item.tool } }.count
    }

    @Test func thePickHoldsTheRightToolForNineInTenQuestions() {
        let baseline = hits { _ in ToolProfile.compact.shaped(candidates) }
        let picked = hits { ToolProfile.compact.shaped(candidates, pick: .fresh(question: $0)) }
        #expect(baseline == 12, "today's fixed four: the clock, the calculator, search and the page reader")
        #expect(Double(picked) >= 0.9 * Double(cases.count), "picked \(picked) of \(cases.count)")
        #expect(picked > baseline)
    }

    @Test func atMostFourAndOnlyToolsTheQuestionNames() {
        for item in cases {
            let names = ToolPickLogic.pick(item.question, from: candidates, max: 4).map(\.name)
            #expect(names.count <= 4)
            #expect(Set(names).count == names.count)
        }
        let photo = ToolPickLogic.pick("What's the total on this receipt photo?", from: candidates, max: 4).map(\.name)
        #expect(photo.contains("calculator") && photo.contains("ocr_image"))
        #expect(!photo.contains("web_search"))
    }

    @Test func aGreetingGetsNoTools() {
        #expect(ToolPickLogic.pick("Hi!", from: candidates, max: 4).isEmpty)
        #expect(ToolProfile.compact.shaped(candidates, pick: .fresh(question: "")).isEmpty)
    }

    /// A simple question shares words with tool descriptions and still needs no tool. The four that already
    /// fit an Apple model are filtered too, not sent as a block.
    @Test func aSimpleQuestionDoesNotLoadUnrelatedTools() {
        #expect(ToolPickLogic.pick("Who are you?", from: candidates, max: 4).isEmpty)
        #expect(ToolPickLogic.pick("Tell me a short poem", from: candidates, max: 4).isEmpty)
        let four = Array(candidates.prefix(4))
        #expect(ToolProfile.apple.shaped(four, pick: .fresh(question: "Hello")).isEmpty)
        #expect(ToolProfile.apple.shaped(four).map(\.name) == four.map(\.name))
    }

    @Test func aDecisionModelCanDeclineEveryToolOrKeepOne() {
        let names = candidates.map(\.name)
        let question = ToolSidecar.decisionQuestion(names: names)
        #expect(question.kind == .choice(options: names + ["none"]))
        #expect(ToolSidecar.apply(headline: "None", to: names)?.isEmpty == true)
        #expect(ToolSidecar.apply(headline: "Calculator", to: names) == ["calculator"])
        #expect(ToolSidecar.apply(headline: "not-a-tool", to: names) == nil)
    }

    /// Device tools D4 and D5: the photo and file tools are named `find_*`, so a web question never loads them and a
    /// question about the user's own photos or saved files does.
    @Test func thePhotoAndFileToolsAreLoadedByTheirOwnWords() {
        let all = candidates + [
            Self.spec("find_photos", "Find photos and videos in the user's photo library by date and kind."),
            Self.spec("find_files", "Find files the chats saved in the app's workspace."),
        ]
        func picked(_ question: String) -> [String] { ToolPickLogic.pick(question, from: all, max: 4).map(\.name) }
        #expect(picked("Find my screenshots from last week").contains("find_photos"))
        #expect(picked("Tìm ảnh chụp tuần trước").contains("find_photos"))
        #expect(picked("Do I have a file about my lease saved?").contains("find_files"))
        #expect(!picked("Latest news about the Hanoi metro").contains { $0.hasPrefix("find_") })
        #expect(picked("Tell me a short poem").isEmpty)
    }

    /// Between compactions the chat keeps the names it picked, so the tool list a model reads does not change.
    @Test func aKeptPickListsTheSameToolsWhateverTheQuestion() {
        let kept = ["read_attachment", "ocr_image", "decide", "weather_forecast"]
        #expect(ToolProfile.compact.shaped(candidates, pick: .kept(kept)).map(\.name) == kept)
        #expect(ToolProfile.full.shaped(candidates, pick: .kept(kept)) == candidates, "a cloud model keeps every tool")
    }
}
