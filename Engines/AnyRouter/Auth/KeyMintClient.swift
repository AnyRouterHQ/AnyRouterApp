import Foundation

/// `POST /keys` mints this device's key and `DELETE /keys/{hash}` revokes it, both with a Clerk session token as the
/// Bearer.
struct KeyMintClient: KeyMinting {
    /// Refusals the server explains in its own text: Free-plan limits and blocked accounts.
    static let refusalCodes: Set<String> = ["free_key_restricted", "free_key_ip_limit", "free_key_cap", "account_banned"]
    /// How long a key lives. Past it, the app mints the next one from the Clerk session.
    static let lifetime: TimeInterval = 90 * 24 * 60 * 60

    var config: AnyRouterConfig = .standard
    var session: URLSession = .shared
    /// Names the key in the dashboard. On iOS 16 and later this is the model ("iPhone"), which is all an app may read.
    var deviceName: String
    var now: @Sendable () -> Date = { Date() }

    func mint(bearer: String) async throws -> MintedKey {
        var request = makeRequest("keys", method: "POST", bearer: bearer)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "name": "AnyRouter for iOS (\(deviceName))",
            "expires_at": now().addingTimeInterval(Self.lifetime).formatted(.iso8601),
        ])
        let (data, status) = try await send(request)
        guard status == 201 else { throw Self.failure(data, status: status) }
        return try Self.parse(data)
    }

    func revoke(hash: String, bearer: String) async throws {
        var request = makeRequest("keys/\(hash)", method: "DELETE", bearer: bearer)
        // Sign-out waits on this, so an unreachable server must not hold it for the default minute.
        request.timeoutInterval = 10
        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else { throw Self.failure(data, status: status) }
    }

    /// The 201 body: `{"key": "sk-ar-…", "data": {"hash": …, "expires_at": …}}`.
    static func parse(_ data: Data) throws -> MintedKey {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let meta = json?["data"] as? [String: Any]
        guard let key = json?["key"] as? String, key.hasPrefix("sk-ar-"), let hash = meta?["hash"] as? String, !hash.isEmpty else {
            throw ClerkSignInFailure.message("AnyRouter returned no key.")
        }
        let expiry = (meta?["expires_at"] as? String).flatMap { try? Date($0, strategy: .iso8601) }
        return MintedKey(key: key, hash: hash, expiresAt: expiry)
    }

    static func failure(_ data: Data, status: Int) -> ClerkSignInFailure {
        if (500..<600).contains(status) { return .busy }
        let message = AnyRouterError.message(from: data, status: status)
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        if let code = (json?["error"] as? [String: Any])?["code"] as? String, refusalCodes.contains(code) {
            return .refused(message)
        }
        return .message(message)
    }

    private func makeRequest(_ path: String, method: String, bearer: String) -> URLRequest {
        var request = URLRequest(url: config.baseURL.appending(path: path))
        request.httpMethod = method
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return (data, 0) }
        return (data, http.statusCode)
    }
}
