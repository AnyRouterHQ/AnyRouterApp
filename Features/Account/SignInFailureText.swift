import Foundation

/// The one line a person sees when sign-in fails. The server's own text stays available as `raw`.
enum SignInFailureText {
    static let busy = "AnyRouter is busy. Try again."
    static let offline = "Could not reach AnyRouter. Check your connection and try again."
    static let declined = "Sign-in was declined."
    static let generic = "Sign-in did not work. Try again."

    /// The server would not create a key: a Free-plan limit or a blocked account. Its own text says why and what to do,
    /// so it is shown as written, and trying again gives the same answer.
    static func isRefusal(_ raw: String) -> Bool {
        let text = raw.lowercased()
        return text.contains("free-plan") || text.contains("cannot create api keys")
    }

    static func plain(for raw: String) -> String {
        if isRefusal(raw) { return raw }
        let text = raw.lowercased()
        if text == busy.lowercased() { return busy }
        let offlineMarkers = ["internet connection", "network connection", "timed out", "could not connect", "offline", "hostname could not be found"]
        if offlineMarkers.contains(where: text.contains) { return offline }
        if text.contains("access_denied") || text.contains("denied") { return declined }
        return generic
    }
}
