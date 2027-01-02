import Foundation
import Testing
@testable import AnyRouter

struct AccountClientTests {
    private final class Seen: @unchecked Sendable {
        var method: String?
        var path: String?
        var auth: String?
        var body: [String: String]?
    }

    private struct FixedTokens: TokenStoring {
        var value: String?
        func token() -> String? { value }
        func clear() {}
    }

    private final class Calls: @unchecked Sendable {
        var count = 0
    }

    private func run(
        status: Int, tokens: String? = "sk-ar-v1-app", calls: Calls = Calls(),
        sessionToken: @escaping @Sendable () async throws -> String = { "eyJ.session" },
        _ call: (AccountClient, FixedTokens) async throws -> Void
    ) async throws -> Seen {
        let seen = Seen()
        let api = StubbedAPI { request in
            calls.count += 1
            seen.method = request.httpMethod
            seen.path = request.url?.path
            seen.auth = request.value(forHTTPHeaderField: "Authorization")
            let stream = request.httpBodyStream
            var data = request.httpBody ?? Data()
            if let stream {
                stream.open()
                var buffer = [UInt8](repeating: 0, count: 4096)
                while stream.hasBytesAvailable {
                    let count = stream.read(&buffer, maxLength: buffer.count)
                    if count <= 0 { break }
                    data.append(buffer, count: count)
                }
                stream.close()
            }
            seen.body = (try? JSONSerialization.jsonObject(with: data)) as? [String: String]
            return .init(status: status, body: Data(#"{"error":{"message":"nope"}}"#.utf8))
        }
        try await call(AccountClient(config: api.config, session: api.session, sessionToken: sessionToken), FixedTokens(value: tokens))
        return seen
    }

    @Test func aReportSendsModelGenerationAndReasonWithTheSessionAndNoText() async throws {
        let report = ReplyReport(modelID: "acme/m", generationID: "gen_1", reason: .unsafe)
        let seen = try await run(status: 201) { client, tokens in try await client.report(report, tokens: tokens) }
        #expect(seen.method == "POST" && seen.path == "/api/v1/me/report")
        // The server takes only a signed-in session here; the device key never goes on these calls.
        #expect(seen.auth == "Bearer eyJ.session")
        #expect(seen.body == ["model_id": "acme/m", "generation_id": "gen_1", "reason": "unsafe"])
    }

    @Test func aReportWithoutAGenerationIdLeavesTheFieldOut() throws {
        let body = try AccountClient.reportBody(ReplyReport(modelID: "m", generationID: nil, reason: .other))
        #expect(String(decoding: body, as: UTF8.self) == #"{"model_id":"m","reason":"other"}"#)
    }

    @Test func deletionSendsTheSession() async throws {
        let seen = try await run(status: 200) { client, tokens in try await client.deleteAccount(tokens: tokens) }
        #expect(seen.method == "DELETE" && seen.path == "/api/v1/me")
        #expect(seen.auth == "Bearer eyJ.session")
    }

    @Test func noClerkSessionAsksToSignInAgainWithoutCallingTheServer() async throws {
        // A key from an older build has no Clerk session behind it.
        let calls = Calls()
        await #expect(throws: AccountClient.SessionNeeded()) {
            _ = try await run(status: 200, calls: calls, sessionToken: { throw ClerkSignInFailure.message("ended") }) { client, tokens in
                try await client.deleteAccount(tokens: tokens)
            }
        }
        let count = calls.count
        #expect(count == 0)
    }

    @Test func aRefusedSessionAsksToSignInAgain() async throws {
        await #expect(throws: AccountClient.SessionNeeded()) {
            _ = try await run(status: 401) { client, tokens in
                try await client.report(ReplyReport(modelID: "m", generationID: nil, reason: .other), tokens: tokens)
            }
        }
        let text = AccountClient.failureText(AccountClient.SessionNeeded(), action: "delete your account")
        #expect(text == "Sign out, then sign in again to delete your account.")
    }

    @Test func aRefusalIsAnErrorToShow() async throws {
        await #expect(throws: AnyRouterError.self) {
            _ = try await run(status: 403) { client, tokens in try await client.deleteAccount(tokens: tokens) }
        }
    }

    @Test func signedOutNeverCallsTheServer() async throws {
        await #expect(throws: AnyRouterError.signedOut) {
            _ = try await run(status: 200, tokens: nil) { client, tokens in
                try await client.report(ReplyReport(modelID: "m", generationID: nil, reason: .other), tokens: tokens)
            }
        }
    }

    @Test func theReportNamesTheServedModelAndTheRequestId() {
        var metadata = ResponseMetadata()
        metadata.servedModelID = "acme/served"
        metadata.requestID = "gen_9"
        let report = ReplyReport.make(modelID: "anyrouter/auto", metadata: metadata, reason: .hateful)
        #expect(report == ReplyReport(modelID: "acme/served", generationID: "gen_9", reason: .hateful))
        #expect(ReplyReport.make(modelID: "m", metadata: nil, reason: .other).modelID == "m")
        #expect(ReplyReport.make(modelID: nil, metadata: nil, reason: .other).modelID == "unknown")
        metadata.servedModelID = ""
        metadata.requestID = ""
        #expect(ReplyReport.make(modelID: "m", metadata: metadata, reason: .other) == ReplyReport(modelID: "m", generationID: nil, reason: .other))
    }

    @Test func theReportMailNamesTheModelReasonAndRequestAndGoesToSupport() throws {
        let report = ReplyReport(modelID: "acme/served", generationID: "gen_9", reason: .hateful)
        let url = try #require(AccountClient.reportMail(report))
        let mail = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(mail.scheme == "mailto")
        #expect(mail.path == AccountClient.supportEmail)
        #expect(mail.queryItems?.first { $0.name == "body" }?.value == "Model: acme/served\nReason: Hateful or harassing\nRequest: gen_9")
    }

    @Test func everyReasonHasATitleAndSignedOutPointsToSupport() {
        #expect(ReportReason.allCases.allSatisfy { !$0.title.isEmpty })
        #expect(AccountClient.failureText(AnyRouterError.signedOut, action: "send a report").contains(AccountClient.supportEmail))
        #expect(AccountClient.failureText(AnyRouterError.badResponse, action: "x") == AnyRouterError.badResponse.localizedDescription)
    }
}
