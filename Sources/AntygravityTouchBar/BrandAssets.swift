import AppKit

enum BrandAssets {
    static let colorImage: NSImage? = loadLogo()
    static let colorCGImage: CGImage? = colorImage?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    static let dimmedCGImage: CGImage? = makeGrayscale(from: colorCGImage)

    private static func loadLogo() -> NSImage? {
        if let url = Bundle.main.url(forResource: "BrandLogo", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        // Development / SwiftPM fallback relative to executable or cwd
        let cwdURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/BrandLogo.png")
        if let img = NSImage(contentsOf: cwdURL) {
            return img
        }
        let exeDir = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent()
        if let exeDir {
            let candidates = [
                exeDir.appendingPathComponent("../Resources/BrandLogo.png"),
                exeDir.appendingPathComponent("../../../Resources/BrandLogo.png"),
            ]
            for c in candidates {
                if let img = NSImage(contentsOf: c.standardizedFileURL) { return img }
            }
        }
        return nil
    }

    private static func makeGrayscale(from cg: CGImage?) -> CGImage? {
        guard let cg else { return nil }
        let w = cg.width, h = cg.height
        guard let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setBlendMode(.color)
        ctx.setFillColor(NSColor(white: 0.72, alpha: 1).cgColor)
        ctx.clip(to: CGRect(x: 0, y: 0, width: w, height: h), mask: cg)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    static func menuBarImage(size: CGFloat = 17) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size))
        img.lockFocus()
        if let src = colorImage {
            src.draw(in: NSRect(x: 0, y: 0, width: size, height: size), from: .zero, operation: .sourceOver, fraction: 1)
        } else {
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: 3, y: 3, width: size - 6, height: size - 6)).fill()
        }
        img.unlockFocus()
        img.isTemplate = false
        return img
    }

    static func symbol(named name: String, pointSize: CGFloat = 12, weight: NSFont.Weight = .medium, color: NSColor = Theme.secondary) -> NSImage? {
        if #available(macOS 11.0, *),
           let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            let img = base.withSymbolConfiguration(cfg) ?? base
            img.isTemplate = true
            return img
        }
        return nil
    }

    static func renderImage(size: CGSize, scale: CGFloat = 2, draw: (CGContext, CGRect) -> Void) -> CGImage? {
        let w = Int(size.width * scale), h = Int(size.height * scale)
        guard w > 0, h > 0,
              let ctx = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        draw(ctx, CGRect(origin: .zero, size: size))
        return ctx.makeImage()
    }

    static func renderIconSet(to dir: URL, logoPath: String? = nil) {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let sourceImage: CGImage? = logoPath
            .flatMap { NSImage(contentsOfFile: $0) }
            .flatMap { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) } ?? colorCGImage

        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let px = CGFloat(base * scale)
                guard let cg = renderImage(size: CGSize(width: px, height: px), scale: 1, draw: { ctx, rect in
                    let tile = rect.insetBy(dx: px * 0.08, dy: px * 0.08)
                    let radius = tile.width * 0.225
                    let path = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)
                    ctx.saveGState()
                    ctx.addPath(path)
                    ctx.clip()
                    let colors = [
                        NSColor(srgbRed: 0.055, green: 0.090, blue: 0.140, alpha: 1).cgColor,
                        NSColor(srgbRed: 0.020, green: 0.024, blue: 0.032, alpha: 1).cgColor,
                    ] as CFArray
                    if let grad = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1]) {
                        ctx.drawLinearGradient(grad, start: CGPoint(x: tile.minX, y: tile.maxY), end: CGPoint(x: tile.maxX, y: tile.minY), options: [])
                    }
                    if let sourceImage {
                        let logoRect = tile.insetBy(dx: tile.width * 0.19, dy: tile.height * 0.19)
                        ctx.interpolationQuality = .high
                        ctx.draw(sourceImage, in: logoRect)
                    }
                    ctx.restoreGState()
                    ctx.addPath(path)
                    ctx.setStrokeColor(NSColor(srgbRed: 0.40, green: 0.55, blue: 0.95, alpha: 0.35).cgColor)
                    ctx.setLineWidth(max(px * 0.006, 1))
                    ctx.strokePath()
                }) else { continue }
                let filename = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                let rep = NSBitmapImageRep(cgImage: cg)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(filename))
            }
        }
    }
}
