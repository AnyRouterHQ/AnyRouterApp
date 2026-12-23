import SwiftUI
import UIKit

struct KeyboardZones: Equatable {
    private(set) var frames: [UUID: CGRect] = [:]

    mutating func set(_ frame: CGRect, for id: UUID) { frames[id] = frame }
    mutating func remove(_ id: UUID) { frames[id] = nil }
    func contains(_ point: CGPoint) -> Bool { frames.values.contains { $0.contains(point) } }
}

@MainActor
final class KeyboardZoneStore {
    static let shared = KeyboardZoneStore()
    private(set) var zones = KeyboardZones()
    func set(_ frame: CGRect, for id: UUID) { zones.set(frame, for: id) }
    func remove(_ id: UUID) { zones.remove(id) }
}

extension View {
    func keepsKeyboardOnTap() -> some View { modifier(KeepsKeyboardOnTap()) }
}

private struct KeepsKeyboardOnTap: ViewModifier {
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { KeyboardZoneStore.shared.set($0, for: id) }
            .onDisappear { KeyboardZoneStore.shared.remove(id) }
    }
}

/// App-wide "tap outside the text input hides the keyboard".
///
/// This is the documented UIKit exception (AGENTS.md): SwiftUI has no global tap-outside API. One
/// recognizer per window ends editing for any tap that is not on a text input, in an alert or in a keep-keyboard
/// zone. It never cancels or delays the touch, so buttons and links still fire on the same tap.
@MainActor
enum KeyboardDismissal {
    private final class Recognizer: UITapGestureRecognizer {}

    private final class Handler: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if KeyboardDismissal.leavesKeyboard(touch.view) { return false }
            return !MainActor.assumeIsolated { KeyboardZoneStore.shared.zones.contains(touch.location(in: nil)) }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    private static let handler = Handler()

    /// Whether a tap on `view` is not ours: a text input keeps its keyboard, and an alert puts away its own. Ending editing
    /// there moved the alert down under the finger, so the tap on Save only closed the keyboard (verify-ui 51218726776).
    static func leavesKeyboard(_ view: UIView?) -> Bool {
        var view = view
        while let current = view {
            if current is UITextField || current is UITextView || current.next is UIAlertController { return true }
            view = current.superview
        }
        return false
    }

    /// The view inside `view` that has the keyboard.
    static func editor(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view }
        for subview in view.subviews {
            if let editor = editor(in: subview) { return editor }
        }
        return nil
    }

    /// What a tap in `window` does once the touch has ended: it closes the keyboard of the field that had it at the tap. A
    /// field that got the keyboard from the tap itself keeps it.
    static func afterTap(in window: UIView) -> @MainActor () -> Void {
        let editor = editor(in: window)
        return {
            guard let editor, editor.isFirstResponder else { return }
            editor.resignFirstResponder()
        }
    }

    static func install() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where !(window.gestureRecognizers ?? []).contains(where: { $0 is Recognizer }) {
                let tap = Recognizer(target: window, action: #selector(UIView.endEditingFromTap))
                tap.cancelsTouchesInView = false
                tap.delaysTouchesEnded = false
                tap.delegate = handler
                window.addGestureRecognizer(tap)
            }
        }
    }

    static func endEditing() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.endEditing(true) }
        }
    }
}

private extension UIView {
    /// The recognizer fires before the touch ends for the views. Without the keyboard a list scrolls back, and a row that
    /// moved away under the finger lost its tap. So the touch ends first.
    @objc func endEditingFromTap() {
        let closeKeyboard = KeyboardDismissal.afterTap(in: self)
        DispatchQueue.main.async { closeKeyboard() }
    }
}
