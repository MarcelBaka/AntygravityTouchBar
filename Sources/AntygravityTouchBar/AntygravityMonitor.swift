import AppKit
import AgyBarCore
import notify

final class AntygravityMonitor {
    var onChange: ((BarModel) -> Void)?
    var readTranscriptTokens = false { didSet { rebuild() } }

    private var stream: FSEventStreamRef?
    private var notifyToken: Int32 = NOTIFY_TOKEN_INVALID
    private var terminateObserver: NSObjectProtocol?
    private var launchObserver: NSObjectProtocol?
    private var reloadScheduled = false
    private var timeWork: DispatchWorkItem?
    private var last: BarModel?
    private var records: [SessionRecord] = []
    private var ordered: [SessionAggregator.Group] = []
    private var pinnedRootId: String?
    private var pinnedAt: Date?
    private let git = GitInspector()
    private let transcript = TranscriptReader()

    static let pinDuration: TimeInterval = 5 * 60

    init() {
        git.onUpdate = { [weak self] in self?.rebuild() }
    }

    func start() {
        Store.ensureDirectories()
        startStream()
        notify_register_dispatch(Store.changeNotification, &notifyToken, .main) { [weak self] _ in
            self?.reload()
        }
        let nc = NSWorkspace.shared.notificationCenter
        terminateObserver = nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == AppLocator.antigravityBundleID {
                self?.clearAllSessionsAndRebuild()
            }
        }
        launchObserver = nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == AppLocator.antigravityBundleID {
                self?.rebuild()
            }
        }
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
        if let terminateObserver { nc.removeObserver(terminateObserver) }
        if let launchObserver { nc.removeObserver(launchObserver) }
        terminateObserver = nil
        launchObserver = nil
        timeWork?.cancel()
    }

    func cycleSession(_ delta: Int) {
        guard ordered.count > 1 else { return }
        let currentId = pinnedRootId ?? last?.rootConversationId
        let currentIdx = ordered.firstIndex { $0.rootConversationId == currentId } ?? 0
        let nextIdx = currentIdx + delta
        guard ordered.indices.contains(nextIdx) else { return }
        pinnedRootId = ordered[nextIdx].rootConversationId
        pinnedAt = Date()
        rebuild()
    }

    func pageModel(_ index: Int) -> BarModel? {
        guard ordered.indices.contains(index) else { return nil }
        return buildModel(for: ordered[index], index: index, now: Date())
    }

    private func startStream() {
        let paths = [Store.sessionsDirectory.path] as CFArray
        var ctx = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let cb: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<AntygravityMonitor>.fromOpaque(info).takeUnretainedValue().scheduleReload()
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        guard let s = FSEventStreamCreate(nil, cb, &ctx, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.05, flags) else { return }
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
        stream = s
    }

    private func scheduleReload() {
        guard !reloadScheduled else { return }
        reloadScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            self?.reloadScheduled = false
            self?.reload()
        }
    }

    private func clearAllSessionsAndRebuild() {
        records = []
        ordered = []
        pinnedRootId = nil
        pinnedAt = nil
        Store.clearSessions()
        transcript.prune(keeping: [])
        git.prune(keeping: [])
        rebuild()
    }

    private func reload() {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: Store.sessionsDirectory, includingPropertiesForKeys: nil)) ?? []
        records = files.filter { $0.pathExtension == "json" }.compactMap { Store.read(SessionRecord.self, from: $0) }
        rebuild()
    }

    private func rebuild() {
        let now = Date()
        if let at = pinnedAt, now.timeIntervalSince(at) > Self.pinDuration {
            pinnedRootId = nil
            pinnedAt = nil
        }

        let appRunning = AppLocator.isAntigravityRunning()
        ordered = appRunning ? SessionAggregator.groups(from: records, now: now) : []

        let result: BarModel
        if let chosen = SessionAggregator.pickActive(from: ordered, pinnedRootId: pinnedRootId),
           let idx = ordered.firstIndex(where: { $0.rootConversationId == chosen.rootConversationId }) {
            if chosen.rootConversationId != pinnedRootId { pinnedRootId = nil; pinnedAt = nil }
            result = buildModel(for: chosen, index: idx, now: now)
        } else if appRunning {
            result = BarModel(phase: .idle, phaseSince: now, source: .live)
        } else {
            result = BarModel(phase: .offline, phaseSince: now, source: .none)
        }

        let activeTranscripts = Set(ordered.flatMap { [$0.primary.transcriptPath, $0.urgentRecord?.transcriptPath] }.compactMap { $0 })
        transcript.prune(keeping: activeTranscripts)
        let activeRoots = Set(ordered.compactMap { $0.primary.cwd.isEmpty ? nil : git.cachedRoot(for: $0.primary.cwd) })
        git.prune(keeping: activeRoots)

        if let p = result.project, result.phase != .offline {
            git.refreshChanges(for: p.path)
        }

        scheduleTimeTransition(result, now: now)
        guard result != last else { return }
        last = result
        onChange?(result)
    }

    private func buildModel(for group: SessionAggregator.Group, index: Int, now: Date) -> BarModel {
        let r = group.primary
        let urgent = group.urgentRecord
        var proj: ProjectModel?
        if !r.cwd.isEmpty && !HookProcessor.isInternalScratchPath(r.cwd) {
            let info = git.info(for: r.cwd)
            proj = ProjectModel(name: info.name, path: r.cwd, branch: info.branch, changedFiles: info.changedFiles)
        }
        let toks = (readTranscriptTokens ? r.transcriptPath.flatMap { transcript.tokens(path: $0) } : nil)
        let waitingOthers = ordered.filter { $0.rootConversationId != group.rootConversationId && $0.effectivePhase == .waiting }.count

        let displayActivity: Activity? = (group.effectivePhase == .working && r.phase == .idle) ? (urgent?.activity ?? r.activity) : r.activity
        let displayDetail: String? = (group.effectivePhase == .working && r.phase == .idle) ? (urgent?.detail ?? r.detail) : (urgent?.detail ?? r.detail)
        let displayMessage: String? = urgent?.message ?? r.message
        let displayTurnStart: Date? = (group.effectivePhase == .working || group.effectivePhase == .waiting)
            ? (urgent?.turnStartedAt ?? r.turnStartedAt)
            : nil

        return BarModel(
            phase: group.effectivePhase,
            activity: displayActivity,
            detail: displayDetail,
            message: displayMessage,
            phaseSince: group.effectivePhaseSince,
            turnStartedAt: displayTurnStart,
            lastTurnDuration: r.lastTurnDuration,
            toolCount: r.toolCount,
            activeSubagents: group.activeSubagents,
            project: proj,
            conversationId: urgent?.conversationId ?? r.conversationId,
            rootConversationId: group.rootConversationId,
            sessionCount: ordered.count,
            source: .live,
            topic: r.topic,
            modelName: HookProcessor.shortModelName(r.modelName),
            tokens: toks,
            pages: ordered.map { SessionPage(rootConversationId: $0.rootConversationId, phase: $0.effectivePhase) },
            pageIndex: index,
            waitingElsewhereCount: waitingOthers
        )
    }

    private func scheduleTimeTransition(_ m: BarModel, now: Date) {
        timeWork?.cancel()
        var candidates: [Date] = []
        for g in ordered {
            let rec = g.primary
            if g.effectivePhase == .completed { candidates.append(g.effectivePhaseSince.addingTimeInterval(SessionAggregator.completedDecay)) }
            if g.effectivePhase == .canceled { candidates.append(g.effectivePhaseSince.addingTimeInterval(SessionAggregator.canceledDecay)) }
            if g.effectivePhase == .working { candidates.append((g.urgentRecord ?? rec).updatedAt.addingTimeInterval(SessionAggregator.workingStaleTTL)) }
            if g.effectivePhase == .waiting { candidates.append((g.urgentRecord ?? rec).updatedAt.addingTimeInterval(SessionAggregator.waitingStaleTTL)) }
        }
        if let at = pinnedAt { candidates.append(at.addingTimeInterval(Self.pinDuration)) }
        guard let next = candidates.filter({ $0 > now }).min() else { return }
        let work = DispatchWorkItem { [weak self] in self?.rebuild() }
        timeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + next.timeIntervalSince(now) + 0.3, execute: work)
    }
}

final class GitInspector {
    struct Info { var name: String; var branch: String?; var changedFiles: Int? }
    var onUpdate: (() -> Void)?

    private var changes: [String: Int] = [:]
    private var lastRun: [String: Date] = [:]
    private var rootCache: [String: (root: String?, at: Date)] = [:]
    private var running = Set<String>()
    private var trailing = Set<String>()
    private let queue = DispatchQueue(label: "com.antygravitytouchbar.git", qos: .utility)
    static let throttle: TimeInterval = 5
    static let rootCacheTTL: TimeInterval = 15

    func prune(keeping activeRoots: Set<String>) {
        changes = changes.filter { activeRoots.contains($0.key) }
        lastRun = lastRun.filter { activeRoots.contains($0.key) }
        let now = Date()
        rootCache = rootCache.filter { (_, val) in
            if let root = val.root { return activeRoots.contains(root) }
            return now.timeIntervalSince(val.at) < Self.rootCacheTTL
        }
    }

    func cachedRoot(for path: String) -> String? {
        let now = Date()
        if let hit = rootCache[path], now.timeIntervalSince(hit.at) < Self.rootCacheTTL {
            return hit.root
        }
        let found = Self.repoRoot(for: path)
        rootCache[path] = (found, now)
        return found
    }

    func info(for path: String) -> Info {
        guard let root = cachedRoot(for: path) else {
            return Info(name: (path as NSString).lastPathComponent, branch: nil, changedFiles: nil)
        }
        return Info(name: (root as NSString).lastPathComponent, branch: Self.branch(root: root), changedFiles: changes[root])
    }

    func refreshChanges(for path: String) {
        guard let root = cachedRoot(for: path) else { return }
        if running.contains(root) { trailing.insert(root); return }
        let since = lastRun[root].map { Date().timeIntervalSince($0) } ?? .infinity
        if since < Self.throttle {
            guard !trailing.contains(root) else { return }
            trailing.insert(root)
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.throttle - since) { [weak self] in
                self?.trailing.remove(root)
                self?.refreshChanges(for: root)
            }
            return
        }
        running.insert(root)
        lastRun[root] = Date()
        queue.async { [weak self] in
            let count = Self.countChanges(root: root)
            DispatchQueue.main.async {
                guard let self else { return }
                self.running.remove(root)
                if let count, self.changes[root] != count {
                    self.changes[root] = count
                    self.onUpdate?()
                }
                if self.trailing.remove(root) != nil { self.refreshChanges(for: root) }
            }
        }
    }

    static func repoRoot(for path: String) -> String? {
        var url = URL(fileURLWithPath: path)
        for _ in 0..<40 {
            if FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) { return url.path }
            let parent = url.deletingLastPathComponent()
            if parent.path == url.path { return nil }
            url = parent
        }
        return nil
    }

    static func branch(root: String) -> String? {
        var gitDir = URL(fileURLWithPath: root).appendingPathComponent(".git")
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: gitDir.path, isDirectory: &isDir)
        if !isDir.boolValue, let text = try? String(contentsOf: gitDir, encoding: .utf8), text.hasPrefix("gitdir:") {
            let target = text.dropFirst(7).trimmingCharacters(in: .whitespacesAndNewlines)
            gitDir = URL(fileURLWithPath: target, relativeTo: URL(fileURLWithPath: root, isDirectory: true))
        }
        guard let head = try? String(contentsOf: gitDir.appendingPathComponent("HEAD"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if head.hasPrefix("ref: refs/heads/") { return String(head.dropFirst(16)) }
        return head.count >= 7 ? String(head.prefix(7)) : nil
    }

    static func countChanges(root: String) -> Int? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", root, "status", "--porcelain=v1", "--untracked-files=normal", "--no-renames"]
        var env = ProcessInfo.processInfo.environment
        env["GIT_OPTIONAL_LOCKS"] = "0"
        p.environment = env
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: timeout)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        timeout.cancel()
        guard p.terminationStatus == 0 else { return nil }
        return data.split(separator: UInt8(ascii: "\n")).count
    }
}
