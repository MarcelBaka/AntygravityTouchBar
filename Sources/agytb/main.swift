import AgyBarCore
import Foundation

func readStdin() -> Data { FileHandle.standardInput.readDataToEndOfFile() }

func runHook() {
    let data = readStdin()
    guard let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let event = payload["hookEventName"] as? String else {
        FileHandle.standardOutput.write(Data("{}".utf8))
        return
    }
    let toolCall = payload["toolCall"] as? [String: Any]
    let convId = payload["conversationId"] as? String
    Store.logEvent(
        event: event,
        toolName: toolCall?["name"] as? String,
        conversationId: convId,
        terminationReason: payload["terminationReason"] as? String
    )
    if let convId, !convId.isEmpty {
        let now = Date()
        Store.withLock {
            let file = Store.sessionFile(convId)
            let existing = Store.read(SessionRecord.self, from: file)
            if let updated = HookProcessor.apply(payload, to: existing, now: now) {
                Store.write(updated, to: file)
            }
        }
        Store.postChange()
    }
    let out = HookProcessor.outputJSON(forHookEvent: event)
    FileHandle.standardOutput.write(Data(out.utf8))
}

func helperPath() -> String {
    let arg = CommandLine.arguments[0]
    let url = arg.contains("/")
        ? URL(fileURLWithPath: arg)
        : URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(arg)
    return url.resolvingSymlinksInPath().standardizedFileURL.path
}

func printStatus() {
    print("plugin: \(Installer.pluginDirectoryURL.path) — \(Installer.status())")
    print("backups: \(Store.backupsDirectory.path)")
    let fm = FileManager.default
    let files = (try? fm.contentsOfDirectory(at: Store.sessionsDirectory, includingPropertiesForKeys: nil)) ?? []
    let records = files.filter { $0.pathExtension == "json" }.compactMap { Store.read(SessionRecord.self, from: $0) }
    let groups = SessionAggregator.groups(from: records, now: Date())
    if groups.isEmpty {
        print("sessions: none")
    } else {
        for g in groups {
            let subs = g.activeSubagents > 0 ? " (+\(g.activeSubagents) subagents)" : ""
            print("• \(g.rootConversationId.prefix(8))  \(g.effectivePhase.rawValue)  \(g.primary.activity?.title ?? "-")  \(g.primary.detail ?? "")\(subs)  [\(g.primary.cwd)]")
        }
    }
}

switch CommandLine.arguments.dropFirst().first {
case "hook":
    runHook()
case "install":
    do {
        let backup = try Installer.install(helperPath: helperPath())
        print("Installed plugin at \(Installer.pluginDirectoryURL.path) (backup: \(backup.path)).")
    } catch {
        FileHandle.standardError.write("install failed: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
case "uninstall":
    do {
        let backup = try Installer.uninstall()
        print("Removed plugin at \(Installer.pluginDirectoryURL.path) (backup: \(backup.path)).")
    } catch {
        FileHandle.standardError.write("uninstall failed: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
case "status":
    printStatus()
case "dump":
    DistributedNotificationCenter.default().postNotificationName(.init(Store.dumpNotification), object: nil, deliverImmediately: true)
    print(Store.supportDirectory.appendingPathComponent("diagnostics").path)
case "customize":
    DistributedNotificationCenter.default().postNotificationName(.init(Store.customizeNotification), object: nil, deliverImmediately: true)
default:
    print("usage: agytb hook | install | uninstall | status | dump | customize")
}
exit(0)
