import Foundation
import Testing
@testable import AnyRouter

struct ReadableListTests {
    @Test func aListIsAColumnOnlyWhereThereIsRoom() {
        #expect(ReadableListLogic.listMargin(in: 402) == nil)
        #expect(ReadableListLogic.listMargin(in: 1000) == 180)
    }
}
