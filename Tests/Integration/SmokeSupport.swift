import Foundation

/// Real-model smoke tests only run in `model-smoke.yml`, which sets these (as `TEST_RUNNER_*` on xcodebuild).
enum SmokeEnv {
    private static let env = ProcessInfo.processInfo.environment

    static var enabled: Bool { env["ANYROUTER_SMOKE"] == "1" }
    static var ggufPath: String? { env["ANYROUTER_SMOKE_GGUF_PATH"] }
    static var ggufSHA256: String? { env["ANYROUTER_SMOKE_GGUF_SHA256"] }
    /// `1` when the GGUF is not a catalog model (a Hugging Face repo and file given to the workflow at run time).
    /// Then reports must not name the model.
    static var external: Bool { env["ANYROUTER_SMOKE_EXTERNAL"] == "1" }
    static var entryJSON: String? { env["ANYROUTER_SMOKE_ENTRY_JSON"].flatMap { $0.isEmpty ? nil : $0 } }
    /// Projector file next to the GGUF (same folder) and its sha256, for the image test. Empty or unset for a text-only model.
    static var mmprojFile: String? { env["ANYROUTER_SMOKE_MMPROJ_FILE"].flatMap { $0.isEmpty ? nil : $0 } }
    static var mmprojSHA256: String? { env["ANYROUTER_SMOKE_MMPROJ_SHA256"].flatMap { $0.isEmpty ? nil : $0 } }
    static var maxTokens: Int? { env["ANYROUTER_SMOKE_MAX_TOKENS"].flatMap { Int($0) } }
    static var agentEvalJSON: String? { env["ANYROUTER_SMOKE_AGENT_EVAL_JSON"].flatMap { $0.isEmpty ? nil : $0 } }
    static var judgeKey: String? { env["ANYROUTER_E2E_API_KEY"].flatMap { $0.isEmpty ? nil : $0 } }
    static var judgeBase: String? { env["ANYROUTER_SMOKE_JUDGE_BASE"] }
    static var judgeModel: String? { env["ANYROUTER_SMOKE_JUDGE_MODEL"] }
    /// Minutes one agent eval set may run before its remaining cases are reported as not run.
    static var evalMinutes: Double? { env["ANYROUTER_SMOKE_EVAL_MINUTES"].flatMap { Double($0) } }
    static var mlxTokenizerDir: String? { env["ANYROUTER_SMOKE_MLX_TOKENIZER_DIR"] }
}

enum SmokeReport {
    static func record(_ key: String, _ value: String) {
        guard let path = ProcessInfo.processInfo.environment["ANYROUTER_SMOKE_REPORT"] else { return }
        let clean = value.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "|", with: "\\|")
        let row = Data("| \(key) | \(clean) |\n".utf8)
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: row)
    }
}
