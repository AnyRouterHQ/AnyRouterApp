import Foundation

/// How the chat shows a tool it knows by its exact name, so a new tool is one case here. A row title reads
/// "<verb> <object>", and the call's argument can fill or extend the object. Only tools with a `device` look are
/// worded in the tool digest; any other name falls back to the rules in `ToolRowLogic`, `ToolSummary` and
/// `ReplySources`.
struct ToolLook {
    enum Kind: Hashable { case search, page, file, calculation, clock }

    /// How the argument's text goes into the title: as the object, after some words, as a link, or as what the object
    /// was searched for.
    enum Shape {
        case text
        case named(String)
        case url
        case topic
    }

    struct Argument {
        let key: String
        let shape: Shape
    }

    /// A tool that runs on the device: its row name and symbol, and what the chain summary counts it as.
    struct Device {
        let title: String
        let symbol: String
        let kind: Kind
    }

    let running: String
    let done: String
    let object: String
    var argument: Argument? = nil
    var device: Device? = nil

    static func named(_ toolName: String) -> ToolLook? {
        switch toolName.lowercased() {
        case "web_search":
            return ToolLook(
                running: "Searching", done: "Searched", object: "the web", argument: Argument(key: "query", shape: .topic),
                device: Device(title: "Web search", symbol: "magnifyingglass", kind: .search))
        case "fetch_url":
            return ToolLook(
                running: "Reading", done: "Read", object: "a page", argument: Argument(key: "url", shape: .url),
                device: Device(title: "Read page", symbol: "globe", kind: .page))
        case "calculator":
            return ToolLook(
                running: "Calculating", done: "Calculated", object: "a result", argument: Argument(key: "expression", shape: .text),
                device: Device(title: "Calculator", symbol: "plusminus", kind: .calculation))
        case "current_date_time":
            return ToolLook(
                running: "Checking", done: "Checked", object: "the date and time",
                device: Device(title: "Date and time", symbol: "clock", kind: .clock))
        case "read_attachment":
            return ToolLook(
                running: "Reading", done: "Read", object: "the attachments", argument: Argument(key: "name", shape: .text),
                device: Device(title: "Attachment", symbol: "paperclip", kind: .file))
        case "ocr_image":
            return ToolLook(
                running: "Reading text in", done: "Read text in", object: "the photos", argument: Argument(key: "name", shape: .text),
                device: Device(title: "Text in photos", symbol: "text.viewfinder", kind: .file))
        case "read_skill":
            return ToolLook(
                running: "Reading", done: "Used", object: "a skill", argument: Argument(key: "name", shape: .named("the skill")))
        case "memory":
            return ToolLook(running: "Using", done: "Used", object: "memory")
        case "notes":
            return ToolLook(running: "Writing", done: "Wrote", object: "a note")
        case "search_chats":
            return ToolLook(
                running: "Searching", done: "Searched", object: "your chats", argument: Argument(key: "query", shape: .topic))
        case "decide":
            return ToolLook(running: "Asking", done: "Asked", object: "a decision model")
        case "delegate_task":
            return ToolLook(running: "Handing", done: "Handed", object: "a task to a helper")
        case "propose_skill":
            return ToolLook(running: "Proposing", done: "Proposed", object: "a skill")
        case "find_photos":
            return ToolLook(running: "Looking through", done: "Looked through", object: "your photos")
        case "find_files":
            return ToolLook(
                running: "Searching", done: "Searched", object: "your files", argument: Argument(key: "query", shape: .topic))
        case "alarm_set":
            return ToolLook(
                running: "Setting", done: "Set", object: "an alarm", argument: Argument(key: "time", shape: .named("an alarm for")))
        case "alarm_list":
            return ToolLook(running: "Checking", done: "Checked", object: "alarms")
        case "alarm_cancel":
            return ToolLook(running: "Cancelling", done: "Cancelled", object: "an alarm")
        default:
            return nil
        }
    }
}
