import Foundation
import Testing
@testable import AnyRouter

struct ReadableListTests {
    @Test func aListIsAColumnOnlyWhereThereIsRoom() {
        #expect(ReadableListLogic.listMargin(in: 402) == nil)
        #expect(ReadableListLogic.listMargin(in: 650) == nil, "5 pt is less than the system leaves")
        #expect(ReadableListLogic.listMargin(in: 1000) == 180)
    }
}
