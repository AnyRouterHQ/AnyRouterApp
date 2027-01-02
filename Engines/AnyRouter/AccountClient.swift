import Foundation

/// Why a user reports a reply. The raw values are the words `POST /me/report` accepts.
enum ReportReason: String, CaseIterable, Sendable {
    case unsafe, sexual, hateful, illegal, inaccurate, other

    var title: String {
        switch self {
        case .unsafe: "Harmful or dangerous"
        case .sexual: "Sexual content"
        case .hateful: "Hateful or harassing"
        case .illegal: "Illegal"
        case .inaccurate: "Wrong or misleading"
        case .other: "Something else"
        }
    }
}

/// What a report carries: the model, the reply's request id when the server sent one, and the reason. Never the reply text.
struct ReplyReport: Equatable, Sendable {
    var modelID: String
    var generationID: String?
    var reason: ReportReason

    static func make(modelID: String?, metadata: ResponseMetadata?, reason: ReportReason) -> ReplyReport {
        let served = metadata?.servedModelID.flatMap { $0.isEmpty ? nil : $0 }
        let requestID = metadata?.requestID.flatMap { $0.isEmpty ? nil : $0 }
        return ReplyReport(modelID: served ?? modelID ?? "unknown", generationID: requestID, reason: reason)
    }
}

/// The account calls that need the signed-in Clerk session: `POST /me/report` and `DELETE /me`. The server refuses
/// every API key there, the device key included, so a leaked key cannot delete an account.
struct AccountClient: Sendable {
    /// No Clerk session stands behind the device key (a sign-in from an older build, or a session that ended), or the
    /// server refused the one sent. Signing out and in again fixes both.
    struct SessionNeeded: Error, Equatable {}

    var config: AnyRouterConfig = .standard
    var session: URLSession = .shared
    /// A fresh Clerk session token for the Bearer header.
    var sessionToken: @Sendable () async throws -> String

    func report(_ report: ReplyReport, tokens: any TokenStoring) async throws {
        try await send(method: "POST", path: "me/report", body: Self.reportBody(report), tokens: tokens)
    }

    /// Deletes the signed-in account on the server. The caller signs out on the device after it returns.
    func deleteAccount(tokens: any TokenStoring) async throws {
        try await send(method: "DELETE", path: "me", body: nil, tokens: tokens)
    }

    private func send(method: String, path: String, body: Data?, tokens: any TokenStoring) async throws {
        guard tokens.token() != nil else { throw AnyRouterError.signedOut }
        let bearer: String
        do {
            bearer = try await sessionToken()
        } catch is ClerkSignInFailure {
            throw SessionNeeded()
        }
        var request = URLRequest(url: config.baseURL.appending(path: path), timeoutInterval: 30)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        config.applyHeaders(&request, key: bearer)
        request.httpBody = body
        let (data, response) = try await session.data(for: request)
        let status = AnyRouterError.status(of: response)
        if status == 401 { throw SessionNeeded() }
        guard (200..<300).contains(status) else {
            throw AnyRouterError.http(status: status, message: AnyRouterError.message(from: data, status: status))
        }
    }

    static func reportBody(_ report: ReplyReport) throws -> Data {
        var body: [String: Any] = ["model_id": report.modelID, "reason": report.reason.rawValue]
        if let id = report.generationID { body["generation_id"] = id }
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    static let supportEmail = "support@anyrouter.dev"

    /// A report as an email to support, for a device that is not signed in. Like the server report, it has no chat text.
    static func reportMail(_ report: ReplyReport) -> URL? {
        var lines = ["Model: \(report.modelID)", "Reason: \(report.reason.title)"]
        if let id = report.generationID { lines.append("Request: \(id)") }
        var mail = URLComponents()
        mail.scheme = "mailto"
        mail.path = supportEmail
        mail.queryItems = [
            URLQueryItem(name: "subject", value: "Report a reply"),
            URLQueryItem(name: "body", value: lines.joined(separator: "\n")),
        ]
        return mail.url
    }

    /// Plain words for a failed report or deletion. A signed-out device is told where else to reach support.
    static func failureText(_ error: any Error, action: String) -> String {
        if let known = error as? AnyRouterError, known == .signedOut {
            return "Sign in with AnyRouter to \(action), or email \(supportEmail)."
        }
        if error is SessionNeeded {
            return "Sign out, then sign in again to \(action)."
        }
        return error.localizedDescription
    }
}
