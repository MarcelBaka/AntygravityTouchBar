import AppKit
import AgyBarCore

final class CustomizeWindow: NSWindow {
    var onChange: ((BarLayout) -> Void)?
    var onFinish: ((BarLayout?) -> Void)?
    private let editor: CustomizeView

    init(layout: BarLayout, barWidth: CGFloat) {
        editor = CustomizeView(layout: layout, barWidth: barWidth)
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 1080, height: 540),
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

final class CustomizeView: NSView {
    var onChange: ((BarLayout) -> Void)?
    var onDone: ((BarLayout) -> Void)?
    var onCancel: (() -> Void)?

    private var layoutState: BarLayout
    private let previewBar: BarView
    private var selectedId: String?
    private let inspectorStack = NSStackView()
    private let inspectorTitle = NSTextField(labelWithString: "")
    private let inspectorDesc = NSTextField(wrappingLabelWithString: "")
    private let barChipRow = NSStackView()

    init(layout: BarLayout, barWidth: CGFloat) {
        self.layoutState = layout
        self.selectedId = layout.widgets.first(where: { $0.kind == .status })?.id ?? layout.widgets.first?.id
        self.previewBar = BarView(frame: NSRect(x: 0, y: 0, width: min(barWidth, 990), height: Theme.height))
        super.init(frame: NSRect(x: 0, y: 0, width: 1080, height: 540))
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.backgroundColor = Theme.windowBackground.cgColor
        buildUI()
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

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
        let spacer = NSView()
        header.addArrangedSubview(spacer)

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

        let liveHint = NSTextField(labelWithString: "PODGLĄD NA ŻYWO (kliknij widżet poniżej, aby edytować opcje, przesuwać ◀ ▶ lub usunąć)")
        liveHint.font = .systemFont(ofSize: 10.5, weight: .medium)
        liveHint.textColor = Theme.tertiary
        liveStack.addArrangedSubview(liveHint)

        previewBar.barLayout = layoutState
        previewBar.isInteractive = false
        previewBar.render(Snapshot.sampleWorkingModel(), animated: false)
        previewBar.translatesAutoresizingMaskIntoConstraints = false
        previewBar.heightAnchor.constraint(equalToConstant: Theme.height).isActive = true
        previewBar.wantsLayer = true
        previewBar.layer?.cornerRadius = 6
        previewBar.layer?.borderColor = Theme.borderStrong.cgColor
        previewBar.layer?.borderWidth = 1
        liveStack.addArrangedSubview(previewBar)
        previewBar.widthAnchor.constraint(equalTo: liveStack.widthAnchor, constant: -32).isActive = true

        barChipRow.orientation = .horizontal
        barChipRow.spacing = 6
        liveStack.addArrangedSubview(barChipRow)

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

        let palTitle = NSTextField(labelWithString: "PALETA WIDŻETÓW (v1 — prawdziwe dane z Antigravity App)")
        palTitle.font = .systemFont(ofSize: 10, weight: .bold)
        palTitle.textColor = Theme.working
        palStack.addArrangedSubview(palTitle)

        let groups = ["Sesja (Native Hooks)", "Projekt & Akcje", "Układ & Opcjonalne"]
        for g in groups {
            let lbl = NSTextField(labelWithString: g)
            lbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
            lbl.textColor = Theme.secondary
            palStack.addArrangedSubview(lbl)
            let row = NSStackView()
            row.orientation = .horizontal
            row.spacing = 5
            for kind in WidgetKind.allCases where kind.group == g {
                let b = NSButton(title: "+ \(kind.title)", target: self, action: #selector(addWidget(_:)))
                b.identifier = NSUserInterfaceItemIdentifier(kind.rawValue)
                b.bezelStyle = .rounded
                b.controlSize = .small
                row.addArrangedSubview(b)
            }
            palStack.addArrangedSubview(row)
        }

        let disLbl = NSTextField(labelWithString: "Niedostępne w Antigravity App v1 (wymagają agy CLI statusLine)")
        disLbl.font = .systemFont(ofSize: 10.5, weight: .semibold)
        disLbl.textColor = Theme.tertiary
        palStack.addArrangedSubview(disLbl)
        let disRow = NSStackView()
        disRow.orientation = .horizontal
        disRow.spacing = 8
        for name in ["5h Limit", "Weekly Limit", "Context %", "Cost $"] {
            let b = NSButton(title: name, target: nil, action: nil)
            b.isEnabled = false
            b.bezelStyle = .rounded
            b.controlSize = .small
            disRow.addArrangedSubview(b)
        }
        palStack.addArrangedSubview(disRow)

        let note = NSTextField(labelWithString: "* Session Tokens czyta opcjonalnie nieudokumentowany schemat transcript.jsonl.")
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
        let fHint = NSTextField(labelWithString: "Zmiany widać od razu na Touch Barze · Cancel przywraca poprzedni układ")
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
        previewBar.render(Snapshot.sampleWorkingModel(), animated: false)
        onChange?(layoutState)

        for v in barChipRow.arrangedSubviews { barChipRow.removeArrangedSubview(v); v.removeFromSuperview() }
        for w in layoutState.widgets {
            let b = NSButton(title: w.kind.title, target: self, action: #selector(selectWidget(_:)))
            b.identifier = NSUserInterfaceItemIdentifier(w.id)
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.state = (w.id == selectedId) ? .on : .off
            barChipRow.addArrangedSubview(b)
        }
        rebuildInspector()
    }

    private func rebuildInspector() {
        for v in inspectorStack.arrangedSubviews { inspectorStack.removeArrangedSubview(v); v.removeFromSuperview() }
        guard let id = selectedId, let w = layoutState.widgets.first(where: { $0.id == id }) else {
            inspectorTitle.stringValue = "INSPEKTOR"
            inspectorDesc.stringValue = "Wybierz widżet z paska powyżej."
            inspectorStack.addArrangedSubview(inspectorTitle)
            inspectorStack.addArrangedSubview(inspectorDesc)
            return
        }
        inspectorTitle.stringValue = "INSPEKTOR · \(w.kind.title.uppercased())"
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

    @objc private func applyPreset(_ sender: NSButton) {
        layoutState = BarLayout.presets[sender.tag].layout
        selectedId = layoutState.widgets.first?.id
        refresh()
    }

    @objc private func addWidget(_ sender: NSButton) {
        guard let raw = sender.identifier?.rawValue, let kind = WidgetKind(rawValue: raw) else { return }
        guard layoutState.canInsert(kind) else { NSSound.beep(); return }
        let wc = WidgetConfig(kind)
        layoutState.insert(wc, at: layoutState.widgets.count)
        selectedId = wc.id
        refresh()
    }

    @objc private func selectWidget(_ sender: NSButton) {
        selectedId = sender.identifier?.rawValue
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
