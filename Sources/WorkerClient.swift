import Foundation
import Darwin

struct WorkerReply: Codable {
    let result: OCRResult?
    let error: String?
}

// The menu-bar process never loads Vision models or retains decoded screenshots.
final class OCRWorker {
    private let executable: URL
    private let queue = DispatchQueue(label: "app.clipocr.mac.worker", qos: .userInitiated)
    private let lock = NSLock()
    private var running: Process?
    private var cancelled = false

    init(executable: URL) {
        self.executable = executable
    }

    func recognize(_ data: Data, mode: OCRMode, completion: @escaping (Result<OCRResult, Error>) -> Void) {
        queue.async {
            let result = autoreleasepool { Result { try self.recognizeSync(data, mode: mode) } }
            DispatchQueue.main.async { completion(result) }
        }
    }

    func recognizeSync(_ data: Data, mode: OCRMode) throws -> OCRResult {
        let task = Process()
        task.executableURL = executable
        task.arguments = [String(mode.rawValue)]
        let input = Pipe(), output = Pipe()
        task.standardInput = input
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        // A cancelled worker may close stdin while the parent is writing the image.
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) != -1 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        try lock.withLock {
            guard !cancelled else { throw CancellationError() }
            try task.run()
            running = task
        }
        defer { lock.withLock { running = nil } }
        do { try input.fileHandleForWriting.write(contentsOf: data) }
        catch {
            try? input.fileHandleForWriting.close()
            if task.isRunning { task.terminate() }
            task.waitUntilExit()
            if lock.withLock({ cancelled }) { throw CancellationError() }
            throw error
        }
        try input.fileHandleForWriting.close()
        // The worker consumes all input before replying. Drain before waiting so
        // even long OCR text cannot block its output pipe.
        let response = output.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        if lock.withLock({ cancelled }) { throw CancellationError() }
        guard task.terminationStatus == 0 else {
            throw NSError(domain: "ClipOCR.Worker", code: Int(task.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: "Die Texterkennung konnte nicht abgeschlossen werden."])
        }
        let reply = try JSONDecoder().decode(WorkerReply.self, from: response)
        if let result = reply.result { return result }
        throw NSError(domain: "ClipOCR.Worker", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: reply.error ?? "Kein Text erkannt."])
    }

    func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
        if let running, running.isRunning { running.terminate() }
    }
}
