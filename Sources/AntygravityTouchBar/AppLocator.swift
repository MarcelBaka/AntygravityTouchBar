import AppKit
import AgyBarCore

final class AppLocator: ActionProviding {
    static let shared = AppLocator()
    static let antigravityBundleID = "com.google.antigravity"

    var canRespondDirectly: Bool { false } // Mode A (v1)

    static func isAntigravityRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == antigravityBundleID }
    }

    func openHostApp(for model: BarModel) {
        if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == Self.antigravityBundleID }) {
            app.activate(options: .activateIgnoringOtherApps)
            return
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.antigravityBundleID) {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: cfg, completionHandler: nil)
        }
    }

    func openProjectFolder(for model: BarModel) {
        guard let path = model.project?.path, !path.isEmpty else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
}
