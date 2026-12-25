import Foundation
import Testing
@testable import AnyRouter

/// An unfinished Extract or Paper stays when the iPad shows a chat in place of Apps, and ends when the user leaves the app.
@MainActor
struct OpenAppsTests {
    @Test func aPickedChatDropsNothingThatIsOpenInApps() {
        let shell = ShellModel()
        shell.pick(.area(.apps))
        shell.openApps.path = [.extract]
        let work = shell.openApps.extract
        work.applyDemo(stage: "document")
        shell.pick(.chat(UUID()))
        shell.start(InboundChat(text: "from a notification", presetID: nil, sendNow: false))
        shell.pick(.area(.apps))
        #expect(shell.openApps.path == [.extract] && shell.openApps.extract === work)
        #expect(work.hasWork && work.text == ExtractSession.demoText)
    }

    @Test func aStackThatLeavesTheWindowDoesNotCloseWhatIsOpen() {
        let shell = ShellModel()
        shell.pick(.area(.apps))
        shell.setAppsPath([.extract])
        let work = shell.openApps.extract
        shell.pick(.chat(UUID()))
        shell.setAppsPath([])
        #expect(shell.openApps.path == [.extract] && shell.openApps.extract === work)

        shell.pick(.area(.apps))
        shell.setAppsPath([])
        #expect(shell.openApps.path.isEmpty, "Back in the area closes it")

        shell.layoutChanged(isRegular: false)
        shell.setAppsPath([.paper])
        #expect(shell.openApps.path == [.paper], "the Apps tab of a compact window always writes")
    }

    @Test func eachOpeningStartsNewAndLeavesTheOtherAppAlone() {
        let apps = OpenApps()
        let old = apps.extract, paper = apps.paper
        apps.path = [.extract]
        let extract = apps.extract
        #expect(extract !== old, "it reads the model chosen last")
        apps.path = []
        #expect(apps.extract !== extract && apps.paper === paper)
        apps.path = [.paper]
        let opened = apps.paper
        #expect(opened !== paper)
        apps.path = []
        #expect(apps.paper !== opened)
    }

    @Test func aDecisionIsResetOnceEachTimeItIsOpened() {
        let apps = OpenApps()
        apps.path = [.custom]
        apps.started = .custom
        apps.path.append(.inProgress)
        #expect(apps.started == .custom)
        apps.path = []
        #expect(apps.started == nil)
    }

    @Test func workIsWhatClosingWouldLose() {
        let extract = ExtractSession()
        #expect(!extract.hasWork)
        extract.addCustomField("Tip")
        #expect(extract.hasWork)
    }
}
