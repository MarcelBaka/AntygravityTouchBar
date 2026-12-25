import AppKit
import AgyBarCore

enum Theme {
    static let height: CGFloat = 30
    static let fullWidth: CGFloat = 1000
    static let compactWidth: CGFloat = 750
    static let companionCompactWidth: CGFloat = 692
    static let trayWidth: CGFloat = 38
    static let scale: CGFloat = 2

    // Palette: "Orbital Slate" tuned for real MacBook Pro OLED Touch Bar contrast
    static let barBackground = NSColor.black
    static let windowBackground = NSColor(srgbRed: 0.086, green: 0.094, blue: 0.114, alpha: 1) // #16181D
    static let elevated = NSColor(srgbRed: 0.094, green: 0.110, blue: 0.133, alpha: 1)         // #181C22
    static let surface = NSColor(white: 1, alpha: 0.105)
    static let key = NSColor(white: 1, alpha: 0.20)
    static let keyPressed = NSColor(white: 1, alpha: 0.32)
    static let pressed = NSColor(white: 1, alpha: 0.17)
    static let hairline = NSColor(white: 1, alpha: 0.19)
    static let dividerLine = NSColor(white: 1, alpha: 0.28)
    static let borderStrong = NSColor(srgbRed: 0.175, green: 0.196, blue: 0.235, alpha: 1)

    static let primary = NSColor(white: 1, alpha: 0.94)
    static let secondary = NSColor(white: 1, alpha: 0.68)
    static let tertiary = NSColor(white: 1, alpha: 0.44)

    static let working = NSColor(srgbRed: 0.176, green: 0.855, blue: 0.769, alpha: 1)          // #2DDAC4
    static let workingBg = NSColor(srgbRed: 0.176, green: 0.855, blue: 0.769, alpha: 0.16)
    static let waiting = NSColor(srgbRed: 0.376, green: 0.647, blue: 0.980, alpha: 1)          // #60A5FA
    static let waitingBg = NSColor(srgbRed: 0.376, green: 0.647, blue: 0.980, alpha: 0.18)
    static let completed = NSColor(srgbRed: 0.204, green: 0.827, blue: 0.600, alpha: 1)        // #34D399
    static let completedBg = NSColor(srgbRed: 0.204, green: 0.827, blue: 0.600, alpha: 0.16)
    static let error = NSColor(srgbRed: 1.000, green: 0.420, blue: 0.420, alpha: 1)            // #FF6B6B
    static let errorBg = NSColor(srgbRed: 1.000, green: 0.420, blue: 0.420, alpha: 0.16)
    static let amber = NSColor(srgbRed: 1.000, green: 0.702, blue: 0.251, alpha: 1)            // #FFB340
    static let amberBg = NSColor(srgbRed: 1.000, green: 0.702, blue: 0.251, alpha: 0.18)
    static let claude = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)           // #D97757
    static let claudeBg = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 0.16)
    static let canceled = NSColor(srgbRed: 0.580, green: 0.639, blue: 0.722, alpha: 1)         // #94A3B8
    static let idle = NSColor(srgbRed: 0.796, green: 0.835, blue: 0.882, alpha: 1)             // #CBD5E1
    static let offline = NSColor(srgbRed: 0.322, green: 0.322, blue: 0.357, alpha: 1)          // #52525B

    // Typography: native SF Pro tuned for physical 30pt Touch Bar OLED legibility
    static let status = NSFont.systemFont(ofSize: 14, weight: .medium)
    static let statusDetail = NSFont.systemFont(ofSize: 13, weight: .regular)
    static let label = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
    static let topic = NSFont.systemFont(ofSize: 13, weight: .medium)
    static let small = NSFont.systemFont(ofSize: 11.5, weight: .regular)
    static let digits = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
    static let cardTitle = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let cardMeta = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    static let tag = NSFont.systemFont(ofSize: 8.5, weight: .bold)

    // Motion curves (1:1 with Figma Motion Spec)
    static let easeOut = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
    static let easeInOut = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.25, 1)
    static let quick: CFTimeInterval = 0.18
    static let normal: CFTimeInterval = 0.32
    static let slow: CFTimeInterval = 0.60

    static func accent(for phase: Phase) -> NSColor {
        switch phase {
        case .working: return working
        case .waiting: return waiting
        case .completed: return completed
        case .canceled: return canceled
        case .error: return error
        case .idle: return idle
        case .offline: return offline
        }
    }

    static func softBg(for phase: Phase) -> NSColor {
        switch phase {
        case .working: return workingBg
        case .waiting: return waitingBg
        case .completed: return completedBg
        case .error: return errorBg
        default: return surface
        }
    }
}

extension NSAttributedString {
    convenience init(_ string: String, font: NSFont, color: NSColor, kern: CGFloat = 0) {
        var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if kern != 0 { attrs[.kern] = kern }
        self.init(string: string, attributes: attrs)
    }

    var textWidth: CGFloat {
        ceil(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(self), nil, nil, nil))
    }
}

final class TextLayer: CATextLayer {
    override init() {
        super.init()
        contentsScale = Theme.scale
        truncationMode = .end
        isWrapped = false
        alignmentMode = .left
        actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
    }

    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    var text: NSAttributedString? {
        didSet { string = text }
    }

    private func fitted(to maxWidth: CGFloat) -> NSAttributedString? {
        guard let text, text.textWidth > maxWidth else { return text }
        guard maxWidth > 0, text.length > 0 else { return nil }
        let lastIdx = max(text.length - 1, 0)
        let font = (text.attribute(.font, at: lastIdx, effectiveRange: nil) as? NSFont) ?? Theme.status
        let color = (text.attribute(.foregroundColor, at: lastIdx, effectiveRange: nil) as? NSColor) ?? Theme.primary
        let ellipsis = NSAttributedString("…", font: font, color: color)
        let chars = Array(text.string)
        // Binary search on Character (extended grapheme cluster) boundaries so emoji/accents never split.
        var lo = 0
        var hi = chars.count
        var best: NSAttributedString?
        while lo <= hi {
            let mid = (lo + hi) / 2
            var prefix = String(chars[0..<mid])
            while prefix.hasSuffix(" ") { prefix.removeLast() }
            let utf16Len = (prefix as NSString).length
            let candidate = NSMutableAttributedString(attributedString: text.attributedSubstring(from: NSRange(location: 0, length: utf16Len)))
            candidate.append(ellipsis)
            if candidate.textWidth <= maxWidth {
                best = prefix.isEmpty ? nil : candidate
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return best
    }

    func place(x: CGFloat, midY: CGFloat, maxWidth: CGFloat? = nil) {
        guard let text, text.length > 0 else {
            string = nil
            frame = CGRect(x: x, y: midY, width: 0, height: 0)
            return
        }
        let drawn = maxWidth.map { fitted(to: $0) } ?? text
        guard let drawn, drawn.length > 0 else {
            string = nil
            frame = CGRect(x: x, y: midY, width: 0, height: 0)
            return
        }
        string = drawn
        let font = (drawn.attribute(.font, at: 0, effectiveRange: nil) as? NSFont) ?? Theme.status
        let lineHeight = ceil(font.ascender - font.descender + font.leading)
        let w = maxWidth.map { min(drawn.textWidth, $0) } ?? drawn.textWidth
        let capCenter = -font.descender + font.capHeight / 2
        frame = CGRect(x: round(x * 2) / 2, y: round((midY - capCenter) * 2) / 2, width: ceil(w), height: lineHeight)
    }
}

extension CALayer {
    static func plain() -> CALayer {
        let l = CALayer()
        l.contentsScale = Theme.scale
        return l
    }

    static func still(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    static func animate(_ duration: CFTimeInterval, _ timing: CAMediaTimingFunction = Theme.easeOut, _ body: () -> Void, completion: (() -> Void)? = nil) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(timing)
        CATransaction.setCompletionBlock(completion)
        body()
        CATransaction.commit()
    }
}

enum Format {
    static func elapsed(_ t: TimeInterval) -> String {
        let total = Int(max(t, 0))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%dh %02dm", h, m) }
        if m > 0 { return String(format: "%dm %02ds", m, s) }
        return "\(s)s"
    }

    static func duration(_ t: TimeInterval) -> String {
        let total = Int(max(t, 0))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        if m > 0 { return m < 10 ? "\(m)m \(s)s" : "\(m)m" }
        return "\(s)s"
    }

    private static var clockFormatters: [String: DateFormatter] = [:]

    static func clock(_ date: Date, format: String, showDate: Bool) -> String {
        let key = "\(format)|\(showDate)|\(Locale.current.identifier)"
        let f: DateFormatter
        if let cached = clockFormatters[key] {
            f = cached
        } else {
            let nf = DateFormatter()
            if showDate {
                nf.setLocalizedDateFormatFromTemplate(format == "12h" ? "EEE h:mm a" : (format == "24h" ? "EEE HH:mm" : "EEE j:mm"))
            } else {
                switch format {
                case "24h": nf.dateFormat = "HH:mm"
                case "12h": nf.dateFormat = "h:mm a"
                default:
                    nf.dateStyle = .none
                    nf.timeStyle = .short
                }
            }
            clockFormatters[key] = nf
            f = nf
        }
        return f.string(from: date)
    }

    static func compactTokens(_ n: Int) -> String {
        if n >= 1000 {
            let k = Double(n) / 1000.0
            return k >= 100 ? String(format: "%.0fk", k) : String(format: "%.1fk", k)
        }
        return "\(n)"
    }
}
