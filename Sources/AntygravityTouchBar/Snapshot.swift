import AppKit
import AgyBarCore

enum Snapshot {
    struct Case {
        var name: String
        var model: BarModel
        var width: CGFloat = Theme.fullWidth
        var layout: BarLayout = .standard
        var detail: DetailKind? = nil
    }

    static func sampleWorkingModel(now: Date = Date()) -> BarModel {
        let project = ProjectModel(name: "antygravity-tb", path: NSHomeDirectory(), branch: "main", changedFiles: 3)
        let pages = [
            SessionPage(rootConversationId: "s1", phase: .working),
            SessionPage(rootConversationId: "s2", phase: .completed),
            SessionPage(rootConversationId: "s3", phase: .idle),
        ]
        return BarModel(
            phase: .working,
            activity: .editing,
            detail: "BarView.swift",
            phaseSince: now.addingTimeInterval(-72),
            turnStartedAt: now.addingTimeInterval(-72),
            toolCount: 7,
            activeSubagents: 2,
            project: project,
            conversationId: "s1",
            rootConversationId: "s1",
            sessionCount: 3,
            source: .live,
            topic: "Touch Bar plan",
            modelName: "Gemini Helium",
            tokens: TokenSnapshot(inputTokens: 14_200, outputTokens: 1_800),
            pages: pages,
            pageIndex: 0
        )
    }

    private static func cases(now: Date) -> [Case] {
        let proj = ProjectModel(name: "antygravity-tb", path: NSHomeDirectory(), branch: "main", changedFiles: 3)
        let longProj = ProjectModel(name: "very-long-monorepo-workspace-name-2026", path: "/tmp/x", branch: "feature/touchbar-long-branch-name", changedFiles: 12)
        let pages = [
            SessionPage(rootConversationId: "s1", phase: .working),
            SessionPage(rootConversationId: "s2", phase: .waiting),
            SessionPage(rootConversationId: "s3", phase: .idle),
        ]
        let working = sampleWorkingModel(now: now)
        let idle = BarModel(phase: .idle, project: proj, source: .live, topic: "Ready", modelName: "Gemini Helium")
        let offline = BarModel(phase: .offline, project: proj, source: .none)
        let waiting = BarModel(
            phase: .waiting, message: "2 options · ask_question",
            phaseSince: now.addingTimeInterval(-12), turnStartedAt: now.addingTimeInterval(-12),
            project: proj, conversationId: "s1", rootConversationId: "s1", sessionCount: 3, source: .live,
            topic: "Auth refactor", pages: pages, pageIndex: 0
        )
        let completed = BarModel(
            phase: .completed, lastTurnDuration: 84, project: proj,
            conversationId: "s1", rootConversationId: "s1", sessionCount: 3, source: .live,
            topic: "Fix tests", pages: pages, pageIndex: 0
        )
        let canceled = BarModel(phase: .canceled, message: "by user", project: proj, source: .live, topic: "Ready")
        let error = BarModel(phase: .error, message: "Max invocations", project: proj, source: .live, topic: "Build script")
        let stress = BarModel(
            phase: .working, activity: .runningCommands,
            detail: "swift build --arch x86_64 --configuration release --verbose",
            turnStartedAt: now.addingTimeInterval(-248), toolCount: 19, activeSubagents: 3,
            project: longProj, source: .demo, topic: "Bardzo długi temat rozmowy testujący obcinanie"
        )
        let multi = BarModel(
            phase: .working, activity: .runningTests, detail: "swift test",
            turnStartedAt: now.addingTimeInterval(-42), activeSubagents: 2,
            project: proj, conversationId: "s1", rootConversationId: "s1", sessionCount: 3, source: .live,
            topic: "Touch Bar plan", pages: pages, pageIndex: 1, waitingElsewhereCount: 1
        )
        let claudeSearching = BarModel(
            phase: .working, activity: .searching,
            detail: "Check installed browsers and tools",
            turnStartedAt: now.addingTimeInterval(-12),
            project: nil, source: .live,
            claudeCompanion: ClaudeCompanionModel(phase: "working", label: "Editing", sessionCount: 1, updatedAt: now)
        )
        let claudeApproval = BarModel(
            phase: .working, activity: .editing,
            detail: "BarView.swift",
            turnStartedAt: now.addingTimeInterval(-44),
            project: proj, source: .live,
            claudeCompanion: ClaudeCompanionModel(phase: "attention", label: "Approval", sessionCount: 1, updatedAt: now)
        )
        let claudeFull = BarModel(
            phase: .working, activity: .editing,
            detail: "BarView.swift",
            turnStartedAt: now.addingTimeInterval(-72),
            activeSubagents: 2,
            project: proj, source: .live,
            claudeCompanion: ClaudeCompanionModel(phase: "idle", label: "Ready", sessionCount: 1, updatedAt: now)
        )
        let claudeRequest = BarModel(
            phase: .working, activity: .searching,
            detail: "Check installed browsers and tools",
            turnStartedAt: now.addingTimeInterval(-12),
            project: nil, source: .live,
            claudeCompanion: ClaudeCompanionModel(
                phase: "attention", label: "Approval", sessionCount: 1, updatedAt: now,
                pendingRequest: ClaudePendingRequest(id: "r1", sessionId: "cs1", kind: "permission", title: "Run command?", detail: "npm test")
            )
        )
        let waitingMultiClaude = BarModel(
            phase: .waiting, message: "3 options · ask_question",
            phaseSince: now.addingTimeInterval(-55), turnStartedAt: now.addingTimeInterval(-55),
            project: nil, conversationId: "s1", rootConversationId: "s1", sessionCount: 2, source: .live,
            topic: "Auth refactor", pages: Array(pages.prefix(2)), pageIndex: 1,
            claudeCompanion: ClaudeCompanionModel(phase: "idle", label: "Ready", sessionCount: 1, updatedAt: now)
        )
        return [
            Case(name: "1000-offline", model: offline),
            Case(name: "1000-idle", model: idle, layout: BarLayout(kinds: [.brand, .divider, .status, .model, .project, .clock])),
            Case(name: "1000-working", model: working),
            Case(name: "1000-waiting", model: waiting),
            Case(name: "1000-completed", model: completed),
            Case(name: "1000-canceled", model: canceled),
            Case(name: "1000-error", model: error),
            Case(name: "1000-multisession", model: multi),
            Case(name: "685-working", model: working, width: Theme.compactWidth),
            Case(name: "685-waiting", model: waiting, width: Theme.compactWidth),
            Case(name: "685-stress-long", model: stress, width: Theme.compactWidth),
            Case(name: "636-waiting-multi-claude", model: waitingMultiClaude, width: Theme.companionCompactWidth),
            Case(name: "636-claude-working", model: claudeSearching, width: Theme.companionCompactWidth),
            Case(name: "636-claude-approval", model: claudeApproval, width: Theme.companionCompactWidth),
            Case(name: "636-claude-request", model: claudeRequest, width: Theme.companionCompactWidth),
            Case(name: "636-claude-with-project", model: claudeFull, width: Theme.companionCompactWidth),
            Case(name: "1000-detail-status", model: working, detail: .status),
            Case(name: "1000-detail-project", model: working, detail: .project),
        ]
    }

    static func renderAll(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let now = Date()
        let list = cases(now: now)
        let scale: CGFloat = 2
        let rowH: CGFloat = Theme.height + 26
        let sheetW: CGFloat = Theme.fullWidth + 32
        let sheetH: CGFloat = rowH * CGFloat(list.count) + 16
        guard let sheet = CGContext(
            data: nil, width: Int(sheetW * scale), height: Int(sheetH * scale),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        sheet.scaleBy(x: scale, y: scale)
        sheet.setFillColor(NSColor(srgbRed: 0.086, green: 0.094, blue: 0.114, alpha: 1).cgColor)
        sheet.fill(CGRect(x: 0, y: 0, width: sheetW, height: sheetH))

        for (i, c) in list.enumerated() {
            let view = BarView(frame: NSRect(x: 0, y: 0, width: c.width, height: Theme.height))
            view.barLayout = c.layout
            view.render(c.model, now: now, animated: false)
            view.layout()
            if let d = c.detail { view.showDetail(d) }
            layoutTree(view.layer)

            let y = sheetH - CGFloat(i + 1) * rowH - 4
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: sheet, flipped: false)
            NSAttributedString("\(c.name)  (\(Int(c.width))×30 pt)", font: .systemFont(ofSize: 10, weight: .medium), color: NSColor(white: 1, alpha: 0.5)).draw(at: CGPoint(x: 16, y: y + Theme.height + 6))
            NSGraphicsContext.restoreGraphicsState()

            sheet.saveGState()
            sheet.translateBy(x: 16, y: y)
            sheet.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: c.width, height: Theme.height), cornerWidth: 6, cornerHeight: 6, transform: nil))
            sheet.clip()
            view.layer?.render(in: sheet)
            sheet.restoreGState()

            sheet.setStrokeColor(Theme.hairline.cgColor)
            sheet.setLineWidth(0.75)
            sheet.addPath(CGPath(roundedRect: CGRect(x: 16, y: y, width: c.width, height: Theme.height), cornerWidth: 6, cornerHeight: 6, transform: nil))
            sheet.strokePath()
        }
        if let cg = sheet.makeImage(), let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) {
            let out = dir.appendingPathComponent("sheet.png")
            try? data.write(to: out)
            print("wrote \(out.path)")
        }
    }

    static func renderCustomizer(to file: URL) {
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        let win = CustomizeWindow(layout: .standard, barWidth: 990)
        guard let view = win.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
        print("wrote \(file.path)")
    }

    static func png(of view: NSView, scale: CGFloat = 2) -> Data? {
        guard view.bounds.width > 0, let layer = view.layer else { return nil }
        return BrandAssets.renderImage(size: view.bounds.size, scale: scale) { ctx, rect in
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fill(rect)
            (layer.presentation() ?? layer).render(in: ctx)
        }.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    private static func layoutTree(_ layer: CALayer?) {
        guard let layer else { return }
        layer.layoutIfNeeded()
        layer.sublayers?.forEach { layoutTree($0) }
    }
}
