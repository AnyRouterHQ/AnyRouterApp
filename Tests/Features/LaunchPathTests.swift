import Foundation
import Testing
@testable import AnyRouter

private final class StartSpy: @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(dsn: String, onMain: Bool)] = []

    var count: Int { lock.withLock { calls.count } }
    var anyOnMain: Bool { lock.withLock { calls.contains { $0.onMain } } }
    var dsns: [String] { lock.withLock { calls.map(\.dsn) } }

    func record(_ dsn: String) {
        lock.withLock { calls.append((dsn, Thread.isMainThread)) }
    }
}

/// Holds the deferred Sentry start until the test runs it, so "nothing started yet" never depends on timing (PR run
/// 46191537590 saw the real 500 ms deferral fire before the assertion on a slow runner).
private final class HeldStart: @unchecked Sendable {
    private let lock = NSLock()
    private var starts: [@Sendable () -> Void] = []

    var count: Int { lock.withLock { starts.count } }

    func hold(_ start: @escaping @Sendable () -> Void) {
        lock.withLock { starts.append(start) }
    }

    /// Off the main thread, as the app's deferral runs it.
    func runOffMain() async {
        let held = lock.withLock { starts }
        await Task.detached { held.forEach { $0() } }.value
    }
}

/// Launch must not wait for the Keychain or for the Sentry SDK.
@MainActor
struct LaunchPathTests {
    private let dsn = "https://k@h.example.io/1"

    @Test func appStateInitReadsNoKeychainAndStartsNoSentryBeforeItReturns() async {
        let store = SpyTokenStore(tokens: [nil])
        let starts = StartSpy()
        let held = HeldStart()
        let state = AppState(dependencies: LaunchDependencies(
            tokenStore: store, hints: testDefaults(),
            makeTelemetry: {
                Diagnostics.makeTelemetry(dsn: dsn, shares: { true }, startSDK: { dsn, _ in starts.record(dsn) },
                                          deferStart: { held.hold($0) })
            }))
        #expect(store.reads == 0, "AppState.init must not read the Keychain")
        #expect(starts.count == 0, "AppState.init must not start Sentry")
        #expect(held.count == 1, "it hands the start to the deferral instead")
        if case .signedOut = state.account.state {} else { Issue.record("no hint, so the first state is signed out") }

        #expect(await waitUntil { store.reads > 0 }, "the Keychain is read after launch")
        #expect(!store.readOnMain)
        await held.runOffMain()
        #expect(starts.count == 1, "the deferred work starts Sentry once")
        #expect(!starts.anyOnMain, "and off the main thread")
        #expect(starts.dsns == [dsn])
    }

    @Test func sentryStartsOnceOffMainAfterTheDelay() async {
        let starts = StartSpy()
        _ = Diagnostics.makeTelemetry(dsn: dsn, shares: { true }, startSDK: { dsn, _ in starts.record(dsn) })
        #expect(starts.count == 0)
        #expect(await waitUntil { starts.count == 1 })
        #expect(!starts.anyOnMain)
    }

    @Test func sentryNeverStartsWhenSharingIsOffOrThereIsNoDSN() async {
        let starts = StartSpy()
        let held = HeldStart()
        for (raw, shares) in [(dsn, false), ("", true), (nil, true)] as [(String?, Bool)] {
            _ = Diagnostics.makeTelemetry(dsn: raw, shares: { shares }, startSDK: { dsn, _ in starts.record(dsn) },
                                          deferStart: { held.hold($0) })
        }
        #expect(held.count == 0, "no start is even scheduled")
        await held.runOffMain()
        #expect(starts.count == 0)
    }
}
