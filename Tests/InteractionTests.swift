import AppKit

func shellQuoted(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
}

@MainActor
func runInteractionTests() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ClipOCR-capture-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let fixture = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("fixtures/code-url.png").path
    let app = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("ClipOCR.app")
    let helperURL = app.appendingPathComponent("Contents/Helpers/ClipOCRWorker")
    let license = try Data(contentsOf: app.appendingPathComponent("Contents/Resources/LICENSE"))
    guard try license == Data(contentsOf: URL(fileURLWithPath: "LICENSE")) else {
        throw NSError(domain: "InteractionTest", code: 12, userInfo: [NSLocalizedDescriptionKey: "Missing or outdated app license"])
    }
    guard let warmup = Bundle(url: app)?.url(forResource: "Warmup", withExtension: "png") else {
        throw NSError(domain: "InteractionTest", code: 11, userInfo: [NSLocalizedDescriptionKey: "No local image for preparing text recognition at launch"])
    }
    try runRecognitionTests(folder: folder, warmup: warmup, helperURL: helperURL)

    func runCase(_ name: String, script: String) throws -> Result<Data?, Error> {
        let executable = folder.appendingPathComponent(name)
        try ("#!/bin/sh\n" + script).write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let controller = CaptureController(toolURL: executable)
        var result: Result<Data?, Error>?
        controller.begin { result = $0 }
        let deadline = Date().addingTimeInterval(10)
        while result == nil && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        guard let result else { throw NSError(domain: "InteractionTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(name): callback missing"]) }
        return result
    }
    if case .success = try runCase("permission", script: "echo 'Bildschirmaufnahme nicht erlaubt' >&2; exit 1") {
        throw NSError(domain: "InteractionTest", code: 7, userInfo: [NSLocalizedDescriptionKey: "Capture diagnostic was mistaken for Escape"])
    }
    for message in ["canceled", "No selection to capture. Cancelling"] {
        guard try runCase("escape-message", script: "echo '\(message)' >&2; exit 1").get() == nil else {
            throw NSError(domain: "InteractionTest", code: 9, userInfo: [NSLocalizedDescriptionKey: "Native Escape diagnostic was treated as an error"])
        }
    }
    // Cancel before a queued recognition can start, as when immediately selecting again.
    let delayedHelper = folder.appendingPathComponent("delayed-worker")
    try "#!/bin/sh\ncat >/dev/null\nexec sleep 4\n".write(to: delayedHelper, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: delayedHelper.path)
    let pending = OCRWorker(executable: delayedHelper)
    var cancelled: Result<OCRResult, Error>?
    pending.recognize(Data(), mode: .technical) { cancelled = $0 }
    pending.cancel()
    let cancelDeadline = Date().addingTimeInterval(2)
    while cancelled == nil && Date() < cancelDeadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    guard case .failure(let error) = cancelled, error is CancellationError else {
        throw NSError(domain: "InteractionTest", code: 8, userInfo: [NSLocalizedDescriptionKey: "Cancelled OCR did not promptly release the request"])
    }
    let started = folder.appendingPathComponent("worker-started")
    try "#!/bin/sh\ncat >/dev/null\ntouch \(shellQuoted(started.path))\nexec sleep 4\n".write(to: delayedHelper, atomically: false, encoding: .utf8)
    let active = OCRWorker(executable: delayedHelper)
    cancelled = nil
    active.recognize(Data(), mode: .technical) { cancelled = $0 }
    let startDeadline = Date().addingTimeInterval(2)
    while !FileManager.default.fileExists(atPath: started.path) && Date() < startDeadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    guard FileManager.default.fileExists(atPath: started.path) else { throw OCRFailure.invalidImage }
    active.cancel()
    let stopDeadline = Date().addingTimeInterval(2)
    while cancelled == nil && Date() < stopDeadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    guard case .failure(let stopped) = cancelled, stopped is CancellationError else {
        throw NSError(domain: "InteractionTest", code: 10, userInfo: [NSLocalizedDescriptionKey: "Running recognition did not stop"])
    }
    let imageResult = try runCase("rectangle", script: """
    [ "$1" = '-i' ] && [ "$2" = '-s' ] && [ "$3" = '-x' ] && [ "$4" = '-t' ] && [ "$5" = 'png' ] || exit 9
    cp \(shellQuoted(fixture)) "$6"
    printf '%s' "$6" > \(shellQuoted(folder.appendingPathComponent("output-path").path))
    """)
    guard let data = try imageResult.get() else { throw OCRFailure.invalidImage }
    let text = try OCRWorker(executable: helperURL).recognizeSync(data, mode: .technical).text
    let expected = "https://example.com/api/v1?lang=de&limit=42\nconst result = await fetch(url);\nuser_id: 10842; total: 19.95 EUR"
    guard text == expected else { throw NSError(domain: "InteractionTest", code: 2, userInfo: [NSLocalizedDescriptionKey: "Rectangle image changed before OCR"]) }
    let output = try String(contentsOf: folder.appendingPathComponent("output-path"), encoding: .utf8)
    guard !FileManager.default.fileExists(atPath: output), !FileManager.default.fileExists(atPath: URL(fileURLWithPath: output).deletingLastPathComponent().path) else {
        throw NSError(domain: "InteractionTest", code: 3, userInfo: [NSLocalizedDescriptionKey: "Temporary screenshot was retained"])
    }
    for code in [0, 1] {
        guard try runCase("cancel-\(code)", script: "exit \(code)\n").get() == nil else {
            throw NSError(domain: "InteractionTest", code: 4, userInfo: [NSLocalizedDescriptionKey: "Escape was not treated as cancellation"])
        }
    }
    if case .success = try runCase("failure", script: "exit 9\n") {
        throw NSError(domain: "InteractionTest", code: 5, userInfo: [NSLocalizedDescriptionKey: "Capture failure was swallowed"])
    }
    if case .success = try runCase("invalid-image", script: "printf 'invalid PNG' > \"$6\"\n") {
        throw NSError(domain: "InteractionTest", code: 6, userInfo: [NSLocalizedDescriptionKey: "Invalid screenshot was mistaken for Escape"])
    }
    // Large input and text exercise both pipe directions beyond pipe capacity.
    let reply = WorkerReply(result: OCRResult(text: String(repeating: "Text ", count: 40000), confidence: 1, milliseconds: 1, passes: 1), error: nil)
    let replyFile = folder.appendingPathComponent("reply.json")
    try JSONEncoder().encode(reply).write(to: replyFile)
    let helper = folder.appendingPathComponent("large-reply")
    try ("#!/bin/sh\ncat >/dev/null\ncat \(shellQuoted(replyFile.path))\n").write(to: helper, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
    let roundtrip = try OCRWorker(executable: helper).recognizeSync(Data(repeating: 42, count: 1024 * 1024), mode: .technical)
    guard roundtrip.text == reply.result!.text else { throw OCRFailure.invalidImage }
    print("PASS: native rectangle arguments, selected image → accurate OCR, temporary-image deletion, cancellation, capture failure")
}
