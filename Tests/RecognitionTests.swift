import AppKit

@MainActor
func runRecognitionTests(folder: URL, warmup: URL, helperURL: URL) throws {
    func failure(_ message: String) -> NSError {
        NSError(domain: "RecognitionTest", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
    func wait(_ message: String, until ready: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(3)
        while !ready() && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        guard ready() else { throw failure(message) }
    }

    // A real worker must be able to prepare Vision using just the bundled image.
    let result = try OCRWorker(executable: helperURL).recognizeSync(Data(contentsOf: warmup), mode: .technical)
    guard !result.text.isEmpty else { throw OCRFailure.noText }

    // Force a cold start or a stalled request without changing any system caches.
    let executable = folder.appendingPathComponent("controlled-worker")
    let started = folder.appendingPathComponent("preparing")
    let script = """
    #!/bin/sh
    if [ "$1" = 2 ]; then
        cmp -s - \(shellQuoted(warmup.path)) || exit 7
        echo $$ > \(shellQuoted(started.path))
        exec sleep 8
    fi
    cat >/dev/null
    if [ "$1" = 1 ]; then exec sleep 8; fi
    printf '%s' '{"result":{"text":"München 42","confidence":1,"milliseconds":12,"passes":1}}'
    """
    try script.write(to: executable, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    let session = RecognitionSession(executable: executable, slowAfter: 0.15, timeout: 0.8)
    defer { session.cancel() }
    session.prepare(image: warmup, mode: .technical)
    guard !session.isRecognizing else { throw failure("Preparation disabled user input") }
    try wait("Launch did not prepare the bundled image") {
        guard let marker = try? String(contentsOf: started, encoding: .utf8) else { return false }
        return marker.hasSuffix("\n")
    }
    let pidText = try String(contentsOf: started, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let pid = Int32(pidText) else { throw failure("No preparation process") }

    var events: [String] = []
    func recognize(_ mode: OCRMode) {
        session.recognize(Data(), mode: mode, onSlow: { events.append("slow") }) { reply in
            switch reply {
            case .success(let result): events.append(result.text)
            case .failure(OCRFailure.timeout): events.append("timeout")
            case .failure(let error): events.append(error.localizedDescription)
            }
        }
    }
    recognize(.accurate)
    try wait("Foreground request did not replace preparation") { !session.isRecognizing && !events.isEmpty }
    try wait("The obsolete preparation process is still alive") { kill(pid, 0) != 0 && errno == ESRCH }
    guard events == ["München 42"] else { throw failure("Quick result affected by preparation: \(events)") }
    events.removeAll()
    recognize(.fast)
    try wait("Hung worker blocked ClipOCR") { !session.isRecognizing }
    guard events == ["slow", "timeout"] else { throw failure("Missing progress or timeout: \(events)") }
    events.removeAll()
    recognize(.fast)
    session.cancel()
    recognize(.accurate)
    try wait("Cannot recover from a timeout") { !session.isRecognizing }
    RunLoop.main.run(until: Date().addingTimeInterval(0.9))
    guard events == ["München 42"] else { throw failure("Stale callback after cancellation: \(events)") }

    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let version = board.clearContents()
    try copyRecognizedText("München 42", to: board, ifUnchangedSince: version)
    guard board.string(forType: .string) == "München 42" else { throw failure("No text copied") }
    let beforeOCR = board.changeCount
    board.clearContents()
    guard board.setString("Neu", forType: .string) else { throw failure("Cannot seed private pasteboard") }
    do {
        try copyRecognizedText("Alt", to: board, ifUnchangedSince: beforeOCR)
        throw failure("Newer copy not detected")
    } catch OCRFailure.clipboardChanged {}
    guard board.string(forType: .string) == "Neu" else { throw failure("Newer copy overwritten") }
    print("PASS: preparation, foreground priority, progress, timeout, cancellation, recovery, isolated pasteboard")
}
