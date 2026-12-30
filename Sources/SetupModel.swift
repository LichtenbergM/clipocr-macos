import AppKit
import Carbon
import Combine

enum Shortcut: String, CaseIterable {
    case recommended, controlOptionO, commandShiftO, commandOptionShiftT

    var title: String {
        switch self {
        case .recommended: return "⌘⌥⇧O"
        case .controlOptionO: return "⌃⌥O"
        case .commandShiftO: return "⌘⇧O"
        case .commandOptionShiftT: return "⌘⌥⇧T"
        }
    }

    var keyCode: UInt32 { UInt32(self == .commandOptionShiftT ? kVK_ANSI_T : kVK_ANSI_O) }

    var modifiers: UInt32 {
        switch self {
        case .recommended, .commandOptionShiftT: return UInt32(cmdKey | optionKey | shiftKey)
        case .controlOptionO: return UInt32(controlKey | optionKey)
        case .commandShiftO: return UInt32(cmdKey | shiftKey)
        }
    }

    static func saved(in defaults: UserDefaults) -> Self {
        defaults.string(forKey: "shortcut").flatMap(Self.init(rawValue:)) ?? .recommended
    }
}

@MainActor
final class SetupModel: ObservableObject {
    enum Step { case options, access, test, complete }
    enum Activity { case selecting, recognizing }
    enum Login { case off, pending, enabled }
    static let sample = "München 42"

    @Published private(set) var step: Step = .options
    @Published var shortcut: Shortcut
    @Published var wantsLogin: Bool
    @Published var issue: String?
    @Published var activity: Activity?
    var testing: Bool { activity != nil }
    @Published private var login: Login
    private let defaults: UserDefaults
    var loginPending: Bool { login == .pending && wantsLogin }

    static func shouldOpen(_ defaults: UserDefaults, access: @autoclosure () -> Bool) -> Bool {
        let state = defaults.string(forKey: "setupState")
        return state == nil || state == "resume" || (state == "complete" && !access())
    }

    init(defaults: UserDefaults, login: Login, access: Bool, conflict: Bool) {
        self.defaults = defaults
        self.login = login
        self.shortcut = .saved(in: defaults)
        self.wantsLogin = login != .off
        let state = defaults.string(forKey: "setupState")
        if conflict {
            issue = "Das Kürzel ist belegt. Wähle ein anderes oder gib es in der anderen App frei."
        } else if state == "complete" && !access {
            defaults.set("resume", forKey: "setupState")
            step = .access
        } else if state == "resume" && login != .pending {
            step = access ? .test : .access
        }
    }

    func apply(register: (Shortcut) -> Bool, setLogin: (Bool) throws -> Login, access: Bool) {
        guard register(shortcut) else {
            issue = "\(shortcut.title) ist nicht verfügbar. Wähle ein anderes Kürzel."
            return
        }
        defaults.set(shortcut.rawValue, forKey: "shortcut")
        issue = nil
        if wantsLogin != (login != .off) {
            do {
                login = try setLogin(wantsLogin)
            } catch {
                issue = "Autostart konnte nicht geändert werden. Prüfe die Anmeldeobjekte oder versuche es ohne Autostart."
                return
            }
        }
        guard !loginPending else { return }
        guard wantsLogin == (login == .enabled) else {
            issue = "Prüfe den Autostart in den Anmeldeobjekten."
            return
        }
        // Persist before the system permission sheet can quit and reopen the app.
        defaults.set("resume", forKey: "setupState")
        step = access ? .test : .access
    }

    func refresh(access: Bool, login newLogin: Login) {
        if newLogin != login {
            if wantsLogin == (login != .off) { wantsLogin = newLogin != .off }
            login = newLogin
        }
        guard !testing else { return }
        if step == .access && access { issue = nil; step = .test }
        if step == .test && !access { issue = nil; step = .access }
        if step == .complete && !access {
            defaults.set("resume", forKey: "setupState")
            step = .access
        }
    }

    func back() {
        issue = nil
        step = .options
    }

    func deferSetup() { defaults.set("later", forKey: "setupState") }

    func copySample(_ text: String, to board: NSPasteboard, version: Int) -> Bool {
        guard step == .test else { return false }
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard words == Self.sample else {
            issue = "Zieh den Rahmen nur um „\(Self.sample)“ und versuch es noch einmal."
            return false
        }
        do {
            try copyRecognizedText(words, to: board, ifUnchangedSince: version)
        } catch OCRFailure.clipboardChanged {
            issue = "Du hast inzwischen etwas anderes kopiert. Versuche den Test erneut."
            return false
        } catch {
            issue = "Der Testtext konnte nicht kopiert werden. Versuche es erneut."
            return false
        }
        issue = nil
        defaults.set("complete", forKey: "setupState")
        step = .complete
        return true
    }
}
