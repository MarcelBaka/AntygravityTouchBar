import AppKit
import AgyBarCore
import notify

/// Companion monitor for `Claude-TouchBar` (com.claudetouchbar.app).
/// Reads `sessions/*.json` and `requests/*.json` via FSEvents + Darwin notify_post (zero polling),
/// and can write `requests/<id>.response.json` + post `com.claudetouchbar.response` when the user taps Allow/Deny.
final class ClaudeCompanionMonitor {
    static let bundleID = "com.claudetouchbar.app"
    static let changeNotification = "com.claudetouchbar.changed"
    static let responseNotification = "com.claudetouchbar.response"

    struct SessionDTO: Decodable {
        var sessionId: String
        var cwd: String?
        var phase: String
        var activity: String?
        var detail: String?
        var message: String?
        var phaseSince: Date?
        var updatedAt: Date?
    }

    struct RequestDTO: Decodable {
        var id: String
        var sessionId: String
        var kind: String
        var title: String
        var detail: String?
        var createdAt: Date?
    }

    private struct ResponseDTO: Encodable {
        var id: String
        var action: String
    }

    var onChange: ((ClaudeCompanionModel?, Bool) -> Void)?

    private var stream: FSEventStreamRef?
    private var notifyToken: Int32 = NOTIFY_TOKEN_INVALID
    private var launchObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?
    private var reloadScheduled = false
    private var decayWork: DispatchWorkItem?
    private var lastModel: ClaudeCompanionModel?
    private var lastRunning = false

    static var supportDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["CCTB_HOME"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("ClaudeTouchBar", isDirectory: true)
    }

    static var sessionsDirectory: URL {
        supportDirectory.appendingPathComponent("sessions", isDirectory: true)
    }

    static var requestsDirectory: URL {
        supportDirectory.appendingPathComponent("requests", isDirectory: true)
    }

    static func isRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
    }

    static func respond(requestId: String, action: String) {
        let safe = requestId.replacingOccurrences(of: "/", with: "_")
        let url = requestsDirectory.appendingPathComponent("\(safe).response.json")
        guard let data = try? JSONEncoder().encode(ResponseDTO(id: requestId, action: action)) else { return }
        try? FileManager.default.createDirectory(at: requestsDirectory, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
        notify_post(responseNotification)
    }

    func start() {
        stop()
        let nc = NSWorkspace.shared.notificationCenter
        launchObserver = nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == Self.bundleID { self?.reload() }
        }
        terminateObserver = nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == Self.bundleID { self?.reload() }
        }
        notify_register_dispatch(Self.changeNotification, &notifyToken, .main) { [weak self] _ in
            self?.reload()
        }
        startStream()
        reload()
    }

    func stop() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        stream = nil
        if notifyToken != NOTIFY_TOKEN_INVALID { notify_cancel(notifyToken) }
        notifyToken = NOTIFY_TOKEN_INVALID
        let nc = NSWorkspace.shared.notificationCenter
        if let launchObserver { nc.removeObserver(launchObserver) }
        if let terminateObserver { nc.removeObserver(terminateObserver) }
        launchObserver = nil
        terminateObserver = nil
        decayWork?.cancel()
    }

    private func startStream() {
        let dir = Self.supportDirectory.path
        guard FileManager.default.fileExists(atPath: dir) else { return }
        let paths = [dir] as CFArray
        var ctx = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let cb: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<ClaudeCompanionMonitor>.fromOpaque(info).takeUnretainedValue().scheduleReload()
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        guard let s = FSEventStreamCreate(nil, cb, &ctx, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.08, flags) else { return }
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
        stream = s
    }

    private func scheduleReload() {
        guard !reloadScheduled else { return }
        reloadScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.reloadScheduled = false
            self?.reload()
        }
    }

    func reload() {
        let running = Self.isRunning()
        if running && stream == nil { startStream() }

        let now = Date()
        let nextModel: ClaudeCompanionModel?
        if running {
            let fm = FileManager.default
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970

            let sessionFiles = (try? fm.contentsOfDirectory(at: Self.sessionsDirectory, includingPropertiesForKeys: nil)) ?? []
            let dtos = sessionFiles
                .filter { $0.pathExtension == "json" }
                .compactMap { try? Data(contentsOf: $0) }
                .compactMap { try? decoder.decode(SessionDTO.self, from: $0) }

            let reqFiles = (try? fm.contentsOfDirectory(at: Self.requestsDirectory, includingPropertiesForKeys: nil)) ?? []
            let reqs = reqFiles
                .filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasSuffix(".response.json") }
                .compactMap { file -> RequestDTO? in
                    guard let dto = try? decoder.decode(RequestDTO.self, from: Data(contentsOf: file)) else { return nil }
                    let safe = dto.id.replacingOccurrences(of: "/", with: "_")
                    let respURL = Self.requestsDirectory.appendingPathComponent("\(safe).response.json")
                    if fm.fileExists(atPath: respURL.path) { return nil }
                    return dto
                }

            nextModel = Self.summarize(dtos, requests: reqs, now: now)
            scheduleDecay(dtos, now: now)
        } else {
            decayWork?.cancel()
            nextModel = nil
        }

        guard nextModel != lastModel || running != lastRunning else { return }
        lastModel = nextModel
        lastRunning = running
        onChange?(nextModel, running)
    }

    private func scheduleDecay(_ dtos: [SessionDTO], now: Date) {
        decayWork?.cancel()
        var candidates: [Date] = []
        for s in dtos {
            let since = s.phaseSince ?? s.updatedAt ?? now
            let upd = s.updatedAt ?? since
            switch s.phase {
            case "completed": candidates.append(since.addingTimeInterval(SessionAggregator.completedDecay))
            case "working": candidates.append(upd.addingTimeInterval(SessionAggregator.workingStaleTTL))
            case "waiting", "attention": candidates.append(upd.addingTimeInterval(SessionAggregator.waitingStaleTTL))
            default: break
            }
        }
        guard let next = candidates.filter({ $0 > now }).min() else { return }
        let work = DispatchWorkItem { [weak self] in self?.reload() }
        decayWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + next.timeIntervalSince(now) + 0.5, execute: work)
    }

    static func summarize(_ dtos: [SessionDTO], requests: [RequestDTO] = [], now: Date) -> ClaudeCompanionModel {
        let fresh = dtos.filter { now.timeIntervalSince($0.updatedAt ?? $0.phaseSince ?? .distantPast) <= SessionAggregator.staleTTL }
        let activeRequest: ClaudePendingRequest? = requests
            .filter { now.timeIntervalSince($0.createdAt ?? now) <= SessionAggregator.waitingStaleTTL }
            .sorted { ($0.createdAt ?? .distantPast) < ($1.createdAt ?? .distantPast) }
            .first
            .map { ClaudePendingRequest(id: $0.id, sessionId: $0.sessionId, kind: $0.kind, title: $0.title, detail: $0.detail) }

        guard !fresh.isEmpty else {
            let phase = activeRequest != nil ? "attention" : "idle"
            let label = activeRequest != nil ? "Approval" : "Ready"
            return ClaudeCompanionModel(phase: phase, label: label, sessionCount: 0, updatedAt: now, pendingRequest: activeRequest)
        }

        func effectivePhase(_ s: SessionDTO) -> String {
            let since = s.phaseSince ?? s.updatedAt ?? now
            let upd = s.updatedAt ?? since
            if s.phase == "completed" && now.timeIntervalSince(since) > SessionAggregator.completedDecay { return "idle" }
            if s.phase == "working" && now.timeIntervalSince(upd) > SessionAggregator.workingStaleTTL { return "idle" }
            if (s.phase == "waiting" || s.phase == "attention") && now.timeIntervalSince(upd) > SessionAggregator.waitingStaleTTL { return "idle" }
            return s.phase
        }

        func rank(_ p: String) -> Int {
            switch p {
            case "attention": return 6
            case "waiting": return 5
            case "working": return 4
            case "error": return 3
            case "completed": return 2
            case "idle": return 1
            default: return 0
            }
        }

        let best = fresh.max { a, b in
            let ra = rank(effectivePhase(a))
            let rb = rank(effectivePhase(b))
            if ra != rb { return ra < rb }
            return (a.updatedAt ?? .distantPast) < (b.updatedAt ?? .distantPast)
        }!

        let phase = activeRequest != nil ? "attention" : effectivePhase(best)
        let label = activeRequest != nil ? "Approval" : shortLabel(phase: phase, activity: best.activity)
        return ClaudeCompanionModel(
            phase: phase,
            label: label,
            detail: activeRequest?.detail ?? best.detail ?? best.message,
            sessionCount: fresh.count,
            updatedAt: best.updatedAt ?? now,
            pendingRequest: activeRequest
        )
    }

    private static func shortLabel(phase: String, activity: String?) -> String {
        switch phase {
        case "attention": return "Approval"
        case "waiting": return "Waiting"
        case "error": return "Error"
        case "completed": return "Done"
        case "idle": return "Ready"
        case "offline": return "Offline"
        case "working":
            switch activity {
            case "editing", "writing": return "Editing"
            case "reading", "exploring": return "Reading"
            case "searching": return "Searching"
            case "runningTests": return "Tests"
            case "building": return "Building"
            case "runningCommands": return "Running"
            case "browsing": return "Web"
            case "delegating": return "Agent"
            case "thinking", "planning": return "Thinking"
            default: return "Working"
            }
        default:
            return "Ready"
        }
    }
}
