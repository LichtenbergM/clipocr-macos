import AppKit

@MainActor
final class RecognitionSession {
    private let executable: URL
    private let slowAfter: TimeInterval
    private let timeout: TimeInterval
    private var current: (worker: OCRWorker, foreground: Bool, deadline: DispatchWorkItem)?
    var isRecognizing: Bool { current?.foreground == true }

    init(executable: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ClipOCRWorker"),
         slowAfter: TimeInterval = 1.5, timeout: TimeInterval = 75) {
        self.executable = executable
        self.slowAfter = slowAfter
        self.timeout = timeout
    }

    // A cold Vision launch can take tens of seconds. Use only a synthetic resource.
    // There is no completion handler that could publish its text to the user.
    func prepare(image: URL?, mode: OCRMode) {
        guard current == nil, let image, let data = try? Data(contentsOf: image) else { return }
        start(data, mode: mode, completion: nil)
    }

    func recognize(_ data: Data, mode: OCRMode, onSlow: @escaping () -> Void,
                   completion: @escaping (Result<OCRResult, Error>) -> Void) {
        cancel()
        start(data, mode: mode, completion: completion)
        DispatchQueue.main.asyncAfter(deadline: .now() + slowAfter) { [weak self, weak worker = current?.worker] in
            guard let worker, self?.current?.worker === worker else { return }
            onSlow()
        }
    }

    private func start(_ data: Data, mode: OCRMode, completion: ((Result<OCRResult, Error>) -> Void)?) {
        let worker = OCRWorker(executable: executable)
        let deadline = DispatchWorkItem { [weak self, weak worker] in
            guard let self, let worker, self.current?.worker === worker else { return }
            self.cancel()
            completion?(.failure(OCRFailure.timeout))
        }
        current = (worker, completion != nil, deadline)
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: deadline)
        worker.recognize(data, mode: mode) { [weak self] result in
            guard let self, self.current?.worker === worker else { return }
            deadline.cancel()
            self.current = nil
            completion?(result)
        }
    }

    func cancel() {
        current?.deadline.cancel()
        current?.worker.cancel()
        current = nil
    }
}

@MainActor
func copyRecognizedText(_ text: String, to board: NSPasteboard, ifUnchangedSince version: Int? = nil) throws {
    if let version, board.changeCount != version { throw OCRFailure.clipboardChanged }
    board.clearContents()
    guard board.setString(text, forType: .string) else { throw OCRFailure.clipboardWrite }
}
