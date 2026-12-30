import AppKit

final class FixtureDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("fixtures/code-url.png").path
        guard let image = NSImage(contentsOfFile: url) else { NSApp.terminate(nil); return }
        let width: CGFloat = 820
        let height = image.size.height * width / image.size.width
        image.size = NSSize(width: width, height: height)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width + 48, height: height + 48),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "ClipOCR-Testbild"
        window.isReleasedWhenClosed = false
        let imageView = NSImageView(frame: CGRect(x: 24, y: 24, width: width, height: height))
        imageView.image = image
        imageView.imageScaling = .scaleNone
        imageView.setAccessibilityLabel("OCR-Testbild mit URL, Code und Zahlen")
        window.contentView!.addSubview(imageView)
        window.center()
        self.window = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let delegate = FixtureDelegate()
app.delegate = delegate
withExtendedLifetime(delegate) { app.run() }
