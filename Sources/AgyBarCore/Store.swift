import Foundation
import notify

public enum Store {
    private static let defaultSupportDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("AntygravityTouchBar", isDirectory: true)
    }()

    public static var supportDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["AGYTB_HOME"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return defaultSupportDirectory
    }

    public static var sessionsDirectory: URL { supportDirectory.appendingPathComponent("sessions", isDirectory: true) }
    public static var backupsDirectory: URL { supportDirectory.appendingPathComponent("backups", isDirectory: true) }
    public static var eventsLogFile: URL { supportDirectory.appendingPathComponent("events.log") }
    public static var appPidFile: URL { supportDirectory.appendingPathComponent("app.pid") }
    static var lockFile: URL { supportDirectory.appendingPathComponent(".lock") }

    public static let changeNotification = "com.antygravitytouchbar.changed"
    public static let dumpNotification = "com.antygravitytouchbar.dump"
    public static let customizeNotification = "com.antygravitytouchbar.customize"

    public static func postChange() {
        notify_post(changeNotification)
    }

    public static func sessionFile(_ conversationId: String) -> URL {
        let safe = conversationId
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "..", with: "_")
        return sessionsDirectory.appendingPathComponent("\(safe).json")
    }

    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    public static func ensureDirectories() {
        let fm = FileManager.default
        try? fm.createDirectory(at: sessionsDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: backupsDirectory, withIntermediateDirectories: true)
    }

    public static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(type, from: data)
    }

    public static func write<T: Encodable>(_ value: T, to url: URL) {
        ensureDirectories()
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public static func clearSessions() {
        withLock {
            let fm = FileManager.default
            let files = (try? fm.contentsOfDirectory(at: sessionsDirectory, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.pathExtension == "json" {
                try? fm.removeItem(at: file)
            }
        }
    }

    public static func withLock<T>(_ body: () throws -> T) rethrows -> T {
        ensureDirectories()
        let fd = open(lockFile.path, O_CREAT | O_RDWR, 0o600)
        if fd >= 0 { flock(fd, LOCK_EX) }
        defer { if fd >= 0 { flock(fd, LOCK_UN); close(fd) } }
        return try body()
    }

    public static func logEvent(event: String, toolName: String?, conversationId: String?, terminationReason: String? = nil) {
        ensureDirectories()
        let url = eventsLogFile
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           (attrs[.size] as? Int ?? 0) > 64_000 {
            try? FileManager.default.removeItem(at: url)
        }
        let stamp = ISO8601DateFormatter().string(from: Date())
        let parts = [
            stamp,
            event.isEmpty ? "?" : event,
            toolName ?? "-",
            conversationId.map { String($0.prefix(8)) } ?? "-",
            terminationReason ?? "-",
        ]
        guard let data = (parts.joined(separator: " ") + "\n").data(using: .utf8) else { return }
        if let h = FileHandle(forWritingAtPath: url.path) {
            h.seekToEndOfFile()
            h.write(data)
            try? h.close()
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }
}
