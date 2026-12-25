import AppKit
import AgyBarCore

final class BarView: NSView {
    var onAction: ((BarAction) -> Void)?
    var barLayout: BarLayout = .standard { didSet { if barLayout != oldValue { rebuildWidgets() } } }
    var autoShowClaudeCompanion = true { didSet { if autoShowClaudeCompanion != oldValue { needsLayout = true } } }
    var isInteractive = true
    var adaptWidth: CGFloat?

    private let main = CALayer.plain()
    private var widgets: [Widget] = []
    private let autoClaude = ClaudeCompanionWidget(WidgetConfig(.claude, id: "claude-companion-auto"))
    private let pressHighlight = CALayer.plain()
    private let actionButton = CALayer.plain()
    private let actionLabel = TextLayer()
    private var actionButtonFrame: CGRect = .zero
    private let detailLayer = CALayer.plain()
    private let detailText = TextLayer()
    private let leftArrow = TextLayer()
    private let rightArrow = TextLayer()
    private var detailKind: DetailKind?
    private var detailTimer: DispatchWorkItem?
    private(set) var model: BarModel?
    private let gap: CGFloat = 14

    override init(frame: NSRect) {
        super.init(frame: frame)
        let root = CALayer.plain()
        root.backgroundColor = Theme.barBackground.cgColor
        root.masksToBounds = true
        layer = root
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        allowedTouchTypes = [.direct]

        pressHighlight.backgroundColor = Theme.pressed.cgColor
        pressHighlight.cornerRadius = 7
        pressHighlight.opacity = 0
        main.addSublayer(pressHighlight)

        actionButton.cornerRadius = 7
        actionButton.opacity = 0
        actionButton.isHidden = true
        actionButton.addSublayer(actionLabel)
        main.addSublayer(actionButton)

        autoClaude.isHidden = true
        main.insertSublayer(autoClaude, below: actionButton)

        root.addSublayer(main)

        leftArrow.text = NSAttributedString("‹", font: .systemFont(ofSize: 14, weight: .bold), color: Theme.tertiary)
        rightArrow.text = NSAttributedString("›", font: .systemFont(ofSize: 14, weight: .bold), color: Theme.tertiary)
        leftArrow.isHidden = true
        rightArrow.isHidden = true
        root.addSublayer(leftArrow)
        root.addSublayer(rightArrow)

        detailLayer.backgroundColor = Theme.barBackground.cgColor
        detailLayer.opacity = 0
        detailLayer.isHidden = true
        detailLayer.addSublayer(detailText)
        root.addSublayer(detailLayer)

        rebuildWidgets()
    }

    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { false }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: Theme.height) }

    var diagnostics: [String] {
        widgets.map { "\($0.kind.rawValue) x=\(Int($0.frame.minX)) w=\(Int($0.frame.width)) pref=\(Int($0.preferredWidth)) hidden=\($0.isHidden)" }
    }

    func widgetFrames() -> [(id: String, frame: CGRect)] {
        widgets.filter { !$0.isHidden && $0.opacity > 0 }.map { ($0.config.id, $0.frame.offsetBy(dx: edgeInset, dy: 0)) }
    }

    func widgetImage(_ id: String) -> CGImage? {
        guard let w = widgets.first(where: { $0.config.id == id }), w.bounds.width > 0 else { return nil }
        let pad: CGFloat = 6
        let size = CGSize(width: w.bounds.width + pad * 2, height: bounds.height)
        return BrandAssets.renderImage(size: size) { ctx, rect in
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 7, cornerHeight: 7, transform: nil))
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            ctx.translateBy(x: pad, y: 0)
            w.render(in: ctx)
        }
    }

    private var edgeInset: CGFloat { (model?.pages.count ?? 0) > 1 ? 14 : 0 }

    private func rebuildWidgets() {
        let old = Dictionary(widgets.map { ($0.config.id, $0) }, uniquingKeysWith: { a, _ in a })
        let next = barLayout.widgets.map { c -> Widget in
            if let w = old[c.id], w.config == c { return w }
            return Widget.make(c)
        }
        CALayer.still {
            for w in widgets where !next.contains(where: { $0 === w }) { w.removeFromSuperlayer() }
            for w in next where w.superlayer == nil { main.insertSublayer(w, below: actionButton) }
        }
        widgets = next
        if let m = model {
            model = nil
            render(m, animated: false)
        }
        needsLayout = true
    }

    func render(_ model: BarModel, now: Date = Date(), animated: Bool = true) {
        let previous = self.model
        self.model = model
        let switched = previous?.rootConversationId != nil && model.rootConversationId != nil && previous?.rootConversationId != model.rootConversationId
        let animate = animated && previous != nil && window != nil && detailKind == nil

        for w in widgets { w.update(model, animated: animate && !switched) }
        autoClaude.update(model, animated: animate && !switched)
        tick(now: now, model: model, animated: animate)

        let showCTA = model.phase == .waiting || model.phase == .error
        if model.phase == .waiting {
            actionButton.backgroundColor = Theme.waitingBg.cgColor
            actionButton.borderColor = Theme.waiting.cgColor
            actionButton.borderWidth = 0.75
            let isCompact = (adaptWidth ?? bounds.width) <= 760
            actionLabel.text = NSAttributedString(isCompact ? "Open App ↗" : "Open Antigravity ↗", font: Theme.label, color: Theme.waiting)
        } else if model.phase == .error {
            actionButton.backgroundColor = Theme.key.cgColor
            actionButton.borderColor = NSColor.clear.cgColor
            actionButton.borderWidth = 0
            actionLabel.text = NSAttributedString("Open App", font: Theme.label, color: Theme.primary)
        }
        actionButton.isHidden = !showCTA
        actionButton.opacity = showCTA ? 1 : 0

        let multi = model.pages.count > 1
        leftArrow.isHidden = !multi || model.pageIndex == 0
        rightArrow.isHidden = !multi || model.pageIndex >= model.pages.count - 1
        rightArrow.text = NSAttributedString("›", font: .systemFont(ofSize: 14, weight: .bold),
                                             color: model.waitingElsewhereCount > 0 ? Theme.waiting : Theme.tertiary)

        if switched && animate {
            let dir: CGFloat = model.pageIndex >= (previous?.pageIndex ?? 0) ? 1 : -1
            let move = CABasicAnimation(keyPath: "transform.translation.x")
            move.fromValue = dir * 34
            move.toValue = 0
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0; fade.toValue = 1
            let g = CAAnimationGroup()
            g.animations = [move, fade]; g.duration = 0.38; g.timingFunction = Theme.easeOut
            main.add(g, forKey: "slide")
        }

        if let detailKind { updateDetailText(detailKind, model: model, now: now) }
        needsLayout = true
    }

    func tick(now: Date, model: BarModel? = nil, animated: Bool = true) {
        guard let model = model ?? self.model else { return }
        var resized = false
        for w in widgets {
            let before = w.preferredWidth
            w.tick(model, now: now, animated: animated && detailKind == nil)
            if w.preferredWidth != before { resized = true }
        }
        if resized { needsLayout = true }
    }

    func showDetail(_ kind: DetailKind?) {
        guard kind != detailKind else { return }
        detailKind = kind
        detailTimer?.cancel()
        if let kind, let model {
            updateDetailText(kind, model: model, now: Date())
            CALayer.still {
                detailLayer.isHidden = false
                detailLayer.frame = bounds
            }
            CALayer.animate(Theme.normal) {
                detailLayer.opacity = 1
                main.opacity = 0
            }
            let work = DispatchWorkItem { [weak self] in self?.showDetail(nil) }
            detailTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
        } else {
            CALayer.animate(Theme.quick, Theme.easeOut, {
                detailLayer.opacity = 0
                main.opacity = 1
            }) { [weak self] in
                if self?.detailKind == nil { self?.detailLayer.isHidden = true }
            }
        }
    }

    private func updateDetailText(_ kind: DetailKind, model: BarModel, now: Date) {
        switch kind {
        case .status:
            var parts: [String] = []
            if let t = model.topic { parts.append(t) }
            parts.append(model.statusTitle)
            if let d = model.detail ?? model.message { parts.append(d) }
            if let start = model.turnStartedAt { parts.append(Format.duration(now.timeIntervalSince(start))) }
            if model.toolCount > 0 { parts.append("\(model.toolCount) calls") }
            if model.activeSubagents > 0 { parts.append("+\(model.activeSubagents) subagents") }
            if let m = model.modelName { parts.append(m) }
            parts.append("(tap to close · tap logo for App)")
            detailText.text = NSAttributedString(parts.joined(separator: "  ·  "), font: Theme.small, color: Theme.primary)
        case .project:
            guard let p = model.project else {
                detailText.text = NSAttributedString("No project", font: Theme.small, color: Theme.secondary)
                return
            }
            var parts = [p.name, p.displayPath]
            if let b = p.branch { parts.append("branch: \(b)") }
            if let n = p.changedFiles { parts.append("\(n) changed") }
            detailText.text = NSAttributedString(parts.joined(separator: "  ·  "), font: Theme.small, color: Theme.primary)
        }
        detailText.place(x: 12, midY: bounds.midY, maxWidth: max(bounds.width - 24, 60))
    }

    override func layout() {
        super.layout()
        CALayer.still {
            let inset = edgeInset
            main.frame = CGRect(x: inset, y: 0, width: max(bounds.width - 2 * inset, 0), height: bounds.height)
            leftArrow.place(x: 3, midY: bounds.midY)
            rightArrow.place(x: bounds.width - 11, midY: bounds.midY)
            detailLayer.frame = bounds
            detailText.place(x: 12, midY: bounds.midY, maxWidth: max(bounds.width - 24, 60))

            let w = main.bounds.width
            let effW = adaptWidth ?? w
            for x in widgets { x.adapt(to: effW) }
            autoClaude.adapt(to: effW)

            var limit = w - 10
            if !actionButton.isHidden {
                if model?.phase == .waiting {
                    actionLabel.text = NSAttributedString(effW <= 760 ? "Open App ↗" : "Open Antigravity ↗", font: Theme.label, color: Theme.waiting)
                }
                let lw = (actionLabel.text?.textWidth ?? 60) + 20
                actionButtonFrame = CGRect(x: max(w - lw - 10, 0), y: round(bounds.midY - 12), width: lw, height: 24)
                actionButton.frame = actionButtonFrame
                actionLabel.place(x: 10, midY: 12)
                limit = actionButtonFrame.minX - gap
            } else {
                actionButtonFrame = .zero
            }

            var visible = widgets.filter { $0.hasContent && !(actionButton.isHidden == false && ($0.kind == .project || $0.kind == .files || $0.kind == .clock || $0.kind == .model || $0.kind == .branch || $0.kind == .tokens)) }
            let useAutoClaude = autoShowClaudeCompanion && !barLayout.contains(.claude) && autoClaude.hasContent
            if useAutoClaude {
                if let stIdx = visible.firstIndex(where: { $0.kind == .status }) {
                    visible.insert(autoClaude, at: stIdx + 1)
                } else {
                    visible.append(autoClaude)
                }
            }

            let frames = arrange(visible, limit: limit)
            for item in widgets + [autoClaude] {
                if let f = frames[ObjectIdentifier(item)] {
                    item.frame = CGRect(x: f.minX, y: 0, width: f.width, height: bounds.height)
                    item.isHidden = false
                    item.setNeedsLayout()
                } else {
                    item.isHidden = true
                }
            }
        }
    }

    private func spacing(_ a: Widget, _ b: Widget) -> CGFloat {
        (a.kind == .divider || b.kind == .divider) ? 9 : gap
    }

    private func arrange(_ input: [Widget], limit: CGFloat) -> [ObjectIdentifier: CGRect] {
        let leading: CGFloat = 8
        var list = input
        func trimDividers() {
            while list.first?.kind == .divider { list.removeFirst() }
            while list.last?.kind == .divider { list.removeLast() }
        }
        func gaps() -> CGFloat { zip(list, list.dropFirst()).reduce(0) { $0 + spacing($1.0, $1.1) } }
        func fixed() -> CGFloat { list.filter { !$0.kind.isFlexible }.reduce(0) { $0 + $1.preferredWidth } }
        func flexMin() -> CGFloat { list.filter { $0.kind.isFlexible }.reduce(0) { $0 + $1.minimumWidth } }

        trimDividers()
        while list.count > 1 && leading + fixed() + gaps() + flexMin() > limit {
            // Preserve brand, status, Claude companion, and clock as long as possible.
            if let i = list.lastIndex(where: { !$0.kind.isFlexible && $0.kind != .brand && $0.kind != .divider && $0.kind != .claude && $0.kind != .clock }) {
                list.remove(at: i)
            } else if let i = list.lastIndex(where: { $0.kind == .flexSpace }) {
                list.remove(at: i)
            } else if let i = list.lastIndex(where: { !$0.kind.isFlexible && $0.kind != .brand && $0.kind != .divider }) {
                list.remove(at: i)
            } else {
                list.removeLast()
            }
            trimDividers()
        }

        var remaining = max(limit - leading - fixed() - gaps(), 0)
        var widths: [ObjectIdentifier: CGFloat] = [:]
        let flexSpaces = list.filter { $0.kind == .flexSpace }
        let statuses = list.filter { $0.kind == .status }

        // Status absorbs remaining room cleanly; if extra widgets follow on the right, push them right when no explicit flexSpace exists
        if flexSpaces.isEmpty, let st = statuses.first {
            let w = min(max(st.preferredWidth, st.minimumWidth), remaining)
            widths[ObjectIdentifier(st)] = w
            remaining -= w
        } else {
            for s in statuses {
                let w = min(max(s.preferredWidth, s.minimumWidth), remaining)
                widths[ObjectIdentifier(s)] = w
                remaining -= w
            }
        }
        var extraRightShift: CGFloat = 0
        let anchorIdx = list.firstIndex(where: { $0.kind == .claude }) ?? list.firstIndex(where: { $0.kind == .status })
        if flexSpaces.isEmpty && remaining > 0, let anchorIdx, anchorIdx < list.count - 1 {
            extraRightShift = remaining
        } else if !flexSpaces.isEmpty {
            for fs in flexSpaces { widths[ObjectIdentifier(fs)] = remaining / CGFloat(flexSpaces.count) }
        }

        var frames: [ObjectIdentifier: CGRect] = [:]
        var x = leading
        for (i, item) in list.enumerated() {
            if i > 0 { x += spacing(list[i - 1], item) }
            if extraRightShift > 0, let anchorIdx, i == anchorIdx + 1 {
                x += extraRightShift
            }
            let w = widths[ObjectIdentifier(item)] ?? item.preferredWidth
            frames[ObjectIdentifier(item)] = CGRect(x: round(x), y: 0, width: round(w), height: bounds.height)
            x += w
        }
        return frames
    }

    // MARK: - Touch & Mouse Interaction
    private var startPoint: CGPoint = .zero
    private var pressedWidget: Widget?

    private func handleDown(at p: CGPoint) {
        startPoint = p
        if detailKind != nil { return }
        let local = CGPoint(x: p.x - edgeInset, y: p.y)
        if !actionButton.isHidden && actionButtonFrame.insetBy(dx: -4, dy: -2).contains(local) {
            CALayer.animate(0.08) { actionButton.opacity = 0.72 }
            return
        }
        if local.x >= 0 && local.x <= main.bounds.width,
           let hit = (widgets + [autoClaude]).first(where: { !$0.isHidden && $0.frame.insetBy(dx: -6, dy: 0).contains(local) }),
           hit.tap != .none {
            pressedWidget = hit
            if hit.usesKeyPress {
                hit.setPressed(true)
            } else {
                CALayer.still { pressHighlight.frame = hit.frame.insetBy(dx: -6, dy: 2) }
                CALayer.animate(0.08) { pressHighlight.opacity = 1 }
            }
        }
    }

    private func handleUp(at p: CGPoint) {
        CALayer.animate(Theme.quick) {
            pressHighlight.opacity = 0
            if !actionButton.isHidden { actionButton.opacity = 1 }
        }
        pressedWidget?.setPressed(false)
        defer { pressedWidget = nil }

        let dx = p.x - startPoint.x
        if abs(dx) > 40 && (model?.pages.count ?? 0) > 1 {
            onAction?(dx < 0 ? .nextSession : .previousSession)
            return
        }
        if detailKind != nil {
            showDetail(nil)
            return
        }
        if p.x < edgeInset && !leftArrow.isHidden { onAction?(.previousSession); return }
        if p.x > bounds.width - edgeInset && !rightArrow.isHidden { onAction?(.nextSession); return }

        let local = CGPoint(x: p.x - edgeInset, y: p.y)
        if !actionButton.isHidden && actionButtonFrame.insetBy(dx: -4, dy: -2).contains(local) {
            onAction?(.openApp)
            return
        }
        if let hit = pressedWidget {
            switch hit.tap {
            case .openApp: onAction?(.openApp)
            case .openFinder: onAction?(.openFinder)
            case .switchToClaude:
                if let cw = hit as? ClaudeCompanionWidget {
                    let ptInWidget = CGPoint(x: local.x - cw.frame.minX, y: local.y - cw.frame.minY)
                    if let action = cw.action(atLocalPoint: ptInWidget) {
                        onAction?(action)
                    }
                } else {
                    onAction?(.switchToClaude)
                }
            case .detail(let kind): showDetail(kind)
            case .none: break
            }
        }
    }

    private func handleCancel() {
        CALayer.animate(Theme.quick) {
            pressHighlight.opacity = 0
            if !actionButton.isHidden { actionButton.opacity = 1 }
        }
        pressedWidget?.setPressed(false)
        pressedWidget = nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? { isInteractive ? super.hitTest(point) : nil }
    override func mouseDown(with event: NSEvent) { handleDown(at: convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) { handleUp(at: convert(event.locationInWindow, from: nil)) }
    override func touchesBegan(with event: NSEvent) {
        if let t = event.touches(matching: .began, in: self).first {
            handleDown(at: t.location(in: self))
        }
    }
    override func touchesCancelled(with event: NSEvent) {
        handleCancel()
    }
    override func touchesEnded(with event: NSEvent) {
        if let t = event.touches(matching: .ended, in: self).first {
            handleUp(at: t.location(in: self))
        }
    }
}
