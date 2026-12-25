import Foundation

public enum Phase: String, Codable, Sendable {
    case offline
    case idle
    case working
    case waiting
    case completed
    case canceled
    case error

    public var needsUser: Bool { self == .waiting }
}

public enum Activity: String, Codable, Sendable, CaseIterable {
    case thinking
    case reading
    case writing
    case editing
    case searching
    case runningCommands
    case runningTests
    case building
    case reviewing
    case checkingResults
    case browsing
    case delegating
    case usingTool
    case backgroundTask
    case working

    public var title: String {
        switch self {
        case .thinking: return "Thinking"
        case .reading: return "Reading files"
        case .writing: return "Writing code"
        case .editing: return "Editing files"
        case .searching: return "Searching"
        case .runningCommands: return "Running commands"
        case .runningTests: return "Running tests"
        case .building: return "Building"
        case .reviewing: return "Reviewing changes"
        case .checkingResults: return "Checking results"
        case .browsing: return "Browsing web"
        case .delegating: return "Running subagent"
        case .usingTool: return "Using tool"
        case .backgroundTask: return "Background task"
        case .working: return "Working"
        }
    }
}

public struct InFlightTool: Codable, Sendable, Equatable {
    public var name: String
    public var activity: Activity
    public var detail: String?
    public var startedAt: Date

    public init(name: String, activity: Activity, detail: String?, startedAt: Date) {
        self.name = name
        self.activity = activity
        self.detail = detail
        self.startedAt = startedAt
    }
}

public struct TokenSnapshot: Codable, Sendable, Equatable {
    public var inputTokens: Int
    public var outputTokens: Int
    public var cacheReadTokens: Int

    public init(inputTokens: Int, outputTokens: Int, cacheReadTokens: Int = 0) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
    }
}

public struct SessionRecord: Codable, Sendable, Equatable {
    public var conversationId: String
    public var rootConversationId: String
    public var cwd: String
    public var workspacePaths: [String]
    public var modelName: String?
    public var topic: String?
    public var phase: Phase
    public var activity: Activity?
    public var detail: String?
    public var message: String?
    public var inFlight: [String: InFlightTool]
    public var phaseSince: Date
    public var turnStartedAt: Date?
    public var lastTurnDuration: TimeInterval?
    public var toolCount: Int
    public var transcriptPath: String?
    public var updatedAt: Date
    public var createdAt: Date

    public var isSubagent: Bool { conversationId != rootConversationId }

    public init(conversationId: String, rootConversationId: String? = nil, cwd: String, now: Date = Date()) {
        self.conversationId = conversationId
        self.rootConversationId = rootConversationId ?? conversationId
        self.cwd = cwd
        self.workspacePaths = cwd.isEmpty ? [] : [cwd]
        self.phase = .idle
        self.inFlight = [:]
        self.phaseSince = now
        self.toolCount = 0
        self.updatedAt = now
        self.createdAt = now
    }
}

public struct ProjectModel: Equatable, Sendable {
    public var name: String
    public var path: String
    public var branch: String?
    public var changedFiles: Int?

    public init(name: String, path: String, branch: String? = nil, changedFiles: Int? = nil) {
        self.name = name
        self.path = path
        self.branch = branch
        self.changedFiles = changedFiles
    }

    public var displayPath: String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

public struct SessionPage: Equatable, Sendable {
    public var rootConversationId: String
    public var phase: Phase

    public init(rootConversationId: String, phase: Phase) {
        self.rootConversationId = rootConversationId
        self.phase = phase
    }
}

public enum DataSource: String, Equatable, Sendable {
    case none, live, demo
}

public struct ClaudePendingRequest: Equatable, Sendable {
    public var id: String
    public var sessionId: String
    public var kind: String
    public var title: String
    public var detail: String?

    public init(id: String, sessionId: String, kind: String, title: String, detail: String? = nil) {
        self.id = id
        self.sessionId = sessionId
        self.kind = kind
        self.title = title
        self.detail = detail
    }
}

public struct ClaudeCompanionModel: Equatable, Sendable {
    public var phase: String
    public var label: String
    public var detail: String?
    public var sessionCount: Int
    public var updatedAt: Date
    public var pendingRequest: ClaudePendingRequest?

    public init(
        phase: String,
        label: String,
        detail: String? = nil,
        sessionCount: Int = 0,
        updatedAt: Date = Date(),
        pendingRequest: ClaudePendingRequest? = nil
    ) {
        self.phase = phase
        self.label = label
        self.detail = detail
        self.sessionCount = sessionCount
        self.updatedAt = updatedAt
        self.pendingRequest = pendingRequest
    }

    public var isUrgent: Bool { phase == "attention" || phase == "waiting" || phase == "error" || pendingRequest != nil }
}

public struct BarModel: Equatable, Sendable {
    public var phase: Phase
    public var activity: Activity?
    public var detail: String?
    public var message: String?
    public var phaseSince: Date
    public var turnStartedAt: Date?
    public var lastTurnDuration: TimeInterval?
    public var toolCount: Int
    public var activeSubagents: Int
    public var project: ProjectModel?
    public var conversationId: String?
    public var rootConversationId: String?
    public var sessionCount: Int
    public var source: DataSource
    public var topic: String?
    public var modelName: String?
    public var tokens: TokenSnapshot?
    public var pages: [SessionPage]
    public var pageIndex: Int
    public var waitingElsewhereCount: Int
    public var claudeCompanion: ClaudeCompanionModel?

    public init(
        phase: Phase = .offline,
        activity: Activity? = nil,
        detail: String? = nil,
        message: String? = nil,
        phaseSince: Date = Date(),
        turnStartedAt: Date? = nil,
        lastTurnDuration: TimeInterval? = nil,
        toolCount: Int = 0,
        activeSubagents: Int = 0,
        project: ProjectModel? = nil,
        conversationId: String? = nil,
        rootConversationId: String? = nil,
        sessionCount: Int = 0,
        source: DataSource = .none,
        topic: String? = nil,
        modelName: String? = nil,
        tokens: TokenSnapshot? = nil,
        pages: [SessionPage] = [],
        pageIndex: Int = 0,
        waitingElsewhereCount: Int = 0,
        claudeCompanion: ClaudeCompanionModel? = nil
    ) {
        self.phase = phase
        self.activity = activity
        self.detail = detail
        self.message = message
        self.phaseSince = phaseSince
        self.turnStartedAt = turnStartedAt
        self.lastTurnDuration = lastTurnDuration
        self.toolCount = toolCount
        self.activeSubagents = activeSubagents
        self.project = project
        self.conversationId = conversationId
        self.rootConversationId = rootConversationId
        self.sessionCount = sessionCount
        self.source = source
        self.topic = topic
        self.modelName = modelName
        self.tokens = tokens
        self.pages = pages
        self.pageIndex = pageIndex
        self.waitingElsewhereCount = waitingElsewhereCount
        self.claudeCompanion = claudeCompanion
    }

    public var statusTitle: String {
        switch phase {
        case .offline: return "Antigravity not running"
        case .idle: return "Ready"
        case .working: return (activity ?? .thinking).title
        case .waiting: return "Question for you"
        case .completed: return "Completed"
        case .canceled: return "Canceled"
        case .error: return "Error"
        }
    }
}

public protocol ActionProviding: AnyObject {
    var canRespondDirectly: Bool { get }
    func openHostApp(for model: BarModel)
    func openProjectFolder(for model: BarModel)
}
