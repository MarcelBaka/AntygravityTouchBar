import AppKit
import AgyBarCore
import notify

/// Read-only companion monitor for `Claude-TouchBar` (com.claudetouchbar.app).
/// Never writes to Claude-TouchBar's directory or polls on a timer — listens via FSEvents + Darwin notify_post.
final class ClaudeCompanionMonitor {
    static let bundleID = "com.claudetouchbar.app"
    static let changeNotification = "com.claudetouchbar.changed"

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

    static func isRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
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
        let dir = Self.sessionsDirectory.path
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
            let files = (try? fm.contentsOfDirectory(at: Self.sessionsDirectory, includingPropertiesForKeys: nil)) ?? []
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970
            let dtos = files
                .filter { $0.pathExtension == "json" }
                .compactMap { try? Data(contentsOf: $0) }
                .compactMap { try? decoder.decode(SessionDTO.self, from: $0) }
            nextModel = Self.summarize(dtos, now: now)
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

    static func summarize(_ dtos: [SessionDTO], now: Date) -> ClaudeCompanionModel {
        let fresh = dtos.filter { now.timeIntervalSince($0.updatedAt ?? $0.phaseSince ?? .distantPast) <= SessionAggregator.staleTTL }
        guard !fresh.isEmpty else {
            return ClaudeCompanionModel(phase: "idle", label: "Ready", sessionCount: 0, updatedAt: now)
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

        let phase = effectivePhase(best)
        let label = shortLabel(phase: phase, activity: best.activity)
        return ClaudeCompanionModel(
            phase: phase,
            label: label,
            detail: best.detail ?? best.message,
            sessionCount: fresh.count,
            updatedAt: best.updatedAt ?? now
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
