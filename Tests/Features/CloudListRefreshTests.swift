import SwiftUI
import Testing
@testable import AnyRouter

struct CloudListRefreshTests {
    @Test func aSignedInReturnToTheForegroundRefreshesTheCloudList() {
        #expect(CloudListRefresh.shouldRefresh(phase: .active, launchHandled: true, signedIn: true))
    }

    @Test func launchAndSignedOutAndBackgroundDoNot() {
        #expect(!CloudListRefresh.shouldRefresh(phase: .active, launchHandled: false, signedIn: true))
        #expect(!CloudListRefresh.shouldRefresh(phase: .active, launchHandled: true, signedIn: false))
        #expect(!CloudListRefresh.shouldRefresh(phase: .background, launchHandled: true, signedIn: true))
        #expect(!CloudListRefresh.shouldRefresh(phase: .inactive, launchHandled: true, signedIn: true))
    }
}
