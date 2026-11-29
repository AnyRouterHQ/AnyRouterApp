import Foundation

/// Prompt-cache hints for a chat's requests (agent v2 U16): the chat's id on each one, and cache breakpoints for
/// Anthropic models once `breakpointsOn` is.
struct CloudCacheMiddleware: ModelMiddleware {
    /// Off until CloudCacheLiveTests passes: AnyRouter documents `cache_control` on Anthropic's messages API, and whether
    /// it reaches Anthropic through the chat completions API the app uses is not yet seen on a live call.
    static let breakpointsOn = false

    let sessionID: UUID
    var breakpoints = CloudCacheMiddleware.breakpointsOn

    func prepare(_ request: ModelRequest, for model: ModelDescriptor) -> ModelRequest {
        var next = request
        next.sessionID = sessionID
        next.cacheBreakpoints = breakpoints && Self.isAnthropic(model)
        return next
    }

    /// Other providers cache on their own (OpenAI from 1,024 tokens) and read no breakpoints.
    static func isAnthropic(_ model: ModelDescriptor) -> Bool {
        AnyRouterEngine.wireModelID(model.id).hasPrefix("anthropic/")
    }
}
