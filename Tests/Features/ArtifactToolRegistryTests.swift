import SwiftData
import XCTest
@testable import AnyRouter

/// The app's artifact tools replace the AnyRouter MCP server's: its publish takes a visibility and
/// `set_artifact_visibility` can make an artifact public, which in the app only the viewer's Visibility menu does.
@MainActor
final class ArtifactToolRegistryTests: XCTestCase {
    private let listing = """
        {"jsonrpc":"2.0","id":0,"result":{"tools":[
          {"name":"list_artifacts","description":"List","inputSchema":{"type":"object"},"annotations":{"readOnlyHint":true}},
          {"name":"publish_artifact","description":"Publish","inputSchema":{"type":"object","properties":{"visibility":{"type":"string"}}}},
          {"name":"set_artifact_visibility","description":"Visibility","inputSchema":{"type":"object"}},
          {"name":"get_credits","description":"Balance","inputSchema":{"type":"object"},"annotations":{"readOnlyHint":true}}
        ]}}
        """

    private struct Allows: ToolApproving {
        func decide(_ request: ToolApprovalRequest) async -> ToolDecision { .allowOnce }
    }

    func testTheBuiltInArtifactToolsDropTheAnyRouterServersArtifactTools() async throws {
        let listing = self.listing
        MCPStubProtocol.register(host: MCPServer.anyRouter.url.host()!) { request in
            request.rpcMethod == "tools/list" ? MCPFixtures.reply(listing, to: request) : standardMCPHandler()(request)
        }
        let store = IntegrationsStore(defaults: testDefaults(), credentials: FakeCredentialStore(),
                                      anyRouterToken: { "sk-ar-test" }, session: MCPStubProtocol.session())
        await store.accountChanged(signedIn: true)?.value
        XCTAssertEqual(store.state(for: .anyRouter).status, .connected)
        for tool in store.state(for: .anyRouter).tools { store.setEnabled(true, tool: tool, on: .anyRouter) }
        let registry = ToolRegistry(integrations: store, builtIns: [], defaults: testDefaults())

        var plain = ToolContext()
        plain.modelSource = .anyrouter
        plain.onlyForced = false
        let before = try XCTUnwrap(registry.makeHost(approver: Allows(), context: plain)).specs.map(\.name)
        XCTAssertTrue(before.contains("publish_artifact") && before.contains("set_artifact_visibility"), "\(before)")

        var withArtifacts = plain
        let container = try ModelContainer.anyRouter(inMemory: true)
        withArtifacts.memoryTools = ArtifactStore(context: container.mainContext).tools(publishing: nil)
        let after = try XCTUnwrap(registry.makeHost(approver: Allows(), context: withArtifacts)).specs.map(\.name)
        XCTAssertTrue(after.contains("create_artifact") && after.contains("get_credits"), "\(after)")
        XCTAssertFalse(after.contains { $0.contains("artifact") && !["create_artifact", "update_artifact"].contains($0) },
                       "no MCP artifact tool, not even under a prefixed name: \(after)")
    }
}
