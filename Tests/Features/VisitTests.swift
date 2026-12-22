import Testing
import UIKit
@testable import AnyRouter

@MainActor
private final class FakeWindow: SheetStack {
    var sheets: [UIViewController]
    private(set) var alerts: [UIAlertController] = []

    init(_ sheets: [UIViewController] = []) { self.sheets = sheets }

    func show(_ alert: UIAlertController) { alerts.append(alert) }

    func closeAll(then done: @escaping @MainActor () -> Void) {
        sheets = []
        done()
    }
}

@MainActor
struct VisitTests {
    private let shell = ShellModel()
    private let visit = Visit.chat(id: UUID(), title: "Morning news")

    private func opener(_ window: FakeWindow) -> VisitOpener { VisitOpener(shell: shell, window: window) }

    /// A sheet with the view one level down, as a form has it.
    private func sheet(_ content: UIView) -> UIViewController {
        let (sheet, group) = (UIViewController(), UIView())
        group.addSubview(content)
        sheet.view.addSubview(group)
        return sheet
    }

    private var isOpen: Bool { shell.selectedThreadID != nil && shell.isChatOpen && shell.selectedTab == .chats }

    private func field(_ text: String) -> UITextField {
        let field = UITextField()
        field.text = text
        return field
    }

    @Test func aVisitOpensAtOnceWhenNothingIsInTheWay() {
        shell.selectedTab = .settings
        shell.isSettingsPresented = true
        opener(FakeWindow()).open(visit)
        #expect(isOpen && !shell.isSettingsPresented)
        let request = InboundChat(text: "Hi")
        opener(FakeWindow()).open(.request(request))
        #expect(shell.selectedThreadID == nil && shell.inbound == request)
    }

    @Test func aSheetWithNothingToLoseIsClosed() {
        let window = FakeWindow([sheet(field(""))])
        opener(window).open(visit)
        #expect(window.sheets.isEmpty && window.alerts.isEmpty && isOpen)
    }

    @Test func aSheetWithUnsavedTextStaysUntilTheUserDecides() throws {
        let window = FakeWindow([UIViewController(), sheet(field("Every morning"))])
        opener(window).open(visit)
        #expect(window.sheets.count == 2 && !isOpen)
        let question = try #require(window.alerts.first)
        #expect(question.message?.contains("Morning news") == true && question.actions.count == 2)

        opener(window).hold(visit)
        #expect(window.sheets.count == 2 && !isOpen && shell.heldVisit == visit, "the form stays and the visit waits in the banner")
        opener(window).closeSheets(thenOpen: visit)
        #expect(window.sheets.isEmpty && isOpen && shell.heldVisit == nil)
    }

    @Test func textThatIsNotTheUsersToLoseIsNotAskedAbout() {
        let search = UISearchTextField()
        search.text = "swift"
        let reply = UITextView()
        reply.text = "A reply to read"
        reply.isEditable = false
        #expect(!SheetGuard.hasUnsavedText([sheet(search), sheet(reply)]))
        reply.isEditable = true
        #expect(SheetGuard.hasUnsavedText([sheet(reply)]))
    }

    @Test func aSheetThatRefusesToCloseIsAskedAbout() {
        let form = UIViewController()
        #expect(!SheetGuard.hasUnsavedText([form]))
        form.isModalInPresentation = true
        #expect(SheetGuard.hasUnsavedText([form]))
    }

    @Test func aMissingTargetIsExplainedOverTheOpenSheetAndClosesNothing() throws {
        let window = FakeWindow([UIViewController()])
        opener(window).tell("The chat did not open", "This bot or item no longer exists.")
        let note = try #require(window.alerts.first)
        #expect(note.message == "This bot or item no longer exists." && window.sheets.count == 1 && !isOpen)
    }
}
