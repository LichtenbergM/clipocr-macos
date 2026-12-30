import AppKit

if CommandLine.arguments.contains("--interaction-tests") {
    do {
        try MainActor.assumeIsolated {
            try runSetupTests()
            try runInteractionTests()
        }
        exit(0)
    }
    catch { fputs("FAIL: \(error.localizedDescription)\n", stderr); exit(1) }
}

if CommandLine.arguments.contains("--self-test") {
    do { try runSelfTests(); exit(0) }
    catch { fputs("FAIL: \(error)\n", stderr); exit(1) }
}
if let index = CommandLine.arguments.firstIndex(of: "--ocr"), CommandLine.arguments.count > index + 1 {
    do {
        guard let image = NSImage(contentsOfFile: CommandLine.arguments[index + 1]),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { throw OCRFailure.invalidImage }
        let mode: OCRMode = CommandLine.arguments.contains("--fast") ? .fast : CommandLine.arguments.contains("--technical") ? .technical : .accurate
        let result = try OCREngine().recognizeSync(cg, mode: mode, baseline: CommandLine.arguments.contains("--baseline"))
        print(result.text)
        fputs("\(result.milliseconds) ms, \(result.passes) passes\n", stderr)
        exit(0)
    } catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
}
