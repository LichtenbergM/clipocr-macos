import AppKit
import SwiftUI

@MainActor
func runSetupTests() throws {
    let name = "ClipOCR.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    func check(_ ok: Bool, _ why: String) throws {
        if !ok { throw NSError(domain: "Setup", code: 1, userInfo: [NSLocalizedDescriptionKey: why]) }
    }
    func launch(access: Bool = false, conflict: Bool = false) -> SetupModel {
        SetupModel(defaults: defaults, login: .off, access: access, conflict: conflict)
    }

    let setup = launch()
    try check(SetupModel.shouldOpen(defaults, access: true) && setup.step == .options, "First launch needs setup")
    try check(setup.shortcut.title == "⌘⌥⇧O" && !setup.wantsLogin, "Suggested key and opt-in login")
    try check(Set(Shortcut.allCases.map(\.title)).count == Shortcut.allCases.count, "Duplicate shortcuts")
    setup.shortcut = .controlOptionO
    setup.wantsLogin = true
    var writes: [Bool] = []
    setup.apply(register: { _ in false }, setLogin: { writes.append($0); return .enabled }, access: false)
    try check(writes.isEmpty && setup.step == .options && setup.issue != nil, "Conflict must not change login")
    try check(Shortcut.saved(in: defaults) == .recommended, "Unavailable key was persisted")
    setup.apply(register: { _ in true }, setLogin: { writes.append($0); return .pending }, access: false)
    try check(setup.step == .options && setup.loginPending, "Show login approval when required")
    setup.refresh(access: false, login: .enabled)
    setup.apply(register: { _ in true }, setLogin: { writes.append($0); return .enabled }, access: false)
    try check(setup.step == .access && !setup.loginPending && writes == [true], "Should not register twice")
    try check(launch().step == .access && launch(conflict: true).step == .options, "Resume after relaunch or conflict")
    let resumed = launch(access: true)
    try check(resumed.step == .test && resumed.shortcut.title == "⌃⌥O", "Restore shortcut after permission grant")
    for action in [SetupModel.Activity.selecting, .recognizing] {
        resumed.activity = action
        resumed.refresh(access: false, login: .off)
        try check(resumed.testing && resumed.step == .test, "Active test changed screen during capture")
    }
    resumed.activity = nil
    try check(!resumed.testing, "Finished capture left setup disabled")
    setup.refresh(access: true, login: .enabled)
    try check(setup.step == .test, "Return from settings should advance")
    setup.refresh(access: false, login: .enabled)
    try check(setup.step == .access, "Permission was revoked")

    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    board.clearContents()
    board.setString("Before", forType: .string)
    let before = board.changeCount
    try check(!resumed.copySample("Something else", to: board, version: before), "Accepted wrong text")
    try check(board.string(forType: .string) == "Before" && resumed.step == .test, "Wrong region affected clipboard")
    board.clearContents()
    board.setString("Newer", forType: .string)
    try check(!resumed.copySample("München 42", to: board, version: before), "Accepted stale clipboard")
    try check(SetupModel.shouldOpen(defaults, access: true) && board.string(forType: .string) == "Newer", "Lost newer copy")
    try check(resumed.copySample("München 42", to: board, version: board.changeCount), "Test copy failed")
    try check(resumed.step == .complete && !SetupModel.shouldOpen(defaults, access: true), "Completion lost across launches")
    try check(board.string(forType: .string) == "München 42", "Reported success without sample")
    let reopened = launch(access: true)
    try check(reopened.step == .options, "Reopen should allow changing preferences")
    try check(!SetupModel.shouldOpen(defaults, access: true), "Completed setup opened despite access")
    try check(SetupModel.shouldOpen(defaults, access: false), "Revoked access should reopen setup")
    let repair = launch()
    try check(repair.step == .access, "Repair should open the permissions step")
    repair.refresh(access: true, login: .off)
    try check(repair.step == .test && launch(access: true).step == .test, "Repair did not survive relaunch")
    reopened.apply(register: { _ in true }, setLogin: { writes.append($0); return .enabled }, access: true)
    try check(reopened.step == .test && writes == [true], "Untouched opt-out registered launch at login")
    reopened.deferSetup()
    try check(!SetupModel.shouldOpen(defaults, access: true), "Deferred setup reopened")
    try check(!SetupModel.shouldOpen(defaults, access: false), "Deferred user was prompted again")
    let retry = launch()
    retry.wantsLogin = true
    retry.apply(register: { _ in true }, setLogin: { _ in throw CocoaError(.fileWriteUnknown) }, access: true)
    try check(retry.step == .options && retry.issue != nil, "Login failure must be visible")
    retry.wantsLogin = false
    retry.apply(register: { _ in true }, setLogin: { _ in .off }, access: true)
    try check(retry.step == .test && retry.issue == nil, "Cannot continue after declining login")
    retry.back()
    try check(retry.step == .options, "Cannot revise shortcut choice")
    let engine = OCREngine()
    for scheme in [ColorScheme.light, .dark] {
        for scale in [CGFloat(1), 2] {
            // Screen captures include the window behind the translucent sample.
            let view = SetupSample().frame(width: 432).background(.background).environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = scale
            guard let image = renderer.cgImage else { throw OCRFailure.invalidImage }
            let result = try engine.recognizeSync(image, mode: .technical)
            let trial = launch(access: true)
            trial.apply(register: { _ in true }, setLogin: { _ in .off }, access: true)
            try check(trial.copySample(result.text, to: board, version: board.changeCount),
                      "Vision could not read the \(scheme) setup sample at \(scale)x: \(result.text)")
            try check(board.string(forType: .string) == SetupModel.sample, "Sample did not reach pasteboard")
        }
    }
    print("PASS: real Vision reads the SwiftUI sample in light and dark mode at 1x and 2x")
    print("PASS: onboarding, opt-in login, shortcut conflict, restart, permission, sample verification, newer clipboard")
}
