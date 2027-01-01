import Foundation

struct AnyRouterConfig: Sendable {
    var baseURL = URL(string: "https://anyrouter.dev/api/v1")!
    var origin = URL(string: "https://anyrouter.dev")!
    var clientName = "AnyRouter for iOS"
    /// Attribution: identifies this app in AnyRouter's app analytics.
    var referer = "https://github.com/AnyRouterHQ/AnyRouterApp"
    var source = "ios-app"
    var categories = "general-chat"

    var version: String { Bundle.main.infoString("CFBundleShortVersionString", default: "0") }

    static let standard = AnyRouterConfig()

    func applyHeaders(_ request: inout URLRequest, key: String?) {
        if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        request.setValue(referer, forHTTPHeaderField: "HTTP-Referer")
        request.setValue(clientName, forHTTPHeaderField: "X-AnyRouter-Title")
        request.setValue(source, forHTTPHeaderField: "X-AnyRouter-Source")
        request.setValue(version, forHTTPHeaderField: "X-AnyRouter-Version")
        request.setValue(categories, forHTTPHeaderField: "X-AnyRouter-Categories")
    }
}

enum AnyRouterError: LocalizedError, Equatable {
    case signedOut
    case http(status: Int, message: String)
    case stream(String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .signedOut: return "Sign in with AnyRouter to use cloud models."
        case .http(_, let message): return message
        case .stream(let message): return message
        case .badResponse: return "AnyRouter returned an unexpected response."
        }
    }

    /// HTTP status of a response, 0 when it is not an HTTP response.
    static func status(of response: URLResponse) -> Int {
        (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    /// Throws `.http` with the body's message unless `status` is 2xx. Callers that treat a status differently check it first.
    static func requireSuccess(_ data: Data, status: Int) throws {
        guard (200..<300).contains(status) else {
            throw AnyRouterError.http(status: status, message: message(from: data, status: status))
        }
    }

    /// Pulls `error.message` (or OAuth `error_description`) out of an error body.
    static func message(from data: Data, status: Int) -> String {
        ServerMessage.withoutPurchaseSteps(rawMessage(from: data, status: status))
    }

    private static func rawMessage(from data: Data, status: Int) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = json["error"] as? [String: Any], let text = error["message"] as? String, !text.isEmpty {
                return text
            }
            if let text = json["error_description"] as? String, !text.isEmpty { return text }
            if let text = json["message"] as? String, !text.isEmpty { return text }
            if let text = json["error"] as? String, !text.isEmpty { return text }
        }
        return "Request failed (HTTP \(status))."
    }
}
