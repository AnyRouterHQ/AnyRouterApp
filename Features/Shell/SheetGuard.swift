import UIKit

/// What lies over a window. Tests stand in for it.
@MainActor
protocol SheetStack {
    /// Bottom first.
    var sheets: [UIViewController] { get }
    /// On top of every sheet.
    func show(_ alert: UIAlertController)
    func closeAll(then done: @escaping @MainActor () -> Void)
}

/// The sheets of the window in front. UIKit, because each sheet belongs to the screen that opened it and SwiftUI cannot
/// list them all.
struct FrontWindow: SheetStack {
    private var root: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        // A link can arrive while the app is still coming to the front.
        let front = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first { $0.activationState == .foregroundInactive }
        return (front ?? scenes.first)?.keyWindow?.rootViewController
    }

    /// One that is on its way out does not count.
    var sheets: [UIViewController] {
        guard let root else { return [] }
        return sequence(first: root, next: { $0.presentedViewController }).dropFirst().filter { !$0.isBeingDismissed }
    }

    func show(_ alert: UIAlertController) { (sheets.last ?? root)?.present(alert, animated: true) }

    func closeAll(then done: @escaping @MainActor () -> Void) { root?.dismiss(animated: true) { done() } }
}

/// Whether a notification or a link may close the sheets that are open.
@MainActor
enum SheetGuard {
    /// Closing the sheets would lose something: one refuses to be swiped away, or a field in it has text.
    static func hasUnsavedText(_ sheets: [UIViewController]) -> Bool {
        sheets.contains { sheet in
            sheet.isModalInPresentation || refusesToClose(sheet) || hasText(sheet.view)
        }
    }

    private static func refusesToClose(_ sheet: UIViewController) -> Bool {
        guard let presentation = sheet.presentationController else { return false }
        return presentation.delegate?.presentationControllerShouldDismiss?(presentation) == false
    }

    /// What is typed into a search field is not worth a question.
    private static func hasText(_ view: UIView?) -> Bool {
        switch view {
        case is UISearchTextField: false
        case let field as UITextField: field.isEnabled && field.hasText
        case let text as UITextView: text.isEditable && text.hasText
        default: view?.subviews.contains { hasText($0) } ?? false
        }
    }
}
