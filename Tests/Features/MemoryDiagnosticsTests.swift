import Testing
@testable import AnyRouter

/// Settings › Diagnostics reads whether this install has the large address space from the two signed entitlements. iOS
/// grants it for either one, so an install with only the increased memory limit still opens a 6.9 GB model file.
struct MemoryDiagnosticsTests {
    private func diagnostics(increasedMemory: Bool?, extendedAddressing: Bool?) -> MemoryDiagnostics {
        var diagnostics = MemoryDiagnostics.empty
        diagnostics.entitlementSigned = increasedMemory
        diagnostics.extendedAddressingSigned = extendedAddressing
        return diagnostics
    }

    @Test(arguments: [(false, false, false), (true, false, true), (false, true, true), (true, true, true)])
    func eitherEntitlementGivesTheLargeAddressSpace(increasedMemory: Bool, extendedAddressing: Bool, large: Bool) {
        #expect(diagnostics(increasedMemory: increasedMemory, extendedAddressing: extendedAddressing).largeAddressSpace == large)
    }

    @Test func anUnreadableSignatureIsUnknownNotNo() {
        #expect(MemoryDiagnostics.empty.largeAddressSpace == nil)
        #expect(diagnostics(increasedMemory: true, extendedAddressing: nil).largeAddressSpace == nil)
    }
}
