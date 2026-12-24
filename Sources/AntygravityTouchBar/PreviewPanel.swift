import AppKit

final class PreviewPanel: NSPanel {
    let barView: BarView
    static let defaultBarWidth: CGFloat = Theme.compactWidth
    private(set) var currentBarWidth: CGFloat
    var onClose: (() -> Void)?

    private let card: NSView
    private let barContainer: NSView
    private let closeBtn: NSButton

    init(barWidth: CGFloat = PreviewPanel.defaultBarWidth) {
        self.currentBarWidth = barWidth
        barView = BarView(frame: NSRect(x: 0, y: 0, width: barWidth, height: Theme.height))
        let size = NSSize(width: barWidth + 32, height: Theme.height + 38)
        card = NSView(frame: NSRect(origin: .zero, size: size))
        barContainer = NSView(frame: NSRect(x: 16, y: 10, width: barWidth, height: Theme.height))
        closeBtn = NSButton(title: "×", target: nil, action: nil)
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        isMovableByWindowBackground = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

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

        closeBtn.target = self
        closeBtn.action = #selector(closeTapped)
        closeBtn.isBordered = false
        closeBtn.font = .systemFont(ofSize: 13, weight: .medium)
        closeBtn.contentTintColor = Theme.tertiary
        closeBtn.frame = NSRect(x: size.width - 28, y: size.height - 25, width: 20, height: 18)
        card.addSubview(closeBtn)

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

    func setBarWidth(_ width: CGFloat) {
        guard width != currentBarWidth else { return }
        let oldCenterX = frame.midX
        currentBarWidth = width
        let size = NSSize(width: width + 32, height: Theme.height + 38)
        var newFrame = NSRect(x: round(oldCenterX - size.width / 2), y: frame.minY, width: size.width, height: size.height)
        if let visible = (screen ?? NSScreen.main)?.visibleFrame {
            newFrame.origin.x = min(max(newFrame.origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        }
        setFrame(newFrame, display: true, animate: true)
        card.frame = NSRect(origin: .zero, size: size)
        closeBtn.frame = NSRect(x: size.width - 28, y: size.height - 25, width: 20, height: 18)
        barContainer.frame = NSRect(x: 16, y: 10, width: width, height: Theme.height)
        barView.frame = barContainer.bounds
        barView.needsLayout = true
    }

    @objc private func closeTapped() { onClose?() }
    override var canBecomeKey: Bool { false }
}
