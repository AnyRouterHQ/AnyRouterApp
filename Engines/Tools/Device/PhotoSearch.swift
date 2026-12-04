import Foundation

/// What `find_photos` asks the photo library for. `before` is the first moment that is too late.
struct PhotoQuery: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case photo, video, screenshot, live, panorama
    }

    var from: Date?
    var before: Date?
    var kind: Kind?
    var favoritesOnly = false
    var limit = 10
}

/// One photo or video as the model reads it: details only, never the picture.
struct PhotoHit: Equatable, Sendable {
    var date: Date?
    var kind: PhotoQuery.Kind
    var width: Int
    var height: Int
    var duration: Double
    var isFavorite: Bool
}

/// The newest `limit` matches and how many matched in all.
struct PhotoSearchResult: Equatable, Sendable {
    var hits: [PhotoHit]
    var total: Int
}

/// The photo library behind `find_photos`, so tests use a fake.
protocol PhotoLibrarySearching: Sendable {
    func search(_ query: PhotoQuery) async throws -> PhotoSearchResult
}

/// `find_photos`: photos and videos by date, kind and favorites (device tools D4). It reads the library's details only,
/// so what a picture shows stays out of the chat. The first use asks for the photo library behind a card.
struct FindPhotosTool: BuiltInTool {
    static let defaultLimit = 10
    static let maxLimit = 25

    let library: any PhotoLibrarySearching
    var timeZone: TimeZone = .autoupdatingCurrent

    let name = "find_photos"
    let title = "Find photos"
    let summary = "Find photos and videos by date and kind"
    let description = "Find photos and videos in the user's photo library by date, kind and favorites, newest first. It lists the date, size and kind only: it cannot see what a picture shows. Dates are YYYY-MM-DD on the phone's calendar."
    let schema: JSONSchema = #"{"type":"object","properties":{"from":{"type":"string","description":"First day, YYYY-MM-DD."},"to":{"type":"string","description":"Last day, YYYY-MM-DD."},"kind":{"type":"string","enum":["photo","video","screenshot","live","panorama"]},"favorites":{"type":"boolean","description":"Only favorites."},"limit":{"type":"integer","description":"How many, 1 to 25. Default 10."}}}"#
    let sideEffect: ToolSideEffect = .sensitiveRead
    let permission: DevicePermission? = .photos

    func run(_ arguments: JSONValue) async throws -> String {
        let query = try query(from: arguments)
        let found: PhotoSearchResult
        do {
            found = try await library.search(query)
        } catch {
            throw BuiltInToolError("The photo library did not answer: \(error.localizedDescription)")
        }
        guard found.total > 0 else { return "No photos or videos match." }
        let header = found.total > found.hits.count
            ? "Found \(found.total) matches, showing the newest \(found.hits.count):"
            : "Found \(found.total) \(found.total == 1 ? "match" : "matches"), newest first:"
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = timeZone
        format.dateFormat = "EEE d MMM yyyy HH:mm"
        let lines = found.hits.map { "- " + line(for: $0, format: format) }
        return ([header] + lines + ["Only details are listed: this tool cannot see what a picture shows."]).joined(separator: "\n")
    }

    private func line(for hit: PhotoHit, format: DateFormatter) -> String {
        var parts = [hit.date.map(format.string(from:)) ?? "undated", hit.kind.rawValue, "\(hit.width) x \(hit.height)"]
        if hit.kind == .video { parts.append("\(Int(hit.duration.rounded())) s") }
        if hit.isFavorite { parts.append("favorite") }
        return parts.joined(separator: ", ")
    }

    private func query(from arguments: JSONValue) throws -> PhotoQuery {
        var query = PhotoQuery()
        query.from = try arguments["from"]?.string.map(day)
        if let last = try arguments["to"]?.string.map(day) {
            query.before = Calendar.gregorian(in: timeZone).date(byAdding: .day, value: 1, to: last)
        }
        if let from = query.from, let before = query.before, from >= before {
            throw BuiltInToolError("The \"from\" day is after the \"to\" day.")
        }
        if let kind = arguments["kind"]?.string {
            guard let known = PhotoQuery.Kind(rawValue: kind.lowercased()) else {
                throw BuiltInToolError("Unknown kind “\(kind)”. Use photo, video, screenshot, live or panorama.")
            }
            query.kind = known
        }
        query.favoritesOnly = arguments["favorites"]?.bool ?? false
        let asked = arguments["limit"]?.number.map { Int($0.rounded()) } ?? Self.defaultLimit
        query.limit = min(max(asked, 1), Self.maxLimit)
        return query
    }

    /// The start of the day `text` names as YYYY-MM-DD.
    private func day(_ text: String) throws -> Date {
        let unreadable = BuiltInToolError("Could not read the date “\(text)”. Give it as YYYY-MM-DD.")
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { throw unreadable }
        let calendar = Calendar.gregorian(in: timeZone)
        let wanted = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard wanted.isValidDate(in: calendar), let date = calendar.date(from: wanted) else { throw unreadable }
        return date
    }
}

private extension Calendar {
    static func gregorian(in zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }
}
