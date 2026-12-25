import SwiftUI

enum ToolApprovalPrompt {
    static let maxArgumentCharacters = 300

    static func title(for request: ToolApprovalRequest) -> String {
        if let change = request.change { return AppChangeLogic.card(for: change).title }
        return "Allow \(request.spec.title ?? request.spec.name)?"
    }

    /// The web site the call goes to, nil when it has no address. With several sites it says how many, because naming the
    /// first would hide the others; the message has every address.
    static func site(for request: ToolApprovalRequest) -> String? {
        var hosts: [String] = []
        for url in request.urls {
            if let host = URL(string: url)?.host(), !hosts.contains(host) { hosts.append(host) }
        }
        guard hosts.count > 1 else { return hosts.first }
        return String(localized: "\(hosts.count) sites")
    }

    /// Longest address the message shows; an address is never cut short of this, because the user decides on it.
    static let maxAddressCharacters = 2_000

    static func message(for request: ToolApprovalRequest) -> String {
        var lines: [String] = []
        if let bot = request.botName { lines.append("The bot “\(plainName(bot))” asks.") }
        if let asker = request.asker {
            let channel = "the channel “\(plainName(asker.channelName))”"
            lines.append(asker.askedBy.map { "“\(plainName($0))” gave it this task in \(channel)." } ?? "It works in \(channel).")
            if asker.readOutside { lines.append("It has read text that is not yours, such as a web page.") }
        }
        if let change = request.change { return (lines + [AppChangeLogic.card(for: change).text]).joined(separator: "\n") }
        lines.append(request.serverName)
        if let reason = request.reason { lines.append(reason) }
        if request.urls.isEmpty {
            lines.append(compactJSON(request.call.argumentsJSON))
        } else {
            lines += request.urls.map { String($0.prefix(maxAddressCharacters)) }
        }
        return lines.joined(separator: "\n")
    }

    static let maxNameCharacters = 40

    /// A name from the user or from the server, on one line and without the marks that end the quotation or turn the
    /// direction of the text, so it cannot pass for words of the app.
    static func plainName(_ name: String) -> String {
        let line = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let kept = line.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: false
            // The joiner inside an emoji.
            case .format: scalar.value == 0x200D
            default: !"“”\"".unicodeScalars.contains(scalar)
            }
        }
        let plain = String(String.UnicodeScalarView(kept))
        return plain.count > maxNameCharacters ? String(plain.prefix(maxNameCharacters)) + "…" : plain
    }

    static func compactJSON(_ text: String, limit: Int = maxArgumentCharacters) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var compact = trimmed
        if let data = trimmed.data(using: .utf8),
            let value = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed),
            let out = try? JSONSerialization.data(
                withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]),
            let string = String(data: out, encoding: .utf8) {
            compact = string
        }
        guard compact.count > limit else { return compact }
        return String(compact.prefix(limit)) + "…"
    }
}

extension View {
    /// Asks before a tool that is not read-only runs. Dismissing the dialog without a choice denies the call.
    /// `isInline` says a call id already shows its approval card in the chat (decision D27); those skip the dialog.
    func toolApprovalDialog(_ center: ToolApprovalCenter, isInline: @escaping (String) -> Bool = { _ in false }) -> some View {
        modifier(ToolApprovalDialog(center: center, isInline: isInline))
    }
}

private struct ToolApprovalDialog: ViewModifier {
    let center: ToolApprovalCenter
    let isInline: (String) -> Bool
    /// A button just answered; the dismissal that follows in the same turn must not deny the next request in the queue.
    @State private var answered = false

    func body(content: Content) -> some View {
        content.confirmationDialog(
            center.pending.map { ToolApprovalPrompt.title(for: $0.request) } ?? "",
            isPresented: Binding(
                get: { center.pending.map { !isInline($0.request.call.id) } ?? false },
                set: { shown in
                    guard !shown else { return }
                    if !answered { center.resolveCurrent(.deny) }
                }),
            titleVisibility: .visible,
            presenting: center.pending
        ) { entry in
            Button("Allow once") { answer(.allowOnce) }
                .accessibilityIdentifier("tool-approval.allow-once")
            // Nothing that writes or calls out is remembered (D28, LA1); only the first-use note about a public web
            // service is shown once per service.
            if entry.request.canRemember {
                Button("Allow, don't show again") { answer(.alwaysAllow) }
                    .accessibilityIdentifier("tool-approval.always-allow")
            }
            Button("Don't allow", role: .cancel) { answer(.deny) }
                .accessibilityIdentifier("tool-approval.deny")
        } message: { entry in
            Text(ToolApprovalPrompt.message(for: entry.request))
        }
    }

    private func answer(_ decision: ToolDecision) {
        answered = true
        center.resolveCurrent(decision)
        Task { @MainActor in
            await Task.yield()
            answered = false
        }
    }
}
