import AppKit
import ImageIO

// macOS owns the crosshair, live rectangle, Escape and display coordinates.
@MainActor
final class CaptureController {
    private let toolURL: URL
    private var process: Process?
    private let queue = DispatchQueue(label: "app.clipocr.mac.selection", qos: .userInitiated)

    init(toolURL: URL = URL(fileURLWithPath: "/usr/sbin/screencapture")) {
        self.toolURL = toolURL
    }

    func begin(completion: @escaping (Result<Data?, Error>) -> Void) {
        guard process == nil else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ClipOCR-\(UUID().uuidString)", isDirectory: true)
        let output = folder.appendingPathComponent("selection.png")
        let task = Process()
        task.executableURL = toolURL
        // -i: interactive; -s: rectangles only; -x: no shutter sound.
        // No -c: the Clipboard stays untouched until OCR succeeds.
        task.arguments = ["-i", "-s", "-x", "-t", "png", output.path]
        task.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        task.standardError = errorPipe
        process = task
        queue.async { [self] in
            let result: Result<Data?, Error> = autoreleasepool { Result {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                        attributes: [.posixPermissions: 0o700])
                defer { try? FileManager.default.removeItem(at: folder) }
                try task.run()
                let diagnostic = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                task.waitUntilExit()
                if FileManager.default.fileExists(atPath: output.path) {
                    let data = try Data(contentsOf: output)
                    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                          CGImageSourceGetCount(source) > 0 else {
                        throw OCRFailure.invalidImage
                    }
                    return data
                }
                // Escape usually exits quietly with status 1 (sometimes 0).
                // A diagnostic can be localized. Preserve it for real failures.
                let message = diagnostic.trimmingCharacters(in: .whitespacesAndNewlines)
                let detail = message.lowercased().replacingOccurrences(of: "^screencapture: *", with: "", options: .regularExpression)
                let cancellations = ["", "canceled", "cancelled", "user canceled", "user cancelled",
                                     "no selection to capture. cancelling", "vom benutzer abgebrochen"]
                if task.terminationReason == .exit && [0, 1].contains(task.terminationStatus) && cancellations.contains(detail) {
                    return nil
                }
                throw NSError(domain: "ClipOCR.Capture", code: Int(task.terminationStatus),
                              userInfo: [NSLocalizedDescriptionKey: message.isEmpty ? "Die Bereichsauswahl wurde unerwartet beendet." : message])
            }
            }
            DispatchQueue.main.async { [weak self] in
                self?.process = nil
                completion(result)
            }
        }
    }

    func dismiss() {
        if let process, process.isRunning { process.terminate() }
    }
}
