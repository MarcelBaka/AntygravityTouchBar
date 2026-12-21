import AppKit

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--snapshot") {
    let dir = args.count > i + 1 ? args[i + 1] : FileManager.default.currentDirectoryPath
    Snapshot.renderAll(to: URL(fileURLWithPath: dir))
    exit(0)
}
if let i = args.firstIndex(of: "--snapshot-customizer") {
    let path = args.count > i + 1 ? args[i + 1] : "customizer.png"
    Snapshot.renderCustomizer(to: URL(fileURLWithPath: path))
    exit(0)
}
if let i = args.firstIndex(of: "--iconset"), args.count > i + 1 {
    let logo = args.count > i + 2 ? args[i + 2] : nil
    BrandAssets.renderIconSet(to: URL(fileURLWithPath: args[i + 1]), logoPath: logo)
    exit(0)
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
