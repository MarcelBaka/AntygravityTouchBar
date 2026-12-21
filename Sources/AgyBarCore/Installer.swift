import Foundation

public enum Installer {
    public static let pluginFolderName = "antygravity-touch-bar"
    public static let hookName = "antygravity-touch-bar"
    public static let hookEvents = [
        "SessionStart", "PreInvocation", "PostInvocation", "PreToolUse", "PostToolUse", "Stop",
    ]

    public static var configRootURL: URL {
        if let override = ProcessInfo.processInfo.environment["AGYTB_CONFIG_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/config", isDirectory: true)
    }

    public static var pluginDirectoryURL: URL {
        configRootURL.appendingPathComponent("plugins", isDirectory: true)
            .appendingPathComponent(pluginFolderName, isDirectory: true)
    }

    public static var pluginManifestURL: URL { pluginDirectoryURL.appendingPathComponent("plugin.json") }
    public static var hooksFileURL: URL { pluginDirectoryURL.appendingPathComponent("hooks.json") }

    public enum Status: Equatable { case notInstalled, installed, partial }

    public static func status() -> Status {
        let fm = FileManager.default
        let hasManifest = fm.fileExists(atPath: pluginManifestURL.path)
        let hasHooks = fm.fileExists(atPath: hooksFileURL.path)
        guard hasManifest || hasHooks else { return .notInstalled }
        guard hasManifest, hasHooks,
              let data = try? Data(contentsOf: hooksFileURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let spec = root[hookName] as? [String: Any] else {
            return .partial
        }
        let present = hookEvents.filter { spec[$0] != nil }
        return present.count == hookEvents.count ? .installed : .partial
    }

    public static func shellQuoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func hooksJSON(helperPath: String) throws -> Data {
        let cmd = "\(shellQuoted(helperPath)) hook"
        let handler: [String: Any] = ["type": "command", "command": cmd, "timeout": 5]
        let grouped: [[String: Any]] = [["matcher": "*", "hooks": [handler]]]
        let flat: [[String: Any]] = [handler]

        let spec: [String: Any] = [
            "enabled": true,
            "SessionStart": flat,
            "PreInvocation": flat,
            "PostInvocation": flat,
            "PreToolUse": grouped,
            "PostToolUse": grouped,
            "Stop": flat,
        ]
        let root: [String: Any] = [hookName: spec]
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    @discardableResult
    public static func install(helperPath: String) throws -> URL {
        let fm = FileManager.default
        let backupDir = try backupExistingPlugin()
        try fm.createDirectory(at: pluginDirectoryURL, withIntermediateDirectories: true)

        let manifest = try JSONSerialization.data(
            withJSONObject: ["name": pluginFolderName],
            options: [.prettyPrinted, .sortedKeys]
        )
        try manifest.write(to: pluginManifestURL, options: .atomic)
        let hooksData = try hooksJSON(helperPath: helperPath)
        try hooksData.write(to: hooksFileURL, options: .atomic)
        return backupDir
    }

    @discardableResult
    public static func uninstall() throws -> URL {
        let fm = FileManager.default
        let backupDir = try backupExistingPlugin()
        if fm.fileExists(atPath: pluginDirectoryURL.path) {
            try fm.removeItem(at: pluginDirectoryURL)
        }
        return backupDir
    }

    private static func backupExistingPlugin() throws -> URL {
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backupDir = Store.backupsDirectory.appendingPathComponent(stamp, isDirectory: true)
        try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
        if fm.fileExists(atPath: pluginDirectoryURL.path) {
            let target = backupDir.appendingPathComponent("plugin-prev", isDirectory: true)
            try? fm.copyItem(at: pluginDirectoryURL, to: target)
        }
        return backupDir
    }
}
