import SwiftUI
import UIKit

extension View {
    /// Keeps a sheet with unsaved changes open until the user says to discard them. Put it on the sheet's
    /// `NavigationStack`. Pulling the sheet down asks by itself; the close button sets `isAsking` when there are changes.
    func asksToDiscard(_ hasChanges: Bool, isAsking: Binding<Bool>) -> some View {
        modifier(DiscardChanges(hasChanges: hasChanges, isAsking: isAsking))
    }
}

private struct DiscardChanges: ViewModifier {
    let hasChanges: Bool
    @Binding var isAsking: Bool
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(hasChanges)
            .background { PullDownObserver { isAsking = true } }
            .alert("Discard changes?", isPresented: $isAsking) {
                Button("Discard Changes", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            } message: {
                Text("What you wrote here is not saved.")
            }
    }
}

/// Hears a pull on a sheet that `interactiveDismissDisabled` holds open. SwiftUI reports that pull only from iOS 27 on, so
/// this listens as the sheet's UIKit delegate and passes every other call on to SwiftUI's own.
private struct PullDownObserver: UIViewControllerRepresentable {
    let onPull: () -> Void

    func makeUIViewController(context: Context) -> PullDownController { PullDownController() }

    func updateUIViewController(_ controller: PullDownController, context: Context) {
        controller.proxy.onPull = onPull
        controller.listen()
    }
}

private final class PullDownController: UIViewController {
    let proxy = PullDownProxy()

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        listen()
    }

    func listen() {
        var sheet: UIViewController = self
        while let parent = sheet.parent { sheet = parent }
        guard sheet.presentingViewController != nil, let presentation = sheet.presentationController,
              presentation.delegate !== proxy else { return }
        // First, because UIKit asks a new delegate at once which calls it answers.
        proxy.original = presentation.delegate
        presentation.delegate = proxy
    }
}

private final class PullDownProxy: NSObject, UIAdaptivePresentationControllerDelegate {
    var onPull: () -> Void = {}
    /// Read by the two overrides below, which UIKit calls on the main thread.
    nonisolated(unsafe) weak var original: (any UIAdaptivePresentationControllerDelegate)?

    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        onPull()
        original?.presentationControllerDidAttemptToDismiss?(presentationController)
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || original?.responds(to: selector) == true
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
        if let original, original.responds(to: selector) { return original }
        return super.forwardingTarget(for: selector)
    }
}
