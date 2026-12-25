import AppKit
import AgyBarCore

final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings.shared
    private let presenter = TouchBarPresenter()
    private var preview: PreviewPanel?
    private let monitor = AntygravityMonitor()
    private let claudeMonitor = ClaudeCompanionMonitor()
    private let mock = MockEngine()
    private var statusItem: NSStatusItem?
    private var model = BarModel()
    private var baseModel = BarModel()
    private var claudeModel: ClaudeCompanionModel?
    private var claudeRunning = false
    private var clock: DispatchSourceTimer?
    private var clockInterval: TimeInterval = 0
    private var clockAnchor: Date?
    private var offlineWork: DispatchWorkItem?
    private var customizer: CustomizeWindow?

    private var barViews: [BarView] { [presenter.barView] + (preview.map { [$0.barView] } ?? []) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Store.ensureDirectories()
        try? "\(getpid())".write(to: Store.appPidFile, atomically: true, encoding: .utf8)
        setUpStatusItem()
        for view in barViews { configure(view) }
        presenter.onTrayTap = { [weak self] in self?.toggleTouchBar() }
        presenter.showControlStrip = settings.showControlStrip
        claudeRunning = ClaudeCompanionMonitor.isRunning()
        presenter.claudeCoexists = claudeRunning

        if presenter.isAvailable {
            presenter.install()
            presenter.present()
        } else {
            showPreview(true)
        }

        monitor.readTranscriptTokens = settings.layout.contains(.tokens)
        monitor.onChange = { [weak self] m in if self?.settings.demoMode == false { self?.apply(m) } }
        mock.onChange = { [weak self] m in if self?.settings.demoMode == true { self?.apply(m) } }
        claudeMonitor.onChange = { [weak self] companion, running in
            guard let self else { return }
            self.claudeRunning = running
            self.claudeModel = companion
            self.presenter.claudeCoexists = running
            if self.presenter.isAvailable { self.presenter.refreshPlacement() }
            self.preview?.setBarWidth(self.presenter.targetWidth)
            self.apply(self.baseModel)
        }
        claudeMonitor.start()
        startSource()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(dumpDiagnostics), name: .init(Store.dumpNotification), object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(menuCustomize), name: .init(Store.customizeNotification), object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        try? FileManager.default.removeItem(at: Store.appPidFile)
        clock?.cancel()
        monitor.stop()
        claudeMonitor.stop()
        mock.stop()
        presenter.uninstall()
    }

    private func configure(_ view: BarView) {
        view.barLayout = settings.layout
        view.autoShowClaudeCompanion = settings.showClaudeCompanion
        view.onAction = { [weak self] action in self?.handle(action) }
    }

    private func startSource() {
        if settings.demoMode {
            monitor.stop()
            mock.start()
        } else {
            mock.stop()
            monitor.start()
        }
    }

    private func apply(_ incoming: BarModel) {
        baseModel = incoming
        var new = incoming
        new.claudeCompanion = settings.showClaudeCompanion ? claudeModel : nil
        let old = model
        model = new
        for view in barViews { view.render(new) }
        presenter.trayView.update(new.phase)
        statusItem?.button?.appearsDisabled = (new.phase == .offline)
        updateClock()

        if presenter.isAvailable {
            let started = new.phase == .working && old.phase != .working && settings.autoPresent
            let needsUser = new.phase.needsUser && !old.phase.needsUser && settings.presentOnRequest
            if (started || needsUser) && !presenter.isVisible { presenter.present() }
            offlineWork?.cancel()
            if new.phase == .offline && settings.hideWhenOffline {
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.model.phase == .offline, self.settings.hideWhenOffline else { return }
                    self.presenter.minimize()
                }
                offlineWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: work)
            }
        }
    }

    private func updateClock() {
        let live = model.phase == .working || model.phase == .waiting
        let interval: TimeInterval = live ? 1 : 60
        let anchor = live ? model.turnStartedAt : Date(timeIntervalSinceReferenceDate: 0)
        guard interval != clockInterval || anchor != clockAnchor else { return }
        clockInterval = interval
        clockAnchor = anchor
        clock?.cancel()
        var firstFire = interval
        if let anchor {
            let phase = Date().timeIntervalSince(anchor).truncatingRemainder(dividingBy: interval)
            firstFire = max(interval - phase + 0.01, 0.05)
        }
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + firstFire, repeating: interval, leeway: .milliseconds(interval < 2 ? 15 : 300))
        t.setEventHandler { [weak self] in
            guard let self else { return }
            let now = Date()
            for v in self.barViews { v.tick(now: now) }
        }
        t.resume()
        clock = t
    }

    private func handle(_ action: BarAction) {
        switch action {
        case .openApp: AppLocator.shared.openHostApp(for: model)
        case .openFinder: AppLocator.shared.openProjectFolder(for: model)
        case .switchToClaude:
            if presenter.isAvailable { presenter.minimize() }
        case .respondClaude(let requestId, let action):
            ClaudeCompanionMonitor.respond(requestId: requestId, action: action)
        case .nextSession: if settings.demoMode { mock.cycleSession(1) } else { monitor.cycleSession(1) }
        case .previousSession: if settings.demoMode { mock.cycleSession(-1) } else { monitor.cycleSession(-1) }
        case .showSystemBar: presenter.minimize()
        case .showDetail, .closeDetail: break
        }
    }

    private func toggleTouchBar() {
        if presenter.isVisible { presenter.minimize() } else { presenter.present() }
    }

    private func showPreview(_ on: Bool) {
        if on {
            if preview == nil {
                let p = PreviewPanel(barWidth: presenter.targetWidth)
                p.onClose = { [weak self] in self?.showPreview(false) }
                configure(p.barView)
                preview = p
                p.barView.render(model, animated: false)
            }
            preview?.orderFrontRegardless()
        } else {
            preview?.orderOut(nil)
            preview = nil
        }
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = BrandAssets.menuBarImage()
        item.button?.toolTip = "Antygravity touch bar app"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let prefix = model.source == .demo ? "Demo · " : ""
        let sessions = model.sessionCount > 1 ? " · \(model.sessionCount) sessions" : ""
        let header = NSMenuItem(title: prefix + model.statusTitle + sessions, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if let p = model.project {
            let pr = NSMenuItem(title: [p.name, p.branch].compactMap { $0 }.joined(separator: " · "), action: nil, keyEquivalent: "")
            pr.isEnabled = false
            menu.addItem(pr)
        }
        menu.addItem(.separator())

        if presenter.isAvailable {
            add(menu, presenter.isVisible ? "Hide from Touch Bar" : "Show on Touch Bar", #selector(menuToggleTouchBar))
        }
        add(menu, preview == nil ? "Show On-Screen Preview" : "Hide On-Screen Preview", #selector(menuTogglePreview))
        add(menu, "Open Antigravity", #selector(menuOpenApp))
        menu.addItem(.separator())
        add(menu, "Customize Touch Bar…", #selector(menuCustomize), key: ",")

        let presets = NSMenu()
        let current = settings.layout
        for (i, preset) in BarLayout.presets.enumerated() {
            let item = add(presets, preset.name, #selector(menuApplyPreset(_:)))
            item.representedObject = i
            item.state = preset.layout.matches(current) ? .on : .off
        }
        submenu(menu, "Layout", presets)

        let behavior = NSMenu()
        add(behavior, "Show When Agent Starts Working", #selector(menuToggleAutoPresent)).state = settings.autoPresent ? .on : .off
        add(behavior, "Show on ask_question", #selector(menuTogglePresentOnReq)).state = settings.presentOnRequest ? .on : .off
        add(behavior, "Fold Away When Offline", #selector(menuToggleHideOffline)).state = settings.hideWhenOffline ? .on : .off
        add(behavior, "Keep Control Strip Visible", #selector(menuToggleControlStrip)).state = settings.showControlStrip ? .on : .off
        add(behavior, "Show Claude Companion Next to Bar", #selector(menuToggleClaudeCompanion)).state = settings.showClaudeCompanion ? .on : .off
        add(behavior, "Launch at Login", #selector(menuToggleLogin)).state = LoginItem.isEnabled ? .on : .off
        submenu(menu, "Behavior", behavior)
        menu.addItem(.separator())

        switch Installer.status() {
        case .installed: add(menu, "Disconnect Plugin… (backup kept)", #selector(menuUninstall))
        case .partial: add(menu, "Repair Antigravity Plugin…", #selector(menuInstall))
        case .notInstalled: add(menu, "Connect to Antigravity…", #selector(menuInstall))
        }
        add(menu, "Demo Mode", #selector(menuToggleDemo)).state = settings.demoMode ? .on : .off
        menu.addItem(.separator())
        add(menu, "Quit Antygravity touch bar app", #selector(NSApplication.terminate(_:)), key: "q").target = NSApp
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    private func submenu(_ menu: NSMenu, _ title: String, _ sub: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = sub
        menu.addItem(item)
    }

    @objc private func screensChanged() {
        guard presenter.isAvailable else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            self.presenter.install()
            if self.presenter.isPresented { self.presenter.present() }
        }
    }

    @objc private func dumpDiagnostics() {
        let dir = Store.supportDirectory.appendingPathComponent("diagnostics", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let view = presenter.isAvailable ? presenter.barView : (preview?.barView ?? presenter.barView)
        var info: [String: Any] = [
            "widgets": view.diagnostics,
            "touchBarAvailable": "\(presenter.isAvailable)",
            "presented": "\(presenter.isPresented)",
            "visible": "\(presenter.isVisible)",
            "phase": model.phase.rawValue,
            "source": model.source.rawValue,
        ]
        if let png = Snapshot.png(of: view) {
            let p = dir.appendingPathComponent("touchbar.png")
            try? png.write(to: p)
            info["png"] = p.path
        }
        if let data = try? JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: dir.appendingPathComponent("state.json"))
        }
    }

    @objc private func menuToggleTouchBar() { toggleTouchBar() }
    @objc private func menuTogglePreview() { showPreview(preview == nil) }
    @objc private func menuOpenApp() { AppLocator.shared.openHostApp(for: model) }
    @objc private func menuToggleAutoPresent() { settings.autoPresent.toggle() }
    @objc private func menuTogglePresentOnReq() { settings.presentOnRequest.toggle() }
    @objc private func menuToggleHideOffline() { settings.hideWhenOffline.toggle() }
    @objc private func menuToggleDemo() { settings.demoMode.toggle(); startSource() }

    @objc private func menuToggleControlStrip() {
        settings.showControlStrip.toggle()
        presenter.showControlStrip = settings.showControlStrip
        presenter.refreshPlacement()
        preview?.setBarWidth(presenter.targetWidth)
    }

    @objc private func menuToggleClaudeCompanion() {
        settings.showClaudeCompanion.toggle()
        for v in barViews { v.autoShowClaudeCompanion = settings.showClaudeCompanion }
        apply(baseModel)
    }

    @objc private func menuToggleLogin() {
        do {
            try LoginItem.toggle()
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }

    @objc private func menuApplyPreset(_ sender: NSMenuItem) {
        guard let i = sender.representedObject as? Int, BarLayout.presets.indices.contains(i) else { return }
        setLayout(BarLayout.presets[i].layout, save: true)
    }

    private func setLayout(_ layout: BarLayout, save: Bool) {
        if save { settings.layout = layout }
        monitor.readTranscriptTokens = layout.contains(.tokens)
        for v in barViews { v.barLayout = layout }
    }

    @objc private func menuCustomize() {
        if let customizer { customizer.present(); return }
        let original = settings.layout
        let barWidth = presenter.isAvailable ? max(presenter.barView.bounds.width, Theme.companionCompactWidth) : (preview?.currentBarWidth ?? presenter.targetWidth)
        let initialModel = model.phase == .offline ? nil : model
        let win = CustomizeWindow(layout: original, barWidth: barWidth, liveModel: initialModel)
        win.onChange = { [weak self] l in self?.setLayout(l, save: false) }
        win.onFinish = { [weak self] l in
            guard let self else { return }
            self.setLayout(l ?? original, save: l != nil)
            self.customizer = nil
        }
        customizer = win
        if presenter.isAvailable && !presenter.isVisible { presenter.present() }
        win.present()
    }

    private var helperPath: String? {
        let exe = Bundle.main.executableURL!.resolvingSymlinksInPath()
        let candidates = [
            exe.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Helpers/agytb"),
            exe.deletingLastPathComponent().appendingPathComponent("agytb"),
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }?.path
    }

    @objc private func menuInstall() {
        guard let helper = helperPath else { NSSound.beep(); return }
        let alert = NSAlert()
        alert.messageText = "Connect Antygravity touch bar app to Antigravity?"
        alert.informativeText = """
        Creates an isolated local plugin at:
        \(Installer.pluginDirectoryURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))

        Your existing ~/.gemini/config/hooks.json is never modified. A backup is saved in ~/Library/Application Support/AntygravityTouchBar/backups/. Nothing leaves your Mac.
        """
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try Installer.install(helperPath: helper)
            let done = NSAlert()
            done.messageText = "Plugin installed"
            done.informativeText = "If live events do not appear in the next turn, reload plugins or restart Antigravity App. You can verify incoming events with `agytb status`."
            done.runModal()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func menuUninstall() {
        let alert = NSAlert()
        alert.messageText = "Disconnect Antigravity plugin?"
        let displayPath = Installer.pluginDirectoryURL.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        alert.informativeText = "Saves a backup and removes only \(displayPath). Your other hooks and plugins stay untouched."
        alert.addButton(withTitle: "Disconnect")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do { try Installer.uninstall() } catch { NSAlert(error: error).runModal() }
    }
}
