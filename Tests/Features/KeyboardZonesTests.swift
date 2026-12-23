import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import AnyRouter

struct KeyboardZonesTests {
    @Test func pointsInsideAZoneAreKept() {
        var zones = KeyboardZones()
        zones.set(CGRect(x: 0, y: 700, width: 390, height: 100), for: UUID())
        #expect(zones.contains(CGPoint(x: 10, y: 750)))
        #expect(zones.contains(CGPoint(x: 0, y: 700)))
        #expect(!zones.contains(CGPoint(x: 10, y: 699)))
        #expect(!zones.contains(CGPoint(x: 391, y: 750)))
    }

    @Test func eachZoneIsTrackedAndRemovedByItsOwnID() {
        var zones = KeyboardZones()
        let a = UUID(), b = UUID()
        zones.set(CGRect(x: 0, y: 0, width: 50, height: 50), for: a)
        zones.set(CGRect(x: 100, y: 100, width: 50, height: 50), for: b)
        #expect(zones.contains(CGPoint(x: 25, y: 25)) && zones.contains(CGPoint(x: 125, y: 125)))
        zones.remove(a)
        #expect(!zones.contains(CGPoint(x: 25, y: 25)))
        #expect(zones.contains(CGPoint(x: 125, y: 125)))
    }

    @Test func movingAZoneReplacesItsOldFrame() {
        var zones = KeyboardZones()
        let id = UUID()
        zones.set(CGRect(x: 0, y: 0, width: 50, height: 50), for: id)
        zones.set(CGRect(x: 200, y: 200, width: 50, height: 50), for: id)
        #expect(!zones.contains(CGPoint(x: 25, y: 25)))
        #expect(zones.contains(CGPoint(x: 225, y: 225)))
    }

    @Test func noZonesKeepsNothing() {
        #expect(!KeyboardZones().contains(.zero))
    }

    @MainActor @Test func aTapInAnAlertIsLeftToTheAlert() {
        let alert = UIAlertController(title: "Rename chat", message: nil, preferredStyle: .alert)
        let button = UIView()
        alert.view.addSubview(button)
        #expect(KeyboardDismissal.leavesKeyboard(button))
    }

    @MainActor @Test func onlyATextInputKeepsItsKeyboardOnAPage() {
        let page = UIView(), field = UITextField(), text = UITextView(), row = UIView()
        for view in [field, text, row] as [UIView] { page.addSubview(view) }
        #expect(KeyboardDismissal.leavesKeyboard(field))
        #expect(KeyboardDismissal.leavesKeyboard(text))
        #expect(!KeyboardDismissal.leavesKeyboard(row))
        #expect(!KeyboardDismissal.leavesKeyboard(nil))
    }

    /// A field whose keyboard a test turns on and off, without a window on screen.
    @MainActor private final class Field: UIView {
        var hasKeyboard = false
        override var isFirstResponder: Bool { hasKeyboard }
        override func resignFirstResponder() -> Bool {
            hasKeyboard = false
            return true
        }
    }

    /// Two fields inside a page, as in a form.
    @MainActor private func page() -> (page: UIView, first: Field, second: Field) {
        let page = UIView(), form = UIView(), first = Field(), second = Field()
        page.addSubview(UIView())
        page.addSubview(form)
        form.addSubview(first)
        form.addSubview(second)
        return (page, first, second)
    }

    @MainActor @Test func aTapClosesTheKeyboardOnlyAfterTheTouch() {
        let (page, first, _) = page()
        first.hasKeyboard = true
        let closeKeyboard = KeyboardDismissal.afterTap(in: page)
        #expect(first.hasKeyboard, "a row under the keyboard still has to get this tap")
        closeKeyboard()
        #expect(!first.hasKeyboard)
    }

    @MainActor @Test func aFieldThatGotTheKeyboardFromTheTapKeepsIt() {
        let (page, first, second) = page()
        first.hasKeyboard = true
        let closeKeyboard = KeyboardDismissal.afterTap(in: page)
        first.hasKeyboard = false
        second.hasKeyboard = true
        closeKeyboard()
        #expect(second.hasKeyboard)
    }

    @MainActor @Test func aTapWithNoKeyboardUpClosesNone() {
        let (page, first, _) = page()
        let closeKeyboard = KeyboardDismissal.afterTap(in: page)
        first.hasKeyboard = true
        closeKeyboard()
        #expect(first.hasKeyboard)
    }
}
