import Foundation
import CoreGraphics
import Vision
import CoreImage

final class OCREngine {
    func recognizeSync(_ image: CGImage, mode: OCRMode, baseline: Bool = false) throws -> OCRResult {
        let start = CFAbsoluteTimeGetCurrent()
        var passes = 1
        let level: VNRequestTextRecognitionLevel = mode == .fast ? .fast : .accurate
        var best = try run(image, level: level, technical: mode == .technical, baseline: baseline)
        if baseline {
            if best.0.isEmpty {
                passes += 1
                best = try run(image, level: .fast, technical: false, baseline: true)
            }
        } else if mode == .fast && best.0.isEmpty {
            passes += 1
            best = try run(image, level: .accurate, technical: false, baseline: false)
        } else if mode != .fast && best.0.isEmpty {
            passes += 1
            best = try run(image, level: .fast, technical: mode == .technical, baseline: false)
        }
        // Only pay for preprocessing when the precise pass finds no text.
        // Nonempty results are never replaced using an uncalibrated confidence heuristic.
        if !baseline && best.0.isEmpty && max(image.width, image.height) <= 2500 {
            let input = CIImage(cgImage: image)
            let enlarged = input.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: 2.0])
            let context = CIContext(options: [.cacheIntermediates: false])
            if let retry = context.createCGImage(enlarged, from: enlarged.extent) {
                passes += 1
                best = try run(retry, level: .accurate, technical: mode == .technical, baseline: false)
            }
        }
        guard !best.0.isEmpty else { throw OCRFailure.noText }
        return OCRResult(text: best.0, confidence: best.1,
                         milliseconds: Int((CFAbsoluteTimeGetCurrent() - start) * 1000), passes: passes)
    }

    private func run(_ image: CGImage, level: VNRequestTextRecognitionLevel,
                     technical: Bool, baseline: Bool) throws -> (String, Float) {
        let request = VNRecognizeTextRequest()
        request.revision = VNRecognizeTextRequest.currentRevision
        request.recognitionLevel = level
        let supported = try request.supportedRecognitionLanguages()
        let wanted = baseline ? ["en-US"] : ["de-DE", "en-US"]
        request.recognitionLanguages = wanted.filter { supported.contains($0) }
        request.automaticallyDetectsLanguage = !baseline && level == .accurate
        request.usesLanguageCorrection = !technical
        request.minimumTextHeight = 0
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        // Preserve Vision's reading order; a naive y/x sort mixes newspaper columns.
        let candidates = (request.results ?? []).compactMap { $0.topCandidates(1).first }
        let text = candidates.map(\.string).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let confidence = candidates.isEmpty ? 0 : candidates.reduce(Float(0)) { $0 + $1.confidence } / Float(candidates.count)
        return (text, confidence)
    }
}

