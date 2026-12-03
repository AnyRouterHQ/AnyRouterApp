import Foundation
import Testing
@testable import AnyRouter

/// The last request a stub saw, with its body read back from the stream URLProtocol hands it.
private final class SeenRequest: @unchecked Sendable {
    private let lock = NSLock()
    private var request: URLRequest?
    private var data: Data?

    func record(_ request: URLRequest) {
        var body = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                body.append(buffer, count: read)
            }
            stream.close()
        }
        lock.withLock {
            self.request = request
            data = body
        }
    }

    var value: URLRequest? { lock.withLock { request } }
    var json: [String: Any]? { lock.withLock { data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } } }
}

struct KeyMintClientTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeClient(_ seen: SeenRequest = SeenRequest(), status: Int = 201, body: String = "{}", nonHTTP: Bool = false)
        -> (KeyMintClient, StubbedAPI)
    {
        let api = StubbedAPI { request in
            seen.record(request)
            return StubRegistry.Reply(status: status, body: Data(body.utf8), nonHTTP: nonHTTP)
        }
        let now = now
        return (KeyMintClient(config: api.config, session: api.session, deviceName: "iPhone", now: { now }), api)
    }

    private let created = #"{"key":"sk-ar-v1-abc","data":{"hash":"h1","name":"AnyRouter for iOS (iPhone)","expires_at":"2027-03-03T09:00:00Z"}}"#

    @Test func theMintIsAPostWithTheClerkTokenANameAndA90DayExpiry() async throws {
        let seen = SeenRequest()
        let (client, api) = makeClient(seen, body: created)
        _ = try await client.mint(bearer: "clerk-jwt")
        let request = try #require(seen.value)
        #expect(request.url?.absoluteString == "https://\(api.host)/api/v1/keys")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer clerk-jwt")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try #require(seen.json)
        // The server requires a name; it is how the person tells this device's key apart in the dashboard.
        #expect(body["name"] as? String == "AnyRouter for iOS (iPhone)")
        #expect(body["expires_at"] as? String == now.addingTimeInterval(90 * 24 * 60 * 60).formatted(.iso8601))
    }

    @Test func a201GivesTheKeyItsHashAndItsExpiry() async throws {
        let (client, _) = makeClient(body: created)
        let minted = try await client.mint(bearer: "clerk-jwt")
        #expect(minted.key == "sk-ar-v1-abc")
        #expect(minted.hash == "h1")
        let expiry = try Date("2027-03-03T09:00:00Z", strategy: .iso8601)
        #expect(minted.expiresAt == expiry)
    }

    @Test func aKeyWithoutAnExpiryHasNone() async throws {
        let (client, _) = makeClient(body: #"{"key":"sk-ar-v1-abc","data":{"hash":"h1"}}"#)
        #expect(try await client.mint(bearer: "t").expiresAt == nil)
    }

    @Test func theFreePlanGateIsARefusalWithTheServerText() async {
        let text = "Free-plan accounts can hold up to 3 active API keys. Delete a key you no longer use, upgrade to Go, or buy credits to create more."
        let (client, _) = makeClient(status: 403, body: #"{"error":{"code":"free_key_cap","message":"\#(text)"}}"#)
        await #expect(throws: ClerkSignInFailure.refused(text)) { try await client.mint(bearer: "t") }
    }

    @Test func aServerErrorIsBusy() async {
        let (client, _) = makeClient(status: 503)
        await #expect(throws: ClerkSignInFailure.busy) { try await client.mint(bearer: "t") }
    }

    /// The server has not yet allowed the native app's session tokens: the person sees the server's reason.
    @Test func anUnverifiedClerkTokenShowsTheServerText() async {
        let (client, _) = makeClient(status: 401, body: #"{"error":{"code":"unauthorized","message":"Clerk token verification failed"}}"#)
        await #expect(throws: ClerkSignInFailure.message("Clerk token verification failed")) { try await client.mint(bearer: "t") }
    }

    @Test func aSuccessWithoutAKeyIsAnError() async {
        let (missing, _) = makeClient(body: #"{"data":{"hash":"h1"}}"#)
        await #expect(throws: ClerkSignInFailure.message("AnyRouter returned no key.")) { try await missing.mint(bearer: "t") }
        let (notJSON, _) = makeClient(body: "<html>")
        await #expect(throws: ClerkSignInFailure.message("AnyRouter returned no key.")) { try await notJSON.mint(bearer: "t") }
    }

    @Test func aResponseThatIsNotHTTPFails() async {
        let (client, _) = makeClient(nonHTTP: true)
        await #expect(throws: ClerkSignInFailure.message("Request failed (HTTP 0).")) { try await client.mint(bearer: "t") }
    }

    @Test func revokeDeletesTheKeyByItsHashWithTheClerkToken() async throws {
        let seen = SeenRequest()
        let (client, api) = makeClient(seen, status: 204)
        try await client.revoke(hash: "h1", bearer: "clerk-jwt")
        let request = try #require(seen.value)
        #expect(request.url?.absoluteString == "https://\(api.host)/api/v1/keys/h1")
        #expect(request.httpMethod == "DELETE")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer clerk-jwt")
    }

    @Test func aFailedRevokeThrows() async {
        let (client, _) = makeClient(status: 500)
        await #expect(throws: ClerkSignInFailure.busy) { try await client.revoke(hash: "h1", bearer: "t") }
    }
}
