import SwiftUI
import UIKit

/// What a notification, a link, a share or a shortcut wants to open.
enum Visit: Equatable {
    case chat(id: UUID, title: String)
    case task(id: String, title: String)
    case request(InboundChat)

    var title: String {
        switch self {
        case .chat(_, let title), .task(_, let title): title
        case .request: String(localized: "New chat")
        }
    }
}

/// Opens a visit in one window. Sheets in the way are closed, but one with unsaved text only after the user said so;
/// if not, the visit waits in a banner.
@MainActor
struct VisitOpener {
    let shell: ShellModel
    var window: any SheetStack = FrontWindow()

    func open(_ visit: Visit) {
        guard SheetGuard.hasUnsavedText(window.sheets) else { return closeSheets(thenOpen: visit) }
        let question = UIAlertController(
            title: String(localized: "Discard what you wrote here?"),
            message: String(localized: "“\(visit.title)” is about to open, and this is not saved yet."), preferredStyle: .alert)
        question.addAction(UIAlertAction(title: String(localized: "Discard and Open"), style: .destructive) { _ in closeSheets(thenOpen: visit) })
        question.addAction(UIAlertAction(title: String(localized: "Keep Editing"), style: .cancel) { _ in hold(visit) })
        window.show(question)
    }

    func hold(_ visit: Visit) { shell.heldVisit = visit }

    func closeSheets(thenOpen visit: Visit) {
        if window.sheets.isEmpty { return go(to: visit) }
        window.closeAll { go(to: visit) }
    }

    /// Says over any sheet why nothing opens. Nothing is closed for it.
    func tell(_ title: String, _ message: String) {
        let note = UIAlertController(title: title, message: message, preferredStyle: .alert)
        note.addAction(UIAlertAction(title: String(localized: "OK"), style: .cancel))
        window.show(note)
    }

    private func go(to visit: Visit) {
        shell.heldVisit = nil
        shell.useTheApp()
        switch visit {
        case .chat(let id, _): shell.select(threadID: id)
        case .task(let id, _): shell.openTask(id)
        case .request(let request): shell.start(request)
        }
    }
}

/// The visit that waits because the user went on editing. It floats over the app like the banner of a finished download.
struct HeldVisitBanner: View {
    @Environment(ShellModel.self) private var shell
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let visit = shell.heldVisit {
                HStack(spacing: 8) {
                    Label(visit.title, systemImage: "bubble.left")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Open") { VisitOpener(shell: shell).open(visit) }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("visit.open")
                    Button(role: .close) { shell.heldVisit = nil }
                        .accessibilityIdentifier("visit.close")
                }
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .glassEffect(.regular, in: .capsule)
                .padding(.horizontal)
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("visit.banner")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.default, value: shell.heldVisit)
    }
}
