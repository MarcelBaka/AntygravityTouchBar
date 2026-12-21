import AppKit

final class PreviewPanel: NSPanel {
    let barView: BarView
    static let barWidth: CGFloat = Theme.compactWidth
    var onClose: (() -> Void)?

    init() {
        barView = BarView(frame: NSRect(x: 0, y: 0, width: Self.barWidth, height: Theme.height))
        let size = NSSize(width: Self.barWidth + 32, height: Theme.height + 38)
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        isMovableByWindowBackground = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

        let card = NSView(frame: NSRect(origin: .zero, size: size))
        card.wantsLayer = true
        card.layer?.backgroundColor = Theme.windowBackground.cgColor
        card.layer?.cornerRadius = 12
        card.layer?.borderWidth = 1
        card.layer?.borderColor = Theme.borderStrong.cgColor

        let headerLogo = NSImageView(frame: NSRect(x: 16, y: size.height - 22, width: 13, height: 13))
        headerLogo.image = BrandAssets.colorImage
        card.addSubview(headerLogo)

        let title = NSTextField(labelWithString: "Antygravity touch bar app · Preview (1:1)")
        title.font = .systemFont(ofSize: 10.5, weight: .medium)
        title.textColor = Theme.secondary
        title.frame = NSRect(x: 34, y: size.height - 23, width: 320, height: 15)
        card.addSubview(title)

        let closeBtn = NSButton(title: "×", target: self, action: #selector(closeTapped))
        closeBtn.isBordered = false
        closeBtn.font = .systemFont(ofSize: 13, weight: .medium)
        closeBtn.contentTintColor = Theme.tertiary
        closeBtn.frame = NSRect(x: size.width - 28, y: size.height - 25, width: 20, height: 18)
        card.addSubview(closeBtn)

        let barContainer = NSView(frame: NSRect(x: 16, y: 10, width: Self.barWidth, height: Theme.height))
        barContainer.wantsLayer = true
        barContainer.layer?.cornerRadius = 6
        barContainer.layer?.borderWidth = 0.75
        barContainer.layer?.borderColor = Theme.hairline.cgColor
        barContainer.layer?.masksToBounds = true
        barView.frame = barContainer.bounds
        barContainer.addSubview(barView)
        card.addSubview(barContainer)

        contentView = card
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.minY + 24))
        }
        setFrameAutosaveName("AntygravityTouchBarPreview")
    }

    @objc private func closeTapped() { onClose?() }
    override var canBecomeKey: Bool { false }
}
