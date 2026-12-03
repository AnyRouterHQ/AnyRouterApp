import XCTest

/// The Paper app on demo data: Scan Page gives the sample page (the Simulator has no camera) and the reader's answer is
/// canned, so this checks the screen from the Apps list to the rendered page, not a model.
@MainActor
final class PaperTests: XCTestCase {
    private let auditTypes: XCUIAccessibilityAuditType = [.hitRegion, .contrast, .textClipped, .dynamicType]

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ARDemoData", "YES"] + extra
        app.launch()
        return app
    }

    private func openPaper(_ app: XCUIApplication) {
        let row = app.buttons["sidebar-apps"]
        app.revealSidebar(whenVisible: row)
        row.tap()
        XCTAssertTrue(app.navigationBars["Apps"].waitForExistence(timeout: 10))
        let tile = app.buttons["apps-paper"]
        XCTAssertTrue(tile.waitForExistence(timeout: 5), "Paper is a row of the Apps list")
        tile.tap()
        XCTAssertTrue(app.navigationBars["Paper"].waitForExistence(timeout: 10))
    }

    private func scanTheSamplePage(_ app: XCUIApplication) {
        let scan = app.buttons["paper.scan"]
        XCTAssertTrue(scan.waitForExistence(timeout: 5))
        XCTAssertTrue(scan.isEnabled)
        scan.tap()
        XCTAssertTrue(app.descendants(matching: .any)["paper.page"].waitForExistence(timeout: 20), "the page is written out again")
    }

    /// A PNG in the verify-ui evidence (SCREENSHOT_DIR/paper) and in the result bundle.
    private func evidence(_ app: XCUIApplication, _ name: String) {
        sleep(1)
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "paper-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir).appendingPathComponent("paper")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? screenshot.pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// One audit pass: the issues as "type | description | id | label" lines.
    private func issues(_ app: XCUIApplication) throws -> [String] {
        var found: [String] = []
        try app.performAccessibilityAudit(for: auditTypes) { issue in
            let id = issue.element?.identifier ?? ""
            let label = (issue.element?.label ?? "").replacingOccurrences(of: "\n", with: " ")
            // The chat under the sheet and the closed drawer are audited by AccessibilityAuditTests.
            if id.hasPrefix("sidebar") || id.hasPrefix("composer") || id.hasPrefix("chat") { return true }
            let place = issue.element.map { " type=\($0.elementType.rawValue) frame=\($0.frame)" } ?? ""
            let line = "\(issue.auditType.rawValue) | \(issue.compactDescription) | id=\(id) label=\(label)\(place)"
            // Notes, not failures, as in AccessibilityAuditTests.
            let isNote = line.contains("| Contrast nearly passed |") || line.contains("| Dynamic Type font sizes are partially unsupported |")
            if !isNote { found.append(line) }
            return true
        }
        return found
    }

    func testPaperOpensFromTheAppsListAndSaysWhereThePageGoes() {
        let app = launch()
        openPaper(app)
        XCTAssertTrue(app.buttons["paper.source"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["paper.reader"].exists)
        XCTAssertFalse(app.buttons["paper.copy"].exists, "nothing to copy before a page is read")
        let note = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'page' AND (label CONTAINS[c] 'this device' OR label CONTAINS[c] 'sent to AnyRouter')")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5), "the screen says where a page goes before one is read")
        evidence(app, "light-01-empty")
    }

    /// "Read text" in the chat's + menu is Paper on its device reader: the photo is read here and nothing is sent.
    func testReadTextInThePlusMenuOpensPaperOnThisDevice() {
        let app = launch()
        XCTAssertTrue(app.buttons["Add"].waitForExistence(timeout: 15))
        app.buttons["Add"].tap()
        let item = app.buttons["composer.read-text"]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Read text is in the + menu")
        item.tap()
        XCTAssertTrue(app.navigationBars["Paper"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.labelled(containing: "never leaves").waitForExistence(timeout: 5), "the page stays on this device")
        XCTAssertFalse(app.buttons["paper.model"].exists, "no model is involved")
        scanTheSamplePage(app)
        let copy = app.buttons["paper.copy"]
        app.scrollPage(under: app.navigationBars["Paper"], until: copy)
        XCTAssertTrue(copy.isHittable)
        evidence(app, "light-06-read-text")
    }

    func testScanningTheSamplePageShowsItWrittenOutAgain() {
        for appearance in ["light", "dark"] {
            let app = launch(["-ARAppearance", appearance])
            openPaper(app)
            scanTheSamplePage(app)
            XCTAssertTrue(app.staticTexts["Gaussian integral"].waitForExistence(timeout: 5), "the heading is rendered, not its # mark")
            XCTAssertTrue(app.images["Formula"].waitForExistence(timeout: 10), "the formula on its own line is typeset")
            XCTAssertFalse(app.labelled(containing: "$$").exists, "no raw LaTeX marks on the page")
            evidence(app, "\(appearance)-02-page")

            let copy = app.buttons["paper.copy"]
            app.scrollPage(under: app.navigationBars["Paper"], until: copy)
            XCTAssertTrue(copy.isHittable, "Copy is under the page")
            XCTAssertTrue(app.buttons["paper.send"].exists)
            evidence(app, "\(appearance)-03-actions")
            app.terminate()
        }
    }

    func testTheMarkdownViewHoldsTheLatexAndThePhotoViewTheScan() {
        let app = launch()
        openPaper(app)
        scanTheSamplePage(app)
        app.buttons["Markdown"].tap()
        let editor = app.textViews["paper.text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertTrue(app.words(of: editor).contains("$$"), "the source keeps its LaTeX")
        evidence(app, "light-04-markdown")
        app.buttons["Photo"].tap()
        XCTAssertTrue(app.images["Scanned page 1"].waitForExistence(timeout: 5))
        evidence(app, "light-05-photo")
    }

    func testThePageSurvivesLargeText() {
        let app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        openPaper(app)
        scanTheSamplePage(app)
        XCTAssertTrue(app.staticTexts["Gaussian integral"].waitForExistence(timeout: 5))
        evidence(app, "large-text-02-page")
    }

    func testTheRenderedPagePassesTheAccessibilityAudit() throws {
        let app = launch()
        openPaper(app)
        scanTheSamplePage(app)
        // Two passes a second apart, as in AccessibilityAuditTests: an issue seen once came from a view still moving.
        sleep(1)
        let first = try issues(app)
        sleep(1)
        let second = try issues(app)
        let found = first.filter(second.contains)
        let attachment = XCTAttachment(string: found.joined(separator: "\n"))
        attachment.name = "audit-paper"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(found.isEmpty, "Paper: \(found.count) audit issue(s)\n\(found.joined(separator: "\n"))")
    }
}
