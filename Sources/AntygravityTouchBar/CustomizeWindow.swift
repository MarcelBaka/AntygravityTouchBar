import AppKit
import AgyBarCore

private extension NSPasteboard.PasteboardType {
    static let widgetDrag = NSPasteboard.PasteboardType("com.antygravitytouchbar.widget-drag")
}

private struct DragPayload {
    enum Source {
        case existing(id: String)
        case palette(kind: WidgetKind)
    }
    let source: Source

    var rawValue: String {
        switch source {
        case .existing(let id): return "id:\(id)"
        case .palette(let kind): return "kind:\(kind.rawValue)"
        }
    }

    init?(rawValue: String) {
        if rawValue.hasPrefix("id:") {
            let id = String(rawValue.dropFirst(3))
            guard !id.isEmpty else { return nil }
            source = .existing(id: id)
        } else if rawValue.hasPrefix("kind:") {
            let raw = String(rawValue.dropFirst(5))
            guard let kind = WidgetKind(rawValue: raw) else { return nil }
            source = .palette(kind: kind)
        } else {
            return nil
        }
    }

    init(_ source: Source) {
        self.source = source
    }
}

final class CustomizeWindow: NSWindow {
    var onChange: ((BarLayout) -> Void)?
    var onFinish: ((BarLayout?) -> Void)?
    private let editor: CustomizeView

    init(layout: BarLayout, barWidth: CGFloat, liveModel: BarModel? = nil) {
        editor = CustomizeView(layout: layout, barWidth: barWidth, liveModel: liveModel)
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 556),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        title = "Customize Touch Bar — Antygravity touch bar app"
        titlebarAppearsTransparent = true
        appearance = NSAppearance(named: .darkAqua)
        backgroundColor = Theme.windowBackground
        isReleasedWhenClosed = false
        contentView = editor
        center()

        editor.onChange = { [weak self] l in self?.onChange?(l) }
        editor.onDone = { [weak self] l in
            self?.close()
            self?.onFinish?(l)
        }
        editor.onCancel = { [weak self] in
            self?.close()
            self?.onFinish?(nil)
        }
    }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }
}

private final class DraggableChipButton: NSButton, NSDraggingSource {
    let payload: DragPayload
    var onClick: (() -> Void)?
    private var downPoint: NSPoint?
    private var didDrag = false

    init(title: String, payload: DragPayload) {
        self.payload = payload
        super.init(frame: .zero)
        self.title = title
        bezelStyle = .rounded
        controlSize = .small
        setButtonType(.pushOnPushOff)
    }

    required init?(coder: NSCoder) { fatalError() }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        switch payload.source {
        case .existing: return .move
        case .palette: return .copy
        }
    }

    override func mouseDown(with event: NSEvent) {
        downPoint = convert(event.locationInWindow, from: nil)
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let downPoint, !didDrag else { return }
        let cur = convert(event.locationInWindow, from: nil)
        if hypot(cur.x - downPoint.x, cur.y - downPoint.y) < 4 { return }
        didDrag = true

        let pbItem = NSPasteboardItem()
        pbItem.setString(payload.rawValue, forType: .widgetDrag)
        let dragItem = NSDraggingItem(pasteboardWriter: pbItem)

        if let rep = bitmapImageRepForCachingDisplay(in: bounds) {
            cacheDisplay(in: bounds, to: rep)
            let img = NSImage(size: bounds.size)
            img.addRepresentation(rep)
            dragItem.setDraggingFrame(bounds, contents: img)
        } else {
            dragItem.setDraggingFrame(bounds, contents: nil)
        }
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        defer { downPoint = nil; didDrag = false }
        if !didDrag { onClick?() }
    }
}

private final class DropChipStripView: NSView {
    var onDropPayload: ((DragPayload, Int) -> Void)?
    let stack = NSStackView()
    private let indicator = NSView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        registerForDraggedTypes([.widgetDrag])

        stack.orientation = .horizontal
        stack.spacing = 6
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 26),
        ])

        indicator.wantsLayer = true
        indicator.layer?.backgroundColor = Theme.working.cgColor
        indicator.layer?.cornerRadius = 1
        indicator.isHidden = true
        addSubview(indicator)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func insertionIndex(at point: NSPoint) -> (index: Int, x: CGFloat) {
        let views = stack.arrangedSubviews
        guard !views.isEmpty else { return (0, 0) }
        for (i, v) in views.enumerated() {
            let f = v.convert(v.bounds, to: self)
            if point.x < f.midX {
                return (i, max(f.minX - 3, 0))
            }
        }
        let last = views[views.count - 1].convert(views[views.count - 1].bounds, to: self)
        return (views.count, last.maxX + 3)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        return updateIndicator(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        return updateIndicator(sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        indicator.isHidden = true
    }

    private func updateIndicator(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let raw = sender.draggingPasteboard.string(forType: .widgetDrag),
              let payload = DragPayload(rawValue: raw) else {
            indicator.isHidden = true
            return []
        }
        let p = convert(sender.draggingLocation, from: nil)
        let (_, x) = insertionIndex(at: p)
        indicator.frame = NSRect(x: x - 1, y: 2, width: 2, height: max(bounds.height - 4, 18))
        indicator.isHidden = false
        switch payload.source {
        case .existing: return .move
        case .palette: return .copy
        }
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        indicator.isHidden = true
        guard let raw = sender.draggingPasteboard.string(forType: .widgetDrag),
              let payload = DragPayload(rawValue: raw) else { return false }
        let p = convert(sender.draggingLocation, from: nil)
        let (idx, _) = insertionIndex(at: p)
        onDropPayload?(payload, idx)
        return true
    }
}

final class CustomizeView: NSView {
    var onChange: ((BarLayout) -> Void)?
    var onDone: ((BarLayout) -> Void)?
    var onCancel: (() -> Void)?

    private enum PreviewSample {
        case live, working, waiting, completed, error

        var title: String {
            switch self {
            case .live: return "Live"
            case .working: return "Working"
            case .waiting: return "Waiting"
            case .completed: return "Done"
            case .error: return "Error"
            }
        }
    }

    private var layoutState: BarLayout
    private let liveModel: BarModel?
    private let previewSamples: [PreviewSample]
    private var selectedSample: PreviewSample
    private let previewBar: BarView
    private var selectedId: String?
    private let inspectorStack = NSStackView()
    private let inspectorTitle = NSTextField(labelWithString: "")
    private let inspectorDesc = NSTextField(wrappingLabelWithString: "")
    private let dropStrip = DropChipStripView()

    init(layout: BarLayout, barWidth: CGFloat, liveModel: BarModel? = nil) {
        self.layoutState = layout
        self.liveModel = liveModel
        self.previewSamples = liveModel != nil ? [.live, .working, .waiting, .completed, .error] : [.working, .waiting, .completed, .error]
        self.selectedSample = liveModel != nil ? .live : .working
        self.selectedId = layout.widgets.first(where: { $0.kind == .status })?.id ?? layout.widgets.first?.id
        self.previewBar = BarView(frame: NSRect(x: 0, y: 0, width: min(barWidth, 990), height: Theme.height))
        super.init(frame: NSRect(x: 0, y: 0, width: 1080, height: 556))
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.backgroundColor = Theme.windowBackground.cgColor
        buildUI()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func currentPreviewModel() -> BarModel {
        let now = Date()
        switch selectedSample {
        case .live:
            return liveModel ?? Snapshot.sampleWorkingModel(now: now)
        case .working:
            return Snapshot.sampleWorkingModel(now: now)
        case .waiting:
            let proj = ProjectModel(name: "antygravity-tb", path: NSHomeDirectory(), branch: "main", changedFiles: 3)
            return BarModel(phase: .waiting, message: "2 options · ask_question", phaseSince: now.addingTimeInterval(-12), turnStartedAt: now.addingTimeInterval(-12), project: proj, source: .live, topic: "Auth refactor")
        case .completed:
            let proj = ProjectModel(name: "antygravity-tb", path: NSHomeDirectory(), branch: "main", changedFiles: 3)
            return BarModel(phase: .completed, lastTurnDuration: 84, project: proj, source: .live, topic: "Fix tests")
        case .error:
            let proj = ProjectModel(name: "antygravity-tb", path: NSHomeDirectory(), branch: "main", changedFiles: 3)
            return BarModel(phase: .error, message: "Max invocations", project: proj, source: .live, topic: "Build script")
        }
    }

    private func buildUI() {
        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 16
        root.edgeInsets = NSEdgeInsets(top: 38, left: 24, bottom: 20, right: 24)
        root.translatesAutoresizingMaskIntoConstraints = false
        addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: leadingAnchor),
            root.trailingAnchor.constraint(equalTo: trailingAnchor),
            root.topAnchor.constraint(equalTo: topAnchor),
            root.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        // Header + presets
        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .centerY
        let titleLbl = NSTextField(labelWithString: "Customize Touch Bar — Antygravity touch bar app")
        titleLbl.font = .systemFont(ofSize: 13.5, weight: .semibold)
        titleLbl.textColor = Theme.primary
        header.addArrangedSubview(titleLbl)
        header.addArrangedSubview(NSView())

        for (i, preset) in BarLayout.presets.enumerated() {
            let b = NSButton(title: preset.name, target: self, action: #selector(applyPreset(_:)))
            b.tag = i
            b.bezelStyle = .rounded
            if #available(macOS 11.0, *) { b.controlSize = .regular }
            header.addArrangedSubview(b)
        }
        root.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -48).isActive = true

        // Live preview box
        let liveBox = makeCard()
        let liveStack = NSStackView()
        liveStack.orientation = .vertical
        liveStack.alignment = .leading
        liveStack.spacing = 10
        liveStack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        liveStack.translatesAutoresizingMaskIntoConstraints = false
        liveBox.addSubview(liveStack)
        NSLayoutConstraint.activate([
            liveStack.leadingAnchor.constraint(equalTo: liveBox.leadingAnchor),
            liveStack.trailingAnchor.constraint(equalTo: liveBox.trailingAnchor),
            liveStack.topAnchor.constraint(equalTo: liveBox.topAnchor),
            liveStack.bottomAnchor.constraint(equalTo: liveBox.bottomAnchor),
        ])

        let previewTopRow = NSStackView()
        previewTopRow.orientation = .horizontal
        previewTopRow.alignment = .centerY
        let liveHint = NSTextField(labelWithString: "LIVE PREVIEW — drag widgets to reorder or drag from the palette below (or click to inspect)")
        liveHint.font = .systemFont(ofSize: 10.5, weight: .medium)
        liveHint.textColor = Theme.tertiary
        previewTopRow.addArrangedSubview(liveHint)
        previewTopRow.addArrangedSubview(NSView())

        let sampleSeg = NSSegmentedControl(
            labels: previewSamples.map(\.title),
            trackingMode: .selectOne,
            target: self,
            action: #selector(sampleChanged(_:))
        )
        sampleSeg.controlSize = .small
        sampleSeg.selectedSegment = previewSamples.firstIndex(of: selectedSample) ?? 0
        previewTopRow.addArrangedSubview(sampleSeg)
        liveStack.addArrangedSubview(previewTopRow)
        previewTopRow.widthAnchor.constraint(equalTo: liveStack.widthAnchor, constant: -32).isActive = true

        previewBar.barLayout = layoutState
        previewBar.isInteractive = false
        previewBar.render(currentPreviewModel(), animated: false)
        previewBar.translatesAutoresizingMaskIntoConstraints = false
        previewBar.heightAnchor.constraint(equalToConstant: Theme.height).isActive = true
        previewBar.wantsLayer = true
        previewBar.layer?.cornerRadius = 6
        previewBar.layer?.borderColor = Theme.borderStrong.cgColor
        previewBar.layer?.borderWidth = 1
        liveStack.addArrangedSubview(previewBar)
        previewBar.widthAnchor.constraint(equalTo: liveStack.widthAnchor, constant: -32).isActive = true

        dropStrip.translatesAutoresizingMaskIntoConstraints = false
        dropStrip.onDropPayload = { [weak self] payload, idx in self?.handleDrop(payload, at: idx) }
        liveStack.addArrangedSubview(dropStrip)
        dropStrip.widthAnchor.constraint(equalTo: liveStack.widthAnchor, constant: -32).isActive = true

        root.addArrangedSubview(liveBox)
        liveBox.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -48).isActive = true

        // Split body: palette + inspector
        let body = NSStackView()
        body.orientation = .horizontal
        body.alignment = .top
        body.spacing = 16

        let paletteCard = makeCard()
        let palStack = NSStackView()
        palStack.orientation = .vertical
        palStack.alignment = .leading
        palStack.spacing = 10
        palStack.edgeInsets = NSEdgeInsets(top: 16, left: 14, bottom: 16, right: 14)
        palStack.translatesAutoresizingMaskIntoConstraints = false
        paletteCard.addSubview(palStack)
        NSLayoutConstraint.activate([
            palStack.leadingAnchor.constraint(equalTo: paletteCard.leadingAnchor),
            palStack.trailingAnchor.constraint(equalTo: paletteCard.trailingAnchor),
            palStack.topAnchor.constraint(equalTo: paletteCard.topAnchor),
            palStack.bottomAnchor.constraint(equalTo: paletteCard.bottomAnchor),
        ])

        let palTitle = NSTextField(labelWithString: "WIDGET PALETTE (v1 — real data from Antigravity App)")
        palTitle.font = .systemFont(ofSize: 10, weight: .bold)
        palTitle.textColor = Theme.working
        palStack.addArrangedSubview(palTitle)

        let groups = ["Session (Native Hooks)", "Project & Actions", "Layout & Optional"]
        for g in groups {
            let lbl = NSTextField(labelWithString: g)
            lbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
            lbl.textColor = Theme.secondary
            palStack.addArrangedSubview(lbl)
            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 5
            for kind in WidgetKind.allCases where kind.group == g {
                let chip = DraggableChipButton(title: "+ \(kind.title)", payload: DragPayload(.palette(kind: kind)))
                chip.setButtonType(.momentaryPushIn)
                chip.onClick = { [weak self] in self?.addWidget(kind: kind) }
                row.addArrangedSubview(chip)
            }
            palStack.addArrangedSubview(row)
        }

        let disLbl = NSTextField(labelWithString: "Unavailable in Antigravity App v1 (require agy CLI statusLine)")
        disLbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
        disLbl.textColor = Theme.tertiary
        palStack.addArrangedSubview(disLbl)
        let disRow = NSStackView()
        disRow.orientation = .horizontal
        disRow.spacing = 6
        for name in ["5h Limit", "Weekly Limit", "Context %", "Cost $"] {
            let b = NSButton(title: name, target: nil, action: nil)
            b.isEnabled = false
            b.bezelStyle = .rounded
            b.controlSize = .small
            disRow.addArrangedSubview(b)
        }
        palStack.addArrangedSubview(disRow)

        let note = NSTextField(labelWithString: "* Session Tokens optionally reads the undocumented transcript.jsonl schema.")
        note.font = .systemFont(ofSize: 9.5)
        note.textColor = Theme.tertiary
        palStack.addArrangedSubview(note)
        body.addArrangedSubview(paletteCard)

        let inspCard = makeCard()
        inspCard.widthAnchor.constraint(equalToConstant: 265).isActive = true
        inspectorStack.orientation = .vertical
        inspectorStack.alignment = .leading
        inspectorStack.spacing = 10
        inspectorStack.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 16, right: 18)
        inspectorStack.translatesAutoresizingMaskIntoConstraints = false
        inspCard.addSubview(inspectorStack)
        NSLayoutConstraint.activate([
            inspectorStack.leadingAnchor.constraint(equalTo: inspCard.leadingAnchor),
            inspectorStack.trailingAnchor.constraint(equalTo: inspCard.trailingAnchor),
            inspectorStack.topAnchor.constraint(equalTo: inspCard.topAnchor),
            inspectorStack.bottomAnchor.constraint(equalTo: inspCard.bottomAnchor),
        ])
        inspectorTitle.font = .systemFont(ofSize: 10, weight: .bold)
        inspectorTitle.textColor = Theme.working
        inspectorDesc.font = .systemFont(ofSize: 11)
        inspectorDesc.textColor = Theme.secondary
        body.addArrangedSubview(inspCard)

        root.addArrangedSubview(body)
        body.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -48).isActive = true

        let footer = NSStackView()
        footer.orientation = .horizontal
        footer.alignment = .centerY
        let fHint = NSTextField(labelWithString: "Changes update the Touch Bar immediately · Cancel restores your previous layout")
        fHint.font = .systemFont(ofSize: 11)
        fHint.textColor = Theme.tertiary
        footer.addArrangedSubview(fHint)
        footer.addArrangedSubview(NSView())
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelTapped))
        cancel.bezelStyle = .rounded
        let done = NSButton(title: "Done", target: self, action: #selector(doneTapped))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        footer.addArrangedSubview(cancel)
        footer.addArrangedSubview(done)
        root.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -48).isActive = true
    }

    private func makeCard() -> NSView {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = Theme.elevated.cgColor
        v.layer?.borderColor = Theme.hairline.cgColor
        v.layer?.borderWidth = 1
        v.layer?.cornerRadius = 10
        return v
    }

    private func refresh() {
        previewBar.barLayout = layoutState
        previewBar.render(currentPreviewModel(), animated: false)
        onChange?(layoutState)

        for v in dropStrip.stack.arrangedSubviews {
            dropStrip.stack.removeArrangedSubview(v)
            v.removeFromSuperview()
        }
        for w in layoutState.widgets {
            let chip = DraggableChipButton(title: w.kind.title, payload: DragPayload(.existing(id: w.id)))
            chip.state = (w.id == selectedId) ? .on : .off
            chip.onClick = { [weak self] in
                self?.selectedId = w.id
                self?.refresh()
            }
            dropStrip.stack.addArrangedSubview(chip)
        }
        rebuildInspector()
    }

    private func handleDrop(_ payload: DragPayload, at rawIndex: Int) {
        switch payload.source {
        case .existing(let id):
            guard let from = layoutState.widgets.firstIndex(where: { $0.id == id }) else { return }
            let moved = layoutState.widgets.remove(at: from)
            let adjusted = from < rawIndex ? rawIndex - 1 : rawIndex
            let target = min(max(adjusted, 0), layoutState.widgets.count)
            layoutState.widgets.insert(moved, at: target)
            selectedId = moved.id
            refresh()
        case .palette(let kind):
            guard layoutState.canInsert(kind) else { NSSound.beep(); return }
            let wc = WidgetConfig(kind)
            layoutState.insert(wc, at: rawIndex)
            selectedId = wc.id
            refresh()
        }
    }

    private func addWidget(kind: WidgetKind) {
        guard layoutState.canInsert(kind) else { NSSound.beep(); return }
        let wc = WidgetConfig(kind)
        layoutState.insert(wc, at: layoutState.widgets.count)
        selectedId = wc.id
        refresh()
    }

    private func rebuildInspector() {
        for v in inspectorStack.arrangedSubviews { inspectorStack.removeArrangedSubview(v); v.removeFromSuperview() }
        guard let id = selectedId, let w = layoutState.widgets.first(where: { $0.id == id }) else {
            inspectorTitle.stringValue = "INSPECTOR"
            inspectorDesc.stringValue = "Select a widget from the bar above."
            inspectorStack.addArrangedSubview(inspectorTitle)
            inspectorStack.addArrangedSubview(inspectorDesc)
            return
        }
        inspectorTitle.stringValue = "INSPECTOR · \(w.kind.title.uppercased())"
        inspectorDesc.stringValue = w.kind.summary
        inspectorStack.addArrangedSubview(inspectorTitle)
        inspectorStack.addArrangedSubview(inspectorDesc)

        for opt in w.kind.options {
            if opt.isToggle {
                let sw = NSButton(checkboxWithTitle: opt.title, target: self, action: #selector(toggleOption(_:)))
                sw.identifier = NSUserInterfaceItemIdentifier(opt.key)
                sw.state = w.isOn(opt.key) ? .on : .off
                inspectorStack.addArrangedSubview(sw)
            } else {
                let lbl = NSTextField(labelWithString: opt.title)
                lbl.font = .systemFont(ofSize: 10.5, weight: .medium)
                lbl.textColor = Theme.secondary
                inspectorStack.addArrangedSubview(lbl)
                let pop = NSPopUpButton()
                pop.identifier = NSUserInterfaceItemIdentifier(opt.key)
                pop.target = self
                pop.action = #selector(changeOption(_:))
                for ch in opt.choices { pop.addItem(withTitle: ch.title) }
                if let idx = opt.choices.firstIndex(where: { $0.value == w.value(opt.key) }) { pop.selectItem(at: idx) }
                inspectorStack.addArrangedSubview(pop)
            }
        }

        let nav = NSStackView()
        nav.orientation = .horizontal
        nav.spacing = 6
        let left = NSButton(title: "◀", target: self, action: #selector(moveSelectedLeft))
        let right = NSButton(title: "▶", target: self, action: #selector(moveSelectedRight))
        let del = NSButton(title: "Remove", target: self, action: #selector(removeSelected))
        if #available(macOS 11.0, *), let trash = BrandAssets.symbol(named: "trash", pointSize: 11) {
            del.image = trash
        }
        nav.addArrangedSubview(left)
        nav.addArrangedSubview(right)
        nav.addArrangedSubview(del)
        inspectorStack.addArrangedSubview(nav)
    }

    @objc private func sampleChanged(_ sender: NSSegmentedControl) {
        let idx = sender.selectedSegment
        guard previewSamples.indices.contains(idx) else { return }
        selectedSample = previewSamples[idx]
        previewBar.render(currentPreviewModel(), animated: false)
    }

    @objc private func applyPreset(_ sender: NSButton) {
        layoutState = BarLayout.presets[sender.tag].layout
        selectedId = layoutState.widgets.first?.id
        refresh()
    }

    @objc private func toggleOption(_ sender: NSButton) {
        guard let id = selectedId, let key = sender.identifier?.rawValue,
              let w = layoutState.widgets.first(where: { $0.id == id }) else { return }
        layoutState.update(w.setting(key, to: sender.state == .on ? "on" : "off"))
        refresh()
    }

    @objc private func changeOption(_ sender: NSPopUpButton) {
        guard let id = selectedId, let key = sender.identifier?.rawValue,
              let w = layoutState.widgets.first(where: { $0.id == id }),
              let opt = w.kind.options.first(where: { $0.key == key }) else { return }
        let idx = sender.indexOfSelectedItem
        if opt.choices.indices.contains(idx) {
            layoutState.update(w.setting(key, to: opt.choices[idx].value))
            refresh()
        }
    }

    @objc private func moveSelectedLeft() { moveSelected(by: -1) }
    @objc private func moveSelectedRight() { moveSelected(by: 1) }

    private func moveSelected(by delta: Int) {
        guard let id = selectedId, let i = layoutState.widgets.firstIndex(where: { $0.id == id }) else { return }
        let j = i + delta
        guard layoutState.widgets.indices.contains(j) else { return }
        layoutState.widgets.swapAt(i, j)
        refresh()
    }

    @objc private func removeSelected() {
        guard let id = selectedId else { return }
        layoutState.remove(id: id)
        selectedId = layoutState.widgets.first?.id
        refresh()
    }

    @objc private func cancelTapped() { onCancel?() }
    @objc private func doneTapped() { onDone?(layoutState) }
}
