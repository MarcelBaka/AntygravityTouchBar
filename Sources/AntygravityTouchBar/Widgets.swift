import AppKit
import AgyBarCore

enum BarAction {
    case openApp
    case openFinder
    case switchToClaude
    case respondClaude(requestId: String, action: String)
    case nextSession
    case previousSession
    case showSystemBar
    case showDetail(DetailKind)
    case closeDetail
}

enum DetailKind: Equatable {
    case status, project
}

enum WidgetTap: Equatable {
    case none, openApp, openFinder, switchToClaude, detail(DetailKind)
}

class Widget: CALayer {
    let config: WidgetConfig
    var kind: WidgetKind { config.kind }
    var preferredWidth: CGFloat = 0
    var minimumWidth: CGFloat = 0
    var hasContent = true
    var tap: WidgetTap { .none }
    var usesKeyPress: Bool { false }
    var slideLayer: CALayer { self }

    init(_ config: WidgetConfig) {
        self.config = config
        super.init()
        contentsScale = Theme.scale
        actions = ["bounds": NSNull(), "position": NSNull(), "frame": NSNull()]
    }

    override init(layer: Any) {
        self.config = (layer as? Widget)?.config ?? WidgetConfig(.space)
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(_ model: BarModel, animated: Bool) {}
    func tick(_ model: BarModel, now: Date, animated: Bool) {}
    func adapt(to barWidth: CGFloat) {}
    func setPressed(_ on: Bool) {}

    static func make(_ config: WidgetConfig) -> Widget {
        switch config.kind {
        case .brand: return BrandWidget(config)
        case .status: return StatusWidget(config)
        case .timer: return TimerWidget(config)
        case .tools: return ToolsWidget(config)
        case .subagents: return SubagentsWidget(config)
        case .model: return ModelWidget(config)
        case .tokens: return TokensWidget(config)
        case .project: return ProjectWidget(config)
        case .branch: return BranchWidget(config)
        case .files: return FilesWidget(config)
        case .openApp: return ActionButtonWidget(config, isApp: true)
        case .finder: return ActionButtonWidget(config, isApp: false)
        case .clock: return ClockWidget(config)
        case .claude: return ClaudeCompanionWidget(config)
        case .divider: return DividerWidget(config)
        case .space: return SpaceWidget(config)
        case .flexSpace: return FlexSpaceWidget(config)
        }
    }
}

final class BrandWidget: Widget {
    override var tap: WidgetTap { .openApp }

    private let logoLayer = CALayer()
    private let topicLayer = TextLayer()
    private var dotLayers: [CAShapeLayer] = []
    private let demoTag = CALayer.plain()
    private let demoText = TextLayer()
    private var compact = false
    private var phase: Phase = .offline
    private var showTopic = true
    private var showDots = true
    private var lastModel: BarModel?

    override init(_ config: WidgetConfig) {
        super.init(config)
        logoLayer.contentsGravity = .resizeAspect
        logoLayer.contentsScale = Theme.scale
        logoLayer.contents = BrandAssets.colorCGImage
        addSublayer(logoLayer)
        addSublayer(topicLayer)

        demoTag.backgroundColor = Theme.workingBg.cgColor
        demoTag.cornerRadius = 4
        demoTag.isHidden = true
        demoText.text = NSAttributedString("DEMO", font: Theme.tag, color: Theme.working, kern: 0.4)
        demoTag.addSublayer(demoText)
        addSublayer(demoTag)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func adapt(to barWidth: CGFloat) {
        let next = barWidth <= 760
        guard next != compact else { recalcWidth(); return }
        compact = next
        if let m = lastModel {
            applyTopic(m)
        }
        recalcWidth()
        setNeedsLayout()
    }

    private func applyTopic(_ model: BarModel) {
        let isOff = model.phase == .offline
        showTopic = config.isOn("topic") && !compact
        let topicStr = showTopic ? (model.topic ?? (model.phase == .idle ? "Ready" : nil)) : nil
        topicLayer.text = topicStr.map { NSAttributedString($0, font: Theme.topic, color: isOff ? Theme.tertiary : Theme.secondary) }
    }

    override func update(_ model: BarModel, animated: Bool) {
        lastModel = model
        phase = model.phase
        showDots = config.isOn("dots") && model.pages.count > 1

        let isOff = model.phase == .offline
        logoLayer.contents = isOff ? BrandAssets.dimmedCGImage : BrandAssets.colorCGImage
        logoLayer.opacity = isOff ? 0.42 : 1.0
        updateLogoMotion(model.phase)

        demoTag.isHidden = model.source != .demo
        applyTopic(model)

        while dotLayers.count < (showDots ? model.pages.count : 0) {
            let d = CAShapeLayer()
            d.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 5, height: 5), transform: nil)
            d.bounds = CGRect(x: 0, y: 0, width: 5, height: 5)
            addSublayer(d)
            dotLayers.append(d)
        }
        while dotLayers.count > (showDots ? model.pages.count : 0) {
            dotLayers.removeLast().removeFromSuperlayer()
        }
        for (i, d) in dotLayers.enumerated() {
            let p = model.pages[i].phase
            d.fillColor = Theme.accent(for: p).withAlphaComponent(i == model.pageIndex ? 1.0 : 0.45).cgColor
        }
        recalcWidth()
        setNeedsLayout()
    }

    private func updateLogoMotion(_ phase: Phase) {
        logoLayer.removeAnimation(forKey: "breath")
        guard phase == .working else { return }
        let op = CABasicAnimation(keyPath: "opacity")
        op.fromValue = 0.62
        op.toValue = 1.0
        let lift = CABasicAnimation(keyPath: "transform.translation.y")
        lift.fromValue = -0.8
        lift.toValue = 0.8
        let group = CAAnimationGroup()
        group.animations = [op, lift]
        group.duration = 2.4
        group.autoreverses = true
        group.repeatCount = .infinity
        group.timingFunction = Theme.easeInOut
        logoLayer.add(group, forKey: "breath")
    }

    private func recalcWidth() {
        var w: CGFloat = 18
        if !demoTag.isHidden { w += 6 + 34 }
        if let t = topicLayer.text, t.length > 0 { w += 8 + min(t.textWidth, 128) }
        if !dotLayers.isEmpty { w += 8 + CGFloat(dotLayers.count) * 5 + CGFloat(max(dotLayers.count - 1, 0)) * 3.5 }
        preferredWidth = ceil(w)
        minimumWidth = 18
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        let midY = bounds.midY
        var x: CGFloat = 0
        logoLayer.frame = CGRect(x: x, y: round(midY - 9), width: 18, height: 18)
        x += 18
        if !demoTag.isHidden {
            x += 6
            demoTag.frame = CGRect(x: x, y: round(midY - 6.5), width: 34, height: 13)
            demoText.place(x: 4, midY: 6.5)
            x += 34
        }
        if let t = topicLayer.text, t.length > 0 {
            x += 8
            let maxT = min(t.textWidth, 128)
            topicLayer.place(x: x, midY: midY, maxWidth: maxT)
            x += maxT
        } else {
            topicLayer.string = nil
        }
        if !dotLayers.isEmpty {
            x += 8
            for d in dotLayers {
                d.position = CGPoint(x: x + 2.5, y: midY)
                x += 8.5
            }
        }
    }
}

final class StatusWidget: Widget {
    override var tap: WidgetTap { .detail(.status) }

    private let dot = CAShapeLayer()
    private let halo = CAShapeLayer()
    private let titleLayer = TextLayer()
    private let detailLayer = TextLayer()
    private let timerLayer = TextLayer()
    private var showDetail = true
    private var showTimer = true
    private var shimmerEnabled = true
    private var phase: Phase = .offline
    private var lastTitle = ""
    private var lastDetail: String?
    private var elapsed: String?

    override init(_ config: WidgetConfig) {
        super.init(config)
        halo.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 16, height: 16), transform: nil)
        halo.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
        halo.opacity = 0
        addSublayer(halo)

        dot.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 8.5, height: 8.5), transform: nil)
        dot.bounds = CGRect(x: 0, y: 0, width: 8.5, height: 8.5)
        addSublayer(dot)

        addSublayer(titleLayer)
        addSublayer(detailLayer)
        addSublayer(timerLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func update(_ model: BarModel, animated: Bool) {
        let oldPhase = phase
        phase = model.phase
        showDetail = config.isOn("detail")
        showTimer = config.isOn("timer")
        shimmerEnabled = config.isOn("shimmer")

        let accent = Theme.accent(for: phase)
        CALayer.animate(animated ? Theme.normal : 0) {
            dot.fillColor = accent.cgColor
            halo.fillColor = accent.cgColor
        }

        lastTitle = model.statusTitle
        switch phase {
        case .working: lastDetail = showDetail ? model.detail : nil
        case .waiting, .error, .canceled: lastDetail = showDetail ? model.message : nil
        case .completed: lastDetail = model.lastTurnDuration.map { "in " + Format.duration($0) }
        case .idle, .offline: lastDetail = nil
        }

        titleLayer.text = NSAttributedString(lastTitle, font: Theme.status, color: phase == .offline ? Theme.tertiary : Theme.primary)
        detailLayer.text = lastDetail.map { NSAttributedString($0, font: Theme.statusDetail, color: Theme.secondary) }

        if animated && oldPhase != phase {
            playTransitionPulse(from: oldPhase, to: phase)
        }
        updateShimmer()
        recalcWidth()
        setNeedsLayout()
    }

    override func tick(_ model: BarModel, now: Date, animated: Bool) {
        if showTimer, (model.phase == .working || model.phase == .waiting), let start = model.turnStartedAt {
            elapsed = Format.elapsed(now.timeIntervalSince(start))
            timerLayer.text = NSAttributedString(elapsed!, font: Theme.digits, color: Theme.accent(for: model.phase))
        } else {
            elapsed = nil
            timerLayer.text = nil
        }
        recalcWidth()
        setNeedsLayout()
    }

    private func playTransitionPulse(from: Phase, to: Phase) {
        halo.removeAllAnimations()
        removeAnimation(forKey: "errorNudge")
        if to == .waiting || to == .completed {
            let s = CABasicAnimation(keyPath: "transform.scale")
            s.fromValue = 0.6; s.toValue = to == .completed ? 1.55 : 1.35
            let o = CABasicAnimation(keyPath: "opacity")
            o.fromValue = 0.55; o.toValue = 0.0
            let g = CAAnimationGroup()
            g.animations = [s, o]
            g.duration = to == .completed ? 0.60 : 0.65
            g.timingFunction = Theme.easeOut
            halo.add(g, forKey: "pulse")
        } else if to == .error {
            let n = CAKeyframeAnimation(keyPath: "transform.translation.x")
            n.values = [0, -2, 2, -1, 0]
            n.duration = 0.28
            n.timingFunction = Theme.easeOut
            add(n, forKey: "errorNudge")
        }
    }

    private func updateShimmer() {
        titleLayer.removeAnimation(forKey: "shimmer")
        guard phase == .working && shimmerEnabled else { return }
        let op = CABasicAnimation(keyPath: "opacity")
        op.fromValue = 0.82
        op.toValue = 1.0
        op.duration = 2.8
        op.autoreverses = true
        op.repeatCount = .infinity
        op.timingFunction = Theme.easeInOut
        titleLayer.add(op, forKey: "shimmer")
    }

    private func recalcWidth() {
        let tw = titleLayer.text?.textWidth ?? 0
        let dw = detailLayer.text?.textWidth ?? 0
        let tmw = timerLayer.text?.textWidth ?? 0
        var w: CGFloat = 15 + tw
        if dw > 0 { w += 8 + dw }
        if tmw > 0 { w += 9 + tmw }
        preferredWidth = ceil(w)
        minimumWidth = ceil(15 + min(tw, 80))
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        let midY = bounds.midY
        dot.position = CGPoint(x: 4, y: midY)
        halo.position = dot.position
        var x: CGFloat = 15
        let tmw = timerLayer.text?.textWidth ?? 0
        let canShowTimer = tmw > 0 && bounds.width >= x + tmw + 24
        let reserveTimer = canShowTimer ? tmw + 9 : 0
        let avail = max(bounds.width - x - reserveTimer, 0)

        let titleMax = min(titleLayer.text?.textWidth ?? 0, avail)
        if titleMax >= 8 {
            titleLayer.place(x: x, midY: midY, maxWidth: titleMax)
            x += titleMax
        } else {
            titleLayer.string = nil
        }

        let remForDetail = max(bounds.width - x - reserveTimer - 8, 0)
        if let d = detailLayer.text, d.length > 0, remForDetail >= 28 {
            x += 8
            let dw = min(d.textWidth, remForDetail)
            detailLayer.place(x: x, midY: midY, maxWidth: dw)
            x += dw
        } else {
            detailLayer.string = nil
        }

        if canShowTimer {
            let tx = min(x + 9, max(bounds.width - tmw, 15))
            timerLayer.place(x: tx, midY: midY, maxWidth: max(bounds.width - tx, 0))
        } else {
            timerLayer.string = nil
        }
    }
}

final class TimerWidget: Widget {
    private let textLayer = TextLayer()
    override init(_ config: WidgetConfig) {
        super.init(config)
        addSublayer(textLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ model: BarModel, animated: Bool) {
        tick(model, now: Date(), animated: animated)
    }

    override func tick(_ model: BarModel, now: Date, animated: Bool) {
        let icon = config.isOn("icon") ? "◷ " : ""
        if (model.phase == .working || model.phase == .waiting), let start = model.turnStartedAt {
            textLayer.text = NSAttributedString(icon + Format.elapsed(now.timeIntervalSince(start)), font: Theme.digits, color: Theme.accent(for: model.phase))
        } else if let last = model.lastTurnDuration {
            textLayer.text = NSAttributedString(icon + "in " + Format.duration(last), font: Theme.digits, color: Theme.completed)
        } else {
            textLayer.text = NSAttributedString(icon + "—", font: Theme.digits, color: Theme.tertiary)
        }
        preferredWidth = ceil((textLayer.text?.textWidth ?? 20) + 6)
        minimumWidth = preferredWidth
        setNeedsLayout()
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        textLayer.place(x: 3, midY: bounds.midY)
    }
}

final class ToolsWidget: Widget {
    private let textLayer = TextLayer()
    override init(_ config: WidgetConfig) {
        super.init(config)
        addSublayer(textLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ model: BarModel, animated: Bool) {
        let icon = config.isOn("icon") ? "⌘ " : ""
        let label = model.toolCount == 0 ? "0" : "\(model.toolCount) \(model.toolCount == 1 ? "call" : "calls")"
        textLayer.text = NSAttributedString(icon + label, font: Theme.digits, color: model.toolCount > 0 ? Theme.primary : Theme.tertiary)
        preferredWidth = ceil((textLayer.text?.textWidth ?? 20) + 8)
        minimumWidth = preferredWidth
        setNeedsLayout()
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        textLayer.place(x: 4, midY: bounds.midY)
    }
}

final class SubagentsWidget: Widget {
    private let pill = CALayer.plain()
    private let dot = CAShapeLayer()
    private let textLayer = TextLayer()

    override init(_ config: WidgetConfig) {
        super.init(config)
        pill.backgroundColor = Theme.workingBg.cgColor
        pill.cornerRadius = 5
        addSublayer(pill)
        dot.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 5, height: 5), transform: nil)
        dot.bounds = CGRect(x: 0, y: 0, width: 5, height: 5)
        dot.fillColor = Theme.working.cgColor
        pill.addSublayer(dot)
        pill.addSublayer(textLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ model: BarModel, animated: Bool) {
        hasContent = model.activeSubagents > 0
        let noun = model.activeSubagents == 1 ? "subagent" : "subagents"
        textLayer.text = NSAttributedString("+\(model.activeSubagents) \(noun)", font: NSFont.systemFont(ofSize: 10.5, weight: .semibold), color: Theme.working)
        preferredWidth = hasContent ? ceil((textLayer.text?.textWidth ?? 40) + 24) : 0
        minimumWidth = preferredWidth
        setNeedsLayout()
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        let midY = bounds.midY
        pill.frame = CGRect(x: 0, y: round(midY - 11), width: bounds.width, height: 22)
        dot.position = CGPoint(x: 9.5, y: 11)
        textLayer.place(x: 16.5, midY: 11)
    }
}

final class ModelWidget: Widget {
    private let pill = CALayer.plain()
    private let logoLayer = CALayer()
    private let textLayer = TextLayer()

    override init(_ config: WidgetConfig) {
        super.init(config)
        pill.backgroundColor = Theme.surface.cgColor
        pill.cornerRadius = 6
        addSublayer(pill)
        logoLayer.contentsGravity = .resizeAspect
        logoLayer.contentsScale = Theme.scale
        logoLayer.contents = BrandAssets.colorCGImage
        pill.addSublayer(logoLayer)
        pill.addSublayer(textLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ model: BarModel, animated: Bool) {
        guard let raw = model.modelName, !raw.isEmpty else {
            hasContent = false; preferredWidth = 0; return
        }
        hasContent = true
        let shown = config.isOn("compact") ? (raw.split(separator: " ").last.map(String.init) ?? raw) : raw
        textLayer.text = NSAttributedString(shown, font: Theme.small, color: Theme.secondary)
        let iconW: CGFloat = config.isOn("icon") ? 16 : 0
        preferredWidth = ceil(min(textLayer.text?.textWidth ?? 0, 128) + iconW + 16)
        minimumWidth = 64
        setNeedsLayout()
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        let midY = bounds.midY
        pill.frame = CGRect(x: 0, y: round(midY - 12), width: bounds.width, height: 24)
        let showIcon = config.isOn("icon")
        logoLayer.isHidden = !showIcon
        var x: CGFloat = 8
        if showIcon {
            logoLayer.frame = CGRect(x: x, y: 6, width: 12, height: 12)
            x += 16
        }
        textLayer.place(x: x, midY: 12, maxWidth: max(bounds.width - x - 8, 20))
    }
}

final class TokensWidget: Widget {
    private let pill = CALayer.plain()
    private let textLayer = TextLayer()

    override init(_ config: WidgetConfig) {
        super.init(config)
        pill.backgroundColor = Theme.surface.cgColor
        pill.borderColor = Theme.hairline.cgColor
        pill.borderWidth = 0.75
        pill.cornerRadius = 6
        addSublayer(pill)
        pill.addSublayer(textLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ model: BarModel, animated: Bool) {
        guard let t = model.tokens else {
            textLayer.text = NSAttributedString("tokens —", font: Theme.cardMeta, color: Theme.tertiary)
            preferredWidth = ceil((textLayer.text?.textWidth ?? 40) + 16)
            return
        }
        let s = "\(Format.compactTokens(t.inputTokens)) in · \(Format.compactTokens(t.outputTokens)) out"
        textLayer.text = NSAttributedString(s, font: Theme.cardMeta, color: Theme.secondary)
        preferredWidth = ceil((textLayer.text?.textWidth ?? 60) + 16)
        minimumWidth = preferredWidth
        setNeedsLayout()
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        pill.frame = CGRect(x: 0, y: round(bounds.midY - 12), width: bounds.width, height: 24)
        textLayer.place(x: 8, midY: 12)
    }
}

final class ProjectWidget: Widget {
    override var tap: WidgetTap { .detail(.project) }

    private let card = CALayer.plain()
    private let titleLayer = TextLayer()
    private let metaLayer = TextLayer()
    private var compact = false
    private var lastModel: BarModel?

    override init(_ config: WidgetConfig) {
        super.init(config)
        card.backgroundColor = Theme.surface.cgColor
        card.borderColor = Theme.hairline.cgColor
        card.borderWidth = 0.75
        card.cornerRadius = 6
        addSublayer(card)
        card.addSublayer(titleLayer)
        card.addSublayer(metaLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func adapt(to barWidth: CGFloat) {
        let next = config.isOn("compact") || barWidth <= 760
        guard next != compact else { recalcWidth(); return }
        compact = next
        if let m = lastModel { applyMeta(m) }
        recalcWidth()
        setNeedsLayout()
    }

    private func applyMeta(_ model: BarModel) {
        guard let p = model.project else { metaLayer.text = nil; return }
        var metaParts: [String] = []
        if config.isOn("meta") && !compact {
            if let b = p.branch { metaParts.append(b) }
            if let n = p.changedFiles, n > 0 { metaParts.append("\(n)") }
        }
        let meta = metaParts.joined(separator: " · ")
        metaLayer.text = meta.isEmpty ? nil : NSAttributedString(meta, font: Theme.cardMeta, color: Theme.tertiary)
    }

    override func update(_ model: BarModel, animated: Bool) {
        lastModel = model
        guard let p = model.project else {
            hasContent = false; preferredWidth = 0; return
        }
        hasContent = true
        titleLayer.text = NSAttributedString(p.name, font: Theme.cardTitle, color: Theme.primary)
        applyMeta(model)
        recalcWidth()
        setNeedsLayout()
    }

    private func recalcWidth() {
        let tw = min(titleLayer.text?.textWidth ?? 0, 128)
        let mw = min(metaLayer.text?.textWidth ?? 0, 128)
        preferredWidth = ceil(max(tw, mw) + 18)
        minimumWidth = 68
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        card.frame = CGRect(x: 0, y: round(bounds.midY - 13), width: bounds.width, height: 26)
        let maxW = max(bounds.width - 18, 20)
        if let m = metaLayer.text, m.length > 0 {
            titleLayer.place(x: 9, midY: 17.5, maxWidth: maxW)
            metaLayer.place(x: 9, midY: 7.5, maxWidth: maxW)
        } else {
            titleLayer.place(x: 9, midY: 13, maxWidth: maxW)
            metaLayer.string = nil
        }
    }
}

final class BranchWidget: Widget {
    private let textLayer = TextLayer()
    override init(_ config: WidgetConfig) {
        super.init(config)
        addSublayer(textLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ model: BarModel, animated: Bool) {
        guard let branch = model.project?.branch, !branch.isEmpty else {
            hasContent = false; preferredWidth = 0; return
        }
        hasContent = true
        let prefix = config.isOn("icon") ? "⎇ " : ""
        textLayer.text = NSAttributedString(prefix + branch, font: Theme.small, color: Theme.secondary)
        preferredWidth = ceil(min(textLayer.text?.textWidth ?? 0, 118) + 8)
        minimumWidth = 48
        setNeedsLayout()
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        textLayer.place(x: 4, midY: bounds.midY, maxWidth: max(bounds.width - 8, 16))
    }
}

final class FilesWidget: Widget {
    private let textLayer = TextLayer()
    override init(_ config: WidgetConfig) {
        super.init(config)
        addSublayer(textLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ model: BarModel, animated: Bool) {
        guard let count = model.project?.changedFiles else {
            hasContent = false; preferredWidth = 0; return
        }
        hasContent = true
        let prefix = config.isOn("icon") ? "◻︎ " : ""
        let text = count == 0 ? "clean" : "\(count) \(count == 1 ? "file" : "files")"
        textLayer.text = NSAttributedString(prefix + text, font: Theme.small, color: count > 0 ? Theme.working : Theme.tertiary)
        preferredWidth = ceil((textLayer.text?.textWidth ?? 30) + 8)
        minimumWidth = preferredWidth
        setNeedsLayout()
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        textLayer.place(x: 4, midY: bounds.midY)
    }
}

final class ActionButtonWidget: Widget {
    let isApp: Bool
    override var tap: WidgetTap { isApp ? .openApp : .openFinder }
    override var usesKeyPress: Bool { true }

    private let bg = CALayer.plain()
    private let iconLayer = CALayer()
    private let labelLayer = TextLayer()

    init(_ config: WidgetConfig, isApp: Bool) {
        self.isApp = isApp
        super.init(config)
        bg.backgroundColor = Theme.key.cgColor
        bg.cornerRadius = 7
        addSublayer(bg)
        iconLayer.contentsGravity = .resizeAspect
        iconLayer.contentsScale = Theme.scale
        if isApp {
            iconLayer.contents = BrandAssets.colorCGImage
        }
        bg.addSublayer(iconLayer)
        bg.addSublayer(labelLayer)
        updateLabel()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ model: BarModel, animated: Bool) {
        guard isApp else { return }
        let isOff = model.phase == .offline
        iconLayer.contents = isOff ? BrandAssets.dimmedCGImage : BrandAssets.colorCGImage
        iconLayer.opacity = isOff ? 0.45 : 1.0
    }

    private func updateLabel() {
        if isApp {
            iconLayer.isHidden = false
            labelLayer.text = config.isOn("label") ? NSAttributedString("Open App", font: Theme.label, color: Theme.primary) : nil
            preferredWidth = config.isOn("label") ? ceil(14 + 6 + (labelLayer.text?.textWidth ?? 50) + 18) : 28
        } else {
            iconLayer.isHidden = true
            let s = config.isOn("label") ? "Finder" : "Dir"
            labelLayer.text = NSAttributedString(s, font: Theme.label, color: Theme.primary)
            preferredWidth = ceil((labelLayer.text?.textWidth ?? 20) + 16)
        }
        minimumWidth = preferredWidth
    }

    override func setPressed(_ on: Bool) {
        CALayer.animate(on ? 0.08 : Theme.normal) {
            bg.backgroundColor = (on ? Theme.keyPressed : Theme.key).cgColor
        }
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        bg.frame = CGRect(x: 0, y: round(bounds.midY - 12), width: bounds.width, height: 24)
        if isApp {
            let showText = config.isOn("label")
            iconLayer.frame = CGRect(x: showText ? 8 : 7, y: 5, width: 14, height: 14)
            if showText { labelLayer.place(x: 27, midY: 12) } else { labelLayer.string = nil }
        } else {
            let w = labelLayer.text?.textWidth ?? 20
            labelLayer.place(x: round((bounds.width - w) / 2), midY: 12)
        }
    }
}

final class ClockWidget: Widget {
    private let textLayer = TextLayer()
    override init(_ config: WidgetConfig) {
        super.init(config)
        addSublayer(textLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func update(_ model: BarModel, animated: Bool) {
        tick(model, now: Date(), animated: animated)
    }

    override func tick(_ model: BarModel, now: Date, animated: Bool) {
        let str = Format.clock(now, format: config.value("format"), showDate: config.isOn("date"))
        textLayer.text = NSAttributedString(str, font: Theme.digits, color: NSColor(white: 1, alpha: 0.82))
        preferredWidth = ceil((textLayer.text?.textWidth ?? 36) + 4)
        minimumWidth = preferredWidth
        setNeedsLayout()
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        textLayer.place(x: 2, midY: bounds.midY)
    }
}

final class ClaudeCompanionWidget: Widget {
    override var tap: WidgetTap { .switchToClaude }
    override var usesKeyPress: Bool { true }

    private let pill = CALayer.plain()
    private let spark = CAShapeLayer()
    private let textLayer = TextLayer()
    private let denyButton = CALayer.plain()
    private let denyLabel = TextLayer()
    private let allowButton = CALayer.plain()
    private let allowLabel = TextLayer()
    private var denyFrame: CGRect = .zero
    private var allowFrame: CGRect = .zero
    private var compact = false
    private var lastModel: BarModel?
    private var activeBg: CGColor = Theme.surface.cgColor
    private var pendingPermissionId: String?

    override init(_ config: WidgetConfig) {
        super.init(config)
        pill.backgroundColor = Theme.surface.cgColor
        pill.borderColor = Theme.hairline.cgColor
        pill.borderWidth = 0.85
        pill.cornerRadius = 6.5
        addSublayer(pill)

        spark.path = Self.burstPath(in: CGRect(x: 0, y: 0, width: 11, height: 11))
        spark.bounds = CGRect(x: 0, y: 0, width: 11, height: 11)
        spark.fillColor = Theme.claude.cgColor
        pill.addSublayer(spark)
        pill.addSublayer(textLayer)

        denyButton.backgroundColor = Theme.key.cgColor
        denyButton.cornerRadius = 6.5
        denyButton.isHidden = true
        denyLabel.text = NSAttributedString("Deny", font: NSFont.systemFont(ofSize: 11, weight: .semibold), color: Theme.primary)
        denyButton.addSublayer(denyLabel)
        addSublayer(denyButton)

        allowButton.backgroundColor = Theme.completedBg.cgColor
        allowButton.borderColor = Theme.completed.withAlphaComponent(0.65).cgColor
        allowButton.borderWidth = 0.85
        allowButton.cornerRadius = 6.5
        allowButton.isHidden = true
        allowLabel.text = NSAttributedString("Allow", font: NSFont.systemFont(ofSize: 11, weight: .semibold), color: Theme.completed)
        allowButton.addSublayer(allowLabel)
        addSublayer(allowButton)

        hasContent = false
    }

    required init?(coder: NSCoder) { fatalError() }

    func action(atLocalPoint p: CGPoint) -> BarAction? {
        if let id = pendingPermissionId {
            if !allowButton.isHidden && allowFrame.insetBy(dx: -3, dy: -2).contains(p) {
                return .respondClaude(requestId: id, action: "allow")
            }
            if !denyButton.isHidden && denyFrame.insetBy(dx: -3, dy: -2).contains(p) {
                return .respondClaude(requestId: id, action: "deny")
            }
        }
        return .switchToClaude
    }

    private static func burstPath(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        for i in 0..<8 {
            let angle = CGFloat(i) / 8.0 * .pi * 2 + .pi / 8
            let ray = CGMutablePath()
            ray.move(to: CGPoint(x: c.x + cos(angle) * r * 0.2, y: c.y + sin(angle) * r * 0.2))
            ray.addLine(to: CGPoint(x: c.x + cos(angle) * r, y: c.y + sin(angle) * r))
            path.addPath(ray.copy(strokingWithWidth: r * 0.26, lineCap: .round, lineJoin: .round, miterLimit: 1))
        }
        path.addEllipse(in: CGRect(x: c.x - r * 0.28, y: c.y - r * 0.28, width: r * 0.56, height: r * 0.56))
        return path
    }

    override func adapt(to barWidth: CGFloat) {
        let next = barWidth <= 760
        guard next != compact else { return }
        compact = next
        if let m = lastModel { applyCompanion(m) }
    }

    override func update(_ model: BarModel, animated: Bool) {
        lastModel = model
        applyCompanion(model)
    }

    private func applyCompanion(_ model: BarModel) {
        guard let c = model.claudeCompanion else {
            hasContent = false
            pendingPermissionId = nil
            denyButton.isHidden = true
            allowButton.isHidden = true
            preferredWidth = 0
            minimumWidth = 0
            spark.removeAnimation(forKey: "claudeBreath")
            return
        }
        hasContent = true

        // Show inline Allow/Deny buttons for Claude permission/plan requests right beside Antygravity.
        // Complex multi-option AskUserQuestion requests still open Claude's full bar on tap.
        if let req = c.pendingRequest, req.kind == "permission" || req.kind == "plan" {
            pendingPermissionId = req.id
        } else {
            pendingPermissionId = nil
        }

        let accent: NSColor
        let bg: NSColor
        let border: NSColor
        switch c.phase {
        case "attention":
            accent = Theme.amber; bg = Theme.amberBg; border = Theme.amber.withAlphaComponent(0.55)
        case "waiting":
            accent = Theme.waiting; bg = Theme.waitingBg; border = Theme.waiting.withAlphaComponent(0.55)
        case "working":
            accent = Theme.claude; bg = Theme.claudeBg; border = Theme.claude.withAlphaComponent(0.45)
        case "completed":
            accent = Theme.completed; bg = Theme.completedBg; border = Theme.completed.withAlphaComponent(0.45)
        case "error":
            accent = Theme.error; bg = Theme.errorBg; border = Theme.error.withAlphaComponent(0.50)
        default:
            accent = Theme.claude.withAlphaComponent(0.85); bg = Theme.surface; border = Theme.hairline
        }

        activeBg = bg.cgColor
        pill.backgroundColor = bg.cgColor
        pill.borderColor = border.cgColor
        spark.fillColor = accent.cgColor

        let showLabel = config.isOn("label")
        let attr = NSMutableAttributedString()
        if let req = c.pendingRequest, pendingPermissionId != nil {
            let short = req.kind == "plan" ? "Plan?" : req.title
            let firstWord = short.split(separator: " ").first.map(String.init) ?? "Perm"
            let compactTitle = firstWord.hasSuffix("?") ? firstWord : firstWord + "?"
            let shown = compact ? (req.kind == "plan" ? "Plan?" : compactTitle) : short
            attr.append(NSAttributedString(shown, font: NSFont.systemFont(ofSize: 11, weight: .semibold), color: accent))
        } else if showLabel && (c.phase != "idle" || !compact) {
            if compact {
                let text = c.phase == "idle" ? "Claude" : c.label
                attr.append(NSAttributedString(text, font: NSFont.systemFont(ofSize: 11, weight: .semibold), color: c.phase == "idle" ? Theme.secondary : accent))
            } else {
                attr.append(NSAttributedString("Claude", font: NSFont.systemFont(ofSize: 11, weight: .semibold), color: Theme.primary))
                attr.append(NSAttributedString(" · \(c.label)", font: NSFont.systemFont(ofSize: 11, weight: .medium), color: c.phase == "idle" ? Theme.secondary : accent))
            }
        } else {
            attr.append(NSAttributedString("Claude", font: NSFont.systemFont(ofSize: 11, weight: .semibold), color: c.phase == "idle" ? Theme.secondary : Theme.primary))
        }
        textLayer.text = attr

        let showKeys = pendingPermissionId != nil
        denyButton.isHidden = !showKeys
        allowButton.isHidden = !showKeys

        spark.removeAnimation(forKey: "claudeBreath")
        if c.phase == "working" {
            let op = CABasicAnimation(keyPath: "opacity")
            op.fromValue = 0.55; op.toValue = 1.0
            op.duration = 2.0; op.autoreverses = true; op.repeatCount = .infinity
            op.timingFunction = Theme.easeInOut
            spark.add(op, forKey: "claudeBreath")
        }

        let pillW = ceil(8 + 11 + 5 + attr.textWidth + 9)
        let keysW: CGFloat = showKeys ? (5 + 42 + 4 + 44) : 0
        preferredWidth = pillW + keysW
        minimumWidth = ceil(8 + 11 + 5 + 36 + 9) + keysW
        setNeedsLayout()
    }

    override func setPressed(_ on: Bool) {
        CALayer.animate(on ? 0.08 : Theme.normal) {
            pill.backgroundColor = on ? Theme.keyPressed.cgColor : activeBg
        }
    }

    override func layoutSublayers() {
        super.layoutSublayers()
        let midY = bounds.midY
        let showKeys = pendingPermissionId != nil
        let keysW: CGFloat = showKeys ? (5 + 42 + 4 + 44) : 0
        let pillW = max(bounds.width - keysW, 44)
        pill.frame = CGRect(x: 0, y: round(midY - 11.5), width: pillW, height: 23)
        spark.position = CGPoint(x: 13.5, y: 11.5)
        textLayer.place(x: 24, midY: 11.5, maxWidth: max(pillW - 32, 16))

        if showKeys {
            let dx = pillW + 5
            denyFrame = CGRect(x: dx, y: round(midY - 11.5), width: 42, height: 23)
            denyButton.frame = denyFrame
            let dw = denyLabel.text?.textWidth ?? 26
            denyLabel.place(x: round((42 - dw) / 2), midY: 11.5)

            let ax = dx + 46
            allowFrame = CGRect(x: ax, y: round(midY - 11.5), width: 44, height: 23)
            allowButton.frame = allowFrame
            let aw = allowLabel.text?.textWidth ?? 28
            allowLabel.place(x: round((44 - aw) / 2), midY: 11.5)
        } else {
            denyFrame = .zero
            allowFrame = .zero
        }
    }
}

final class DividerWidget: Widget {
    private let line = CALayer.plain()
    override init(_ config: WidgetConfig) {
        super.init(config)
        line.backgroundColor = Theme.dividerLine.cgColor
        addSublayer(line)
        preferredWidth = 1
        minimumWidth = 1
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSublayers() {
        super.layoutSublayers()
        line.frame = CGRect(x: 0, y: round(bounds.midY - 8), width: 1, height: 16)
    }
}

final class SpaceWidget: Widget {
    override init(_ config: WidgetConfig) {
        super.init(config)
        switch config.value("size") {
        case "small": preferredWidth = 10
        case "large": preferredWidth = 34
        default: preferredWidth = 20
        }
        minimumWidth = preferredWidth
    }
    required init?(coder: NSCoder) { fatalError() }
}

final class FlexSpaceWidget: Widget {
    override init(_ config: WidgetConfig) {
        super.init(config)
        preferredWidth = 8
        minimumWidth = 0
    }
    required init?(coder: NSCoder) { fatalError() }
}
