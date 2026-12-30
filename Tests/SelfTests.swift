import AppKit

private struct Fixture {
    let name: String
    let lines: [String]
    let fontSize: CGFloat
    let scale: CGFloat
    let dark: Bool
    let technical: Bool
    var expected: String { lines.joined(separator: "\n") }
}

private func renderFixture(_ f: Fixture) throws -> CGImage {
    let width = Int(820 * f.scale)
    let height = Int(CGFloat(40 + f.lines.count * Int(f.fontSize + 14)) * f.scale)
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw OCRFailure.invalidImage }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    (f.dark ? NSColor(white: 0.10, alpha: 1) : .white).setFill()
    NSBezierPath(rect: CGRect(x: 0, y: 0, width: width, height: height)).fill()
    let font = f.technical ? NSFont.monospacedSystemFont(ofSize: f.fontSize * f.scale, weight: .regular)
        : NSFont.systemFont(ofSize: f.fontSize * f.scale)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: f.dark ? NSColor.white : NSColor(white: 0.10, alpha: 1)]
    for (i, text) in f.lines.enumerated() {
        let y = CGFloat(height) - (28 + CGFloat(i) * (f.fontSize + 14) + f.fontSize) * f.scale
        (text as NSString).draw(at: CGPoint(x: 20 * f.scale, y: y), withAttributes: attrs)
    }
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    guard let image = bitmap.cgImage else { throw OCRFailure.invalidImage }
    return image
}

private func normalized(_ s: String) -> String { s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines) }

private func editDistance(_ a: String, _ b: String) -> Int {
    let a = Array(normalized(a)), b = Array(normalized(b))
    var row = Array(0...b.count)
    for (i, ca) in a.enumerated() {
        var next = [i + 1]
        for (j, cb) in b.enumerated() {
            next.append(min(next[j] + 1, row[j + 1] + 1, row[j] + (ca == cb ? 0 : 1)))
        }
        row = next
    }
    return row[b.count]
}

func runSelfTests() throws {
    func require(_ condition: Bool, _ message: String) throws {
        if !condition { throw NSError(domain: "SelfTest", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }
    try require(formattedText("Hallo\n\n  Welt\n42", singleLine: true) == "Hallo Welt 42", "Single-line formatting")
    try require(formattedText("Hallo\nWelt", singleLine: false) == "Hallo\nWelt", "Original line breaks")
    let engine = OCREngine()
    let fixtures = [
        Fixture(name: "german-retina", lines: ["Grüße aus München — die nächste Überprüfung ist morgen.", "Straße 42: Größe, äußere Wärme und regelmäßige Bewegung."], fontSize: 16, scale: 2, dark: false, technical: false),
        Fixture(name: "mixed-language", lines: ["Meeting notes: Überprüfung der nächsten Schritte.", "Please send the updated report by Thursday, 15 October."], fontSize: 14, scale: 2, dark: false, technical: false),
        Fixture(name: "small-dark", lines: ["Der nächste Termin ist am Donnerstag um 10:30 Uhr.", "Open settings and choose the correct recognition language."], fontSize: 11, scale: 1, dark: true, technical: false),
        Fixture(name: "code-url", lines: ["https://example.com/api/v1?lang=de&limit=42", "const result = await fetch(url);", "user_id: 10842; total: 19.95 EUR"], fontSize: 14, scale: 2, dark: true, technical: true),
        Fixture(name: "numbers", lines: ["Rechnung 2026-1042: 1.234,56 EUR", "Datum: 15.10.2026", "Auftrag: 10842"], fontSize: 16, scale: 2, dark: false, technical: true)
    ]
    let build = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("build")
    let folder = build.appendingPathComponent("fixtures", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var report: [[String: Any]] = []
    // Warm Vision once before comparing; first-run model initialization is a separate cost.
    _ = try engine.recognizeSync(renderFixture(fixtures[0]), mode: .accurate)
    for fixture in fixtures {
        let image = try renderFixture(fixture)
        let rep = NSBitmapImageRep(cgImage: image)
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(fixture.name + ".png"))
        try fixture.expected.write(to: folder.appendingPathComponent(fixture.name + ".txt"), atomically: true, encoding: .utf8)
        for variant in ["baseline", "precise", "fast", "technical"] {
            let m: OCRMode = variant == "fast" ? .fast : variant == "technical" ? .technical : .accurate
            var results: [OCRResult] = []
            for _ in 0..<3 { results.append(try engine.recognizeSync(image, mode: m, baseline: variant == "baseline")) }
            let result = results[0]
            let errors = editDistance(fixture.expected, result.text)
            let timings = results.map(\.milliseconds).sorted()
            let row: [String: Any] = ["fixture": fixture.name, "variant": variant, "median_ms": timings[1],
                                     "character_errors": errors, "expected_characters": normalized(fixture.expected).count,
                                     "passes": result.passes, "text": result.text]
            report.append(row)
            print("\(fixture.name) \(variant): \(timings[1]) ms, \(errors) character errors, \(result.passes) passes")
            if fixture.name == "german-retina" && variant == "precise" { try require(errors <= 3, "German retina recognition regressed") }
        }
    }
    let blank = try renderFixture(Fixture(name: "blank", lines: [], fontSize: 16, scale: 1, dark: false, technical: false))
    do { _ = try engine.recognizeSync(blank, mode: .accurate); try require(false, "Blank image accepted") }
    catch OCRFailure.noText { print("Blank image correctly returns no text") }
    let payload: [String: Any] = ["scope": "Synthetic fixtures, warm Vision, median of 3; English baseline", "rows": report]
    try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]).write(to: build.appendingPathComponent("benchmark.json"))
    print("PASS: formatting, OCR fixtures, empty-image handling")
}
