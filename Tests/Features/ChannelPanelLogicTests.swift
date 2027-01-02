import CoreGraphics
import Testing
@testable import AnyRouter

struct ChannelPanelLogicTests {
    @Test(arguments: [(440, 318), (390, 318), (375, 318), (320, 264), (0, 0)] as [(CGFloat, CGFloat)])
    func theEdgeOfTheScreenStaysInSight(screen: CGFloat, panel: CGFloat) {
        #expect(ChannelPanelLogic.width(in: screen) == panel)
    }

    @Test func everythingSaysHowManyBotsWait() {
        #expect([0, 1, 3].map(ChannelPanelLogic.everythingLine) == ["Your main chat", "1 bot needs you", "3 bots need you"])
    }
}
