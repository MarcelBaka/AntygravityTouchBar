import XCTest
@testable import AgyBarCore

final class InstallerTests: XCTestCase {
    func testInstallBackupAndUninstallIsolatedPlugin() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("agytb-test-\(UUID().uuidString)", isDirectory: true)
        let configDir = tmp.appendingPathComponent("config", isDirectory: true)
        let homeDir = tmp.appendingPathComponent("home", isDirectory: true)
        try fm.createDirectory(at: configDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        setenv("AGYTB_CONFIG_DIR", configDir.path, 1)
        setenv("AGYTB_HOME", homeDir.path, 1)
        defer {
            unsetenv("AGYTB_CONFIG_DIR")
            unsetenv("AGYTB_HOME")
        }

        // User already has a global hooks.json — must never be modified!
        let userHooks = configDir.appendingPathComponent("hooks.json")
        let sentinel = "{\"user-hook\":{\"enabled\":true}}"
        try sentinel.write(to: userHooks, atomically: true, encoding: .utf8)

        let helper = "/Applications/Antygravity touch bar app.app/Contents/Helpers/agytb"
        XCTAssertEqual(Installer.status(), .notInstalled)

        try Installer.install(helperPath: helper)
        XCTAssertEqual(Installer.status(), .installed)
        XCTAssertTrue(fm.fileExists(atPath: Installer.pluginManifestURL.path))
        XCTAssertTrue(fm.fileExists(atPath: Installer.hooksFileURL.path))

        let hooksText = try String(contentsOf: Installer.hooksFileURL, encoding: .utf8)
        XCTAssertTrue(hooksText.contains("'\(helper)' hook"))
        XCTAssertEqual(try String(contentsOf: userHooks, encoding: .utf8), sentinel)

        // Second install backs up previous plugin folder
        let backupDir = try Installer.install(helperPath: helper)
        XCTAssertTrue(fm.fileExists(atPath: backupDir.appendingPathComponent("plugin-prev/hooks.json").path))

        // Uninstall removes only our plugin directory and leaves user's hooks.json intact
        try Installer.uninstall()
        XCTAssertEqual(Installer.status(), .notInstalled)
        XCTAssertFalse(fm.fileExists(atPath: Installer.pluginDirectoryURL.path))
        XCTAssertEqual(try String(contentsOf: userHooks, encoding: .utf8), sentinel)
    }
}
