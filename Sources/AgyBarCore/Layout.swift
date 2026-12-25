import Foundation

public enum WidgetKind: String, Codable, CaseIterable, Sendable {
    case brand, status, timer, tools, subagents, model, tokens
    case project, branch, files
    case openApp, finder, clock, claude
    case divider, space, flexSpace

    public var title: String {
        switch self {
        case .brand: return "Mark & Topic"
        case .status: return "Status"
        case .timer: return "Turn Timer"
        case .tools: return "Tool Calls"
        case .subagents: return "Subagents"
        case .model: return "Model"
        case .tokens: return "Session Tokens*"
        case .project: return "Project Card"
        case .branch: return "Git Branch"
        case .files: return "Changed Files"
        case .openApp: return "Open App"
        case .finder: return "Finder"
        case .clock: return "Clock"
        case .claude: return "Claude Pill"
        case .divider: return "Divider"
        case .space: return "Space"
        case .flexSpace: return "Flex Space"
        }
    }

    public var group: String {
        switch self {
        case .brand, .status, .timer, .tools, .subagents, .model: return "Session (Native Hooks)"
        case .project, .branch, .files, .openApp, .finder, .clock: return "Project & Actions"
        case .divider, .space, .flexSpace, .tokens, .claude: return "Layout & Optional"
        }
    }

    public var summary: String {
        switch self {
        case .brand: return "App mark, short topic, and session page dots."
        case .status: return "Primary agent activity readout from Native Hooks."
        case .timer: return "Current or last turn duration (1 Hz only while active)."
        case .tools: return "Number of tool calls in the current turn."
        case .subagents: return "Active subagents grouped under rootConversationId."
        case .model: return "Active model name reported in hook payloads."
        case .tokens: return "Raw token counts from transcript.jsonl (disabled by default)."
        case .project: return "Project name, Git branch, and changed file count."
        case .branch: return "Current Git branch read from .git/HEAD (no subprocess)."
        case .files: return "Changed file count via git status (throttled to 5 s)."
        case .openApp: return "Brings Antigravity.app to the front."
        case .finder: return "Opens the project folder in Finder."
        case .clock: return "Current time (system / 24h / 12h)."
        case .claude: return "Live read-only status pill shown when Claude-TouchBar is running."
        case .divider: return "Thin vertical hairline separating widgets."
        case .space: return "Fixed horizontal gap."
        case .flexSpace: return "Flexible spacer that pushes trailing widgets right."
        }
    }

    public var isRepeatable: Bool { self == .divider || self == .space || self == .flexSpace }
    public var isFlexible: Bool { self == .status || self == .flexSpace }

    public var options: [WidgetOption] {
        switch self {
        case .brand:
            return [.toggle("topic", "Show topic"), .toggle("dots", "Session dots")]
        case .status:
            return [.toggle("detail", "Show file / command"), .toggle("timer", "Show turn timer"), .toggle("shimmer", "Subtle pulse")]
        case .project:
            return [.toggle("meta", "Branch & files"), .toggle("compact", "Compact mode", on: false)]
        case .model:
            return [.toggle("icon", "Gemini mark"), .toggle("compact", "Short name", on: false)]
        case .openApp, .finder:
            return [.toggle("label", "Show label", on: false)]
        case .clock:
            return [WidgetOption("format", "Format", [.init("24h", "24h"), .init("12h", "12h"), .init("system", "System")]),
                    .toggle("date", "Weekday", on: false)]
        case .space:
            return [WidgetOption("size", "Width", [.init("medium", "Medium"), .init("small", "Small"), .init("large", "Large")])]
        case .timer, .tools, .subagents, .branch, .files, .tokens:
            return [.toggle("icon", "Show icon")]
        case .claude:
            return [.toggle("label", "Show status")]
        case .divider, .flexSpace:
            return []
        }
    }
}

public struct WidgetOption: Sendable, Equatable {
    public struct Choice: Sendable, Equatable {
        public let value: String
        public let title: String
        public init(_ value: String, _ title: String) {
            self.value = value
            self.title = title
        }
    }

    public let key: String
    public let title: String
    public let choices: [Choice]

    public init(_ key: String, _ title: String, _ choices: [Choice]) {
        self.key = key
        self.title = title
        self.choices = choices
    }

    public static func toggle(_ key: String, _ title: String, on: Bool = true) -> WidgetOption {
        WidgetOption(key, title, on ? [Choice("on", "On"), Choice("off", "Off")] : [Choice("off", "Off"), Choice("on", "On")])
    }

    public var isToggle: Bool { Set(choices.map(\.value)) == ["on", "off"] }
    public var defaultValue: String { choices.first?.value ?? "" }
}

public struct WidgetConfig: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: WidgetKind
    public var options: [String: String]

    public init(_ kind: WidgetKind, options: [String: String] = [:], id: String = UUID().uuidString) {
        self.id = id
        self.kind = kind
        self.options = options
    }

    public func value(_ key: String) -> String {
        let option = kind.options.first { $0.key == key }
        if let v = options[key], option?.choices.contains(where: { $0.value == v }) ?? false { return v }
        return option?.defaultValue ?? ""
    }

    public func isOn(_ key: String) -> Bool { value(key) == "on" }

    public func setting(_ key: String, to value: String) -> WidgetConfig {
        var c = self
        c.options[key] = value
        return c
    }
}

public struct BarLayout: Codable, Equatable, Sendable {
    public var widgets: [WidgetConfig]

    public init(_ widgets: [WidgetConfig]) { self.widgets = widgets }
    public init(kinds: [WidgetKind]) { self.init(kinds.map { WidgetConfig($0) }) }

    private enum CodingKeys: String, CodingKey { case widgets }

    private struct Lossy: Decodable {
        let value: WidgetConfig?
        init(from decoder: Decoder) throws { value = try? WidgetConfig(from: decoder) }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        widgets = try c.decode([Lossy].self, forKey: .widgets).compactMap(\.value)
        normalize()
    }

    public static let standard = BarLayout(kinds: [.brand, .divider, .status, .claude, .subagents, .files, .project, .clock])

    public static let presets: [(name: String, layout: BarLayout)] = [
        ("Default", standard),
        ("Minimal", BarLayout([
            WidgetConfig(.brand, options: ["topic": "off"]),
            WidgetConfig(.divider),
            WidgetConfig(.status),
            WidgetConfig(.clock),
        ])),
        ("Developer", BarLayout([
            WidgetConfig(.brand, options: ["topic": "off"]),
            WidgetConfig(.divider),
            WidgetConfig(.status, options: ["timer": "off"]),
            WidgetConfig(.timer),
            WidgetConfig(.tools),
            WidgetConfig(.branch),
            WidgetConfig(.files),
            WidgetConfig(.openApp),
        ])),
        ("Focus", BarLayout([
            WidgetConfig(.brand, options: ["topic": "on"]),
            WidgetConfig(.divider),
            WidgetConfig(.status),
            WidgetConfig(.subagents),
            WidgetConfig(.model, options: ["compact": "on"]),
        ])),
    ]

    public func contains(_ kind: WidgetKind) -> Bool { widgets.contains { $0.kind == kind } }
    public func canInsert(_ kind: WidgetKind) -> Bool { kind.isRepeatable || !contains(kind) }

    public func matches(_ other: BarLayout) -> Bool {
        guard widgets.count == other.widgets.count else { return false }
        return zip(widgets, other.widgets).allSatisfy { lhs, rhs in
            guard lhs.kind == rhs.kind else { return false }
            return lhs.kind.options.allSatisfy { opt in
                lhs.value(opt.key) == rhs.value(opt.key)
            }
        }
    }

    public mutating func insert(_ widget: WidgetConfig, at index: Int) {
        guard widget.kind.isRepeatable || !widgets.contains(where: { $0.kind == widget.kind && $0.id != widget.id }) else { return }
        widgets.removeAll { $0.id == widget.id }
        widgets.insert(widget, at: min(max(index, 0), widgets.count))
    }

    public mutating func remove(id: String) { widgets.removeAll { $0.id == id } }

    public mutating func update(_ widget: WidgetConfig) {
        guard let i = widgets.firstIndex(where: { $0.id == widget.id }) else { return }
        widgets[i] = widget
    }

    public mutating func normalize() {
        var seen = Set<WidgetKind>()
        var ids = Set<String>()
        widgets = widgets.filter { w in
            guard ids.insert(w.id).inserted else { return false }
            return w.kind.isRepeatable || seen.insert(w.kind).inserted
        }
    }

    public func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }

    public static func decode(_ data: Data?) -> BarLayout? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(BarLayout.self, from: data)
    }
}
