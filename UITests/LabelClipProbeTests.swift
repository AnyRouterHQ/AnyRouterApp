import XCTest

/// Temporary probe (removed with the fix): which part of a Label row makes the audit report "Text clipped" on its title
/// (drawer Apps, Local Models' Apple Intelligence, the picker's Browse models). Each variant launches alone
/// (App/LabelClipProbe.swift) at the default text size and at Accessibility L, under a fixed-size Text of the same title
/// that measures its natural height. Reports only, never fails: one LABELCLIP line per variant and size, printed, attached
/// and written to SCREENSHOT_DIR/labelclip, which verify-ui uploads even when every test passes.
@MainActor
final class LabelClipProbeTests: XCTestCase {
    private let drawerVariants = [
        "drawer.text", "drawer.plain", "drawer.button", "drawer.ours",
        "drawer.no-fixedsize", "drawer.no-minheight", "drawer.no-insets", "vstack.label",
    ]
    private let otherVariants = [
        "hub.plain", "hub.ours", "hub.title-only", "hub.no-link", "hub.no-label", "picker.plain", "picker.ours",
    ]
    private let accessibilityL = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]

    func testDrawerDefaultSize() { report(drawerVariants, size: "default", arguments: [], name: "drawer-default") }
    func testDrawerAccessibilityL() { report(drawerVariants, size: "axL", arguments: accessibilityL, name: "drawer-axL") }
    func testHubAndPickerDefaultSize() { report(otherVariants, size: "default", arguments: [], name: "other-default") }
    func testHubAndPickerAccessibilityL() { report(otherVariants, size: "axL", arguments: accessibilityL, name: "other-axL") }

    private func report(_ variants: [String], size: String, arguments: [String], name: String) {
        var lines: [String] = []
        for variant in variants {
            let app = XCUIApplication.launchedOnDemoData(extra: ["-ARProbeLabelClip", variant] + arguments)
            let line = probe(app, variant: variant, size: size)
            print(line)
            lines.append(line)
            evidence(app.screenshot().pngRepresentation, "\(variant)-\(size).png")
            app.terminate()
        }
        let text = lines.joined(separator: "\n")
        let attachment = XCTAttachment(string: text)
        attachment.name = "label-clip-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        evidence(Data(text.utf8), "\(name).txt")
    }

    /// One line: clipped or ok, the row's frame, every clipped element and every text on screen with its frame.
    private func probe(_ app: XCUIApplication, variant: String, size: String) -> String {
        let head = "LABELCLIP \(variant) \(size)"
        let row = app.descendants(matching: .any)["probe.row"].firstMatch
        guard row.waitForExistence(timeout: 20) else { return "\(head) row-missing" }
        sleep(2)
        var clipped: [String] = []
        do {
            try app.performAccessibilityAudit(for: .textClipped) { issue in
                if let element = issue.element {
                    clipped.append("\"\(element.label)\" \(Self.describe(element.frame))")
                } else {
                    clipped.append("no element: \(issue.compactDescription)")
                }
                return true
            }
        } catch {
            return "\(head) audit-error \(error)"
        }
        let texts = app.staticTexts.allElementsBoundByIndex.map { "\"\($0.label)\" \(Self.describe($0.frame))" }
        let onScreen = app.windows.firstMatch.frame.contains(row.frame) ? "" : " OFFSCREEN"
        return "\(head) \(clipped.isEmpty ? "ok" : "CLIPPED") row=\(Self.describe(row.frame))\(onScreen)"
            + " clipped=[\(clipped.joined(separator: "; "))] texts=[\(texts.joined(separator: "; "))]"
    }

    private static func describe(_ frame: CGRect) -> String {
        String(format: "(%.1f, %.1f, %.1f x %.1f)", frame.minX, frame.minY, frame.width, frame.height)
    }

    private func evidence(_ data: Data, _ file: String) {
        guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty else { return }
        let folder = URL(fileURLWithPath: dir).appendingPathComponent("labelclip")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appendingPathComponent(file))
    }
}
