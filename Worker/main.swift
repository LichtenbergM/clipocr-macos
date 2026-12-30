import Foundation
import ImageIO

// Exit after exactly one recognition so model/GPU/allocator caches cannot accumulate.
autoreleasepool {
    let reply: WorkerReply
    do {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { throw OCRFailure.invalidImage }
        let mode = CommandLine.arguments.dropFirst().first.flatMap(Int.init).flatMap(OCRMode.init(rawValue:)) ?? .technical
        reply = WorkerReply(result: try OCREngine().recognizeSync(image, mode: mode), error: nil)
    } catch { reply = WorkerReply(result: nil, error: error.localizedDescription) }
    do { try FileHandle.standardOutput.write(contentsOf: JSONEncoder().encode(reply)) }
    catch { exit(1) }
}
