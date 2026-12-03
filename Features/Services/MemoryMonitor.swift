import Foundation
import Observation

struct MemoryReadout: Equatable, Sendable {
    var footprintBytes: Int64
    var availableBytes: Int64
}

struct MemoryDiagnostics: Equatable, Sendable {
    var footprintBytes: Int64
    var availableBytes: Int64
    var physicalBytes: Int64
    var budgetBytes: Int64
    var limitBytes: Int64
    var entitlementSigned: Bool?
    var extendedAddressingSigned: Bool? = nil
    var mappableBytes: Int64? = nil
    /// Whether iOS gives this install the large address space (64 GB). The kernel grants it for either entitlement, not
    /// only the extended one (proc_apply_jit_and_vm_policies in XNU's bsd/kern/kern_exec.c). Without it no file over about
    /// 5.4 GiB can be opened in one piece. Nil when the signature cannot be read.
    var largeAddressSpace: Bool? {
        guard let entitlementSigned, let extendedAddressingSigned else { return nil }
        return entitlementSigned || extendedAddressingSigned
    }
    var modelChecks: [ModelCheck] = []

    struct ModelCheck: Equatable, Sendable {
        var name: String
        var verdict: String
    }

    static let empty = MemoryDiagnostics(
        footprintBytes: 0, availableBytes: 0, physicalBytes: 0, budgetBytes: 0, limitBytes: 0, entitlementSigned: nil)
}

@MainActor @Observable
final class MemoryMonitor {
    private(set) var readout = MemoryReadout(footprintBytes: 0, availableBytes: 0)
    private(set) var loadedModelID: String?

    @ObservationIgnored private let read: @Sendable () -> MemoryReadout
    @ObservationIgnored private let loaded: @Sendable () async -> String?
    @ObservationIgnored private let unloadAll: @Sendable () async -> Void
    @ObservationIgnored private let readDiagnostics: @Sendable () -> MemoryDiagnostics
    @ObservationIgnored private var backgroundTimer: Task<Void, Never>?
    @ObservationIgnored private var scenes: [UUID: Bool] = [:]

    init(read: @escaping @Sendable () -> MemoryReadout,
         loaded: @escaping @Sendable () async -> String?,
         unload: @escaping @Sendable () async -> Void,
         diagnostics: @escaping @Sendable () -> MemoryDiagnostics = { .empty }) {
        self.read = read
        self.loaded = loaded
        self.unloadAll = unload
        self.readDiagnostics = diagnostics
        self.readout = read()
    }

    static func inert() -> MemoryMonitor {
        MemoryMonitor(read: { MemoryReadout(footprintBytes: 0, availableBytes: 0) }, loaded: { nil }, unload: {})
    }

    /// A full reading, taken off the main actor (it reads the app's code signature from disk).
    func diagnostics() async -> MemoryDiagnostics {
        let read = readDiagnostics
        return await Task.detached(priority: .utility) { read() }.value
    }

    func refresh() async {
        // Publish only a change: each write wakes every view that reads the monitor.
        let latest = read()
        if latest != readout { readout = latest }
        let id = await loaded()
        if id != loadedModelID { loadedModelID = id }
    }

    func unload() async {
        await unloadAll()
        await refresh()
    }

    /// Each window (scene) reports its phase. A model left loaded while every window is in the background is the
    /// first reason the system ends the app, so it is handed back after `delay`. Any window coming back cancels the
    /// wait, so a model another iPad window is using is never unloaded. A reply that is still running keeps its own
    /// reference to the model, so this never cuts it short.
    func scene(_ id: UUID, inBackground: Bool, after delay: Duration = .seconds(300)) {
        scenes[id] = inBackground
        reschedule(after: delay)
    }

    func sceneClosed(_ id: UUID, after delay: Duration = .seconds(300)) {
        scenes[id] = nil
        reschedule(after: delay)
    }

    private func reschedule(after delay: Duration) {
        backgroundTimer?.cancel()
        backgroundTimer = nil
        guard !scenes.isEmpty, scenes.values.allSatisfy({ $0 }) else { return }
        backgroundTimer = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.unload()
        }
    }
}
