import Foundation

enum SettingsLogic {
    static let diagnosticsTapCount = 7

    /// Diagnostics: what the fit check guesses for a model on this device. When it doubts the model, the line names the
    /// rule that decided and that rule's numbers, so one screenshot shows which guess is wrong. It blocks nothing: the
    /// model stays pickable and llama.cpp tries.
    static func fitVerdict(_ estimate: FitEstimate, memory: DeviceMemory) -> String {
        let tokens = estimate.context.formatted(.number.grouping(.automatic))
        switch estimate.verdict {
        case .runsWell: return "Runs in memory · \(tokens) tokens"
        case .tight: return "Runs in memory, tight · \(tokens) tokens"
        case .streamed: return "Streams from storage · \(tokens) tokens"
        case .wontFit:
            if estimate.cannotMap, let mappable = memory.mappableBytes {
                return "May not load · address-space probe: the file is \(FitFormat.gigabytes(estimate.fileBytes)), one mapping can take \(FitFormat.gigabytes(mappable))"
            }
            if let streamsOn = estimate.streamsOn {
                let has = DeviceClass.nearest(physicalBytes: memory.physicalBytes)
                return "May not load · streaming rule: needs a \(streamsOn.rawValue) GB class, this device has \(FitFormat.gigabytes(memory.physicalBytes)) installed (\(has.rawValue) GB class)"
            }
            return "May not load · budget rule: needs ~\(FitFormat.gigabytes(estimate.totalBytes)), the budget is ~\(FitFormat.gigabytes(estimate.deviceBudgetBytes))"
        }
    }

    static var appVersion: String { Bundle.main.infoString("CFBundleShortVersionString", default: "1.0") }
    static var appBuild: String { Bundle.main.infoString("CFBundleVersion", default: "1") }

    static var appCommit: String { Bundle.main.infoString("ARGitCommit", default: "dev") }

    /// "0.1.0 (123) · abc1234": the CI run number and commit tell builds apart.
    static func versionText(version: String, build: String, commit: String? = nil) -> String {
        let base = "\(version) (\(build))"
        guard let commit, !commit.isEmpty else { return base }
        return "\(base) · \(commit)"
    }

    /// Plain facts for a bug report. No account, device name or paths.
    static func diagnostics(version: String, build: String, system: String) -> String {
        "AnyRouter \(versionText(version: version, build: build, commit: appCommit))\niOS \(system)"
    }

    static func localModelsSubtitle(installedCount: Int, usedBytes: Int64) -> String? {
        guard installedCount > 0 else { return nil }
        return "\(installedCount) installed · \(FitFormat.gigabytes(usedBytes))"
    }

    static func anyRouterModelsSubtitle(starredCount: Int) -> String? {
        starredCount > 0 ? "\(starredCount) starred" : nil
    }

    static func responseDetailsPreviewLabel(_ shown: Bool) -> String {
        shown ? "Preview: a reply with the model, cost and speed under it" : "Preview: a reply with nothing under it but its actions"
    }

    static func conversationCountText(_ count: Int) -> String {
        switch count {
        case 0: "There are no conversations on this device."
        case 1: "1 conversation is stored on this device."
        default: "\(count) conversations are stored on this device."
        }
    }

    static func deleteConversationsMessage(_ count: Int) -> String {
        let what = count == 1 ? "1 conversation, its messages" : "\(count) conversations, their messages"
        return "This deletes \(what) and the files that chats saved from this device. This can't be undone."
    }

    static func parseRepo(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://huggingface.co/", "http://huggingface.co/", "huggingface.co/"] where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        let owner = String(parts[0]), name = String(parts[1])
        for part in [owner, name] {
            guard !part.isEmpty, part.contains(where: { $0 != "." }), part.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        }
        return "\(owner)/\(name)"
    }
}

/// Third-party licenses shown in Settings (kept in step with THIRD_PARTY_NOTICES.md).
struct LicenseNotice: Identifiable, Equatable {
    var name: String
    var copyright: [String]
    var license: String
    var url: String
    var id: String { name }

    static let all: [LicenseNotice] = [
        LicenseNotice(
            name: "MarkdownUI",
            copyright: ["Copyright (c) 2020 Guillermo Gonzalez"],
            license: "MIT License",
            url: "https://github.com/gonzalezreal/swift-markdown-ui"
        ),
        LicenseNotice(
            name: "SwiftMath",
            copyright: ["Copyright (c) 2023 Computer Inspirations", "Copyright (c) 2013 MathChat"],
            license: "MIT License. Math fonts: SIL Open Font License and GUST Font License.",
            url: "https://github.com/mgriebling/SwiftMath"
        ),
        LicenseNotice(
            name: "llama.cpp",
            copyright: ["Copyright (c) 2023-2026 The ggml authors"],
            license: "MIT License",
            url: "https://github.com/ggml-org/llama.cpp"
        ),
        LicenseNotice(
            name: "tinyasr",
            copyright: ["Telegram Messenger and the tinyasr authors"],
            license: "Apache License 2.0 (code and speech models). Models trained mainly on YODAS v3 (ESPnet, CC BY 3.0).",
            url: "https://github.com/dkaraush/tinyasr"
        ),
        LicenseNotice(
            name: "Silero VAD",
            copyright: ["Copyright (c) 2020-present Silero Team"],
            license: "MIT License",
            url: "https://github.com/snakers4/silero-vad"
        ),
        LicenseNotice(
            name: "lobe-icons",
            copyright: ["Copyright (c) 2023 LobeHub"],
            license: "MIT License. Logos are trademarks of their owners.",
            url: "https://github.com/lobehub/lobe-icons"
        ),
        LicenseNotice(
            name: "Clerk iOS SDK",
            copyright: ["Copyright (c) 2023 Clerk"],
            license: "MIT License",
            url: "https://github.com/clerk/clerk-ios"
        ),
        LicenseNotice(
            name: "Nuke",
            copyright: ["Copyright (c) 2015-2026 Alexander Grebenyuk"],
            license: "MIT License",
            url: "https://github.com/kean/Nuke"
        ),
        LicenseNotice(
            name: "PhoneNumberKit",
            copyright: ["Copyright (c) 2018 Roy Marmelstein", "Copyright (c) 2026 Bruno Guidolim and contributors"],
            license: "MIT License",
            url: "https://github.com/PhoneNumberKit/PhoneNumberKit"
        ),
    ]
}
