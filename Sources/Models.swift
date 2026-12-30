import Foundation

enum OCRMode: Int, Codable { case accurate, fast, technical }

struct OCRResult: Codable {
    let text: String
    let confidence: Float
    let milliseconds: Int
    let passes: Int
}

enum OCRFailure: LocalizedError {
    case noText, invalidImage, screenAccess, timeout, clipboardChanged, clipboardWrite
    var errorDescription: String? {
        switch self {
        case .screenAccess: return "ClipOCR hat keinen bestätigten Zugriff auf den Bildschirm."
        case .noText: return "Kein Text erkannt. Ziehe den Rahmen enger um den Text."
        case .invalidImage: return "Das Bild konnte nicht gelesen werden."
        case .timeout: return "Die Texterkennung hat zu lange gedauert. Versuch es erneut."
        case .clipboardChanged: return "Du hast inzwischen etwas anderes kopiert. Den erkannten Text findest du im Menü unter „Letzten Text erneut kopieren“."
        case .clipboardWrite: return "Die Zwischenablage ist gerade nicht verfügbar. Wähle im Menü „Letzten Text erneut kopieren“."
        }
    }
}

func formattedText(_ text: String, singleLine: Bool) -> String {
    singleLine ? text.replacingOccurrences(of: #"\s*\n\s*"#, with: " ", options: .regularExpression) : text
}

