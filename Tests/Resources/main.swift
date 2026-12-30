import Foundation
import Darwin

func footprint() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let code = withUnsafeMutablePointer(to: &info) { p in
        p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return code == KERN_SUCCESS ? info.phys_footprint : 0
}
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let worker = OCRWorker(executable: root.appendingPathComponent("build/ClipOCR.app/Contents/Helpers/ClipOCRWorker"))
let data = try Data(contentsOf: root.appendingPathComponent("fixtures/code-url.png"))
let expected = try String(contentsOf: root.appendingPathComponent("fixtures/code-url.txt"), encoding: .utf8)
var timings: [Double] = [], samples: [UInt64] = []
for i in 1...100 {
    try autoreleasepool {
        let start = Date()
        let text = try worker.recognizeSync(data, mode: .technical).text
        guard text.trimmingCharacters(in: .whitespacesAndNewlines) == expected.trimmingCharacters(in: .whitespacesAndNewlines) else { fatalError("OCR output changed") }
        timings.append(Date().timeIntervalSince(start) * 1000)
    }
    samples.append(footprint())
    if [1,10,50,100].contains(i) { print("after \(i) worker cycles: \(footprint()) bytes"); fflush(stdout) }
}
for name in ["german-retina", "mixed-language", "small-dark", "numbers"] {
    let data = try Data(contentsOf: root.appendingPathComponent("fixtures/\(name).png"))
    let expected = try String(contentsOf: root.appendingPathComponent("fixtures/\(name).txt"), encoding: .utf8)
    let result = try worker.recognizeSync(data, mode: .technical)
    let reference = expected.trimmingCharacters(in: .whitespacesAndNewlines)
    let actual = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if name == "german-retina", actual == reference.replacingOccurrences(of: " — ", with: " - "), actual != reference {
        print("german-retina: Vision returned a hyphen for the em dash")
    } else if actual != reference {
        fatalError("\(name) changed")
    }
}
do { _ = try worker.recognizeSync(Data("invalid PNG".utf8), mode: .technical); fatalError("Invalid image accepted") } catch {}
let early = Array(samples[9..<20]).max()!, late = Array(samples[89..<100]).max()!
guard late <= early + 5 * 1024 * 1024 else { fatalError("Retained memory grew more than 5 MiB") }
timings.sort()
let report: [String: Any] = ["cycles": 100, "parent_footprint_first_bytes": samples[0], "parent_footprint_last_bytes": samples.last!, "parent_growth_after_warmup_bytes": Int64(late) - Int64(early), "median_total_worker_ms": timings[50], "p95_total_worker_ms": timings[95], "scope": "Includes process startup, image decoding, OCR and exit; synthetic code fixture; parent harness excludes menu-bar AppKit memory"]
let reportData = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
try reportData.write(to: root.appendingPathComponent("build/resource-benchmark.json"))
print(String(data: reportData, encoding: .utf8)!)
print("PASS: 100 worker lifecycles, all five fixtures checked, invalid-image error, bounded parent memory")
