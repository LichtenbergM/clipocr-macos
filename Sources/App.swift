import AppKit
import SwiftUI
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let recognition = RecognitionSession()
    private let capture = CaptureController()
    private var status: NSStatusItem!
    private let keys = GlobalShortcut()
    private var setup: SetupModel?
    private var welcome: NSWindow?
    private var selecting = false
    private var busy: Bool { selecting || recognition.isRecognizing }
    private var lastText = ""
    private var shortcut: String { keys.current?.title ?? "Kein Kurzbefehl" }
    private var transientReset: DispatchWorkItem?
    private var mode: OCRMode {
        guard UserDefaults.standard.object(forKey: "mode") != nil else { return .technical }
        return OCRMode(rawValue: UserDefaults.standard.integer(forKey: "mode")) ?? .technical
    }
    private var singleLine: Bool { UserDefaults.standard.bool(forKey: "singleLine") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        keys.onPress = { [weak self] in self?.takeRegion() }
        let registered = keys.register(.saved(in: .standard))
        setStatus("Bereit")
        rebuildMenu()
        if !registered || SetupModel.shouldOpen(.standard, access: CGPreflightScreenCaptureAccess()) {
            showWelcome()
        }
        recognition.prepare(image: Bundle.main.url(forResource: "Warmup", withExtension: "png"), mode: mode)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if busy { status.button?.performClick(nil) } else { showWelcome() }
        return true
    }

    private func setStatus(_ text: String, symbol: String = "text.viewfinder") {
        transientReset?.cancel()
        status.button?.title = ""
        status.button?.imagePosition = .imageOnly
        status.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "ClipOCR: \(text)")
        status.button?.image?.isTemplate = true
        status.button?.toolTip = text == "Bereit" ? "ClipOCR (\(shortcut))" : text
    }

    private func feedback(_ text: String) {
        setStatus(text, symbol: "checkmark.viewfinder")
        status.button?.imagePosition = .imageLeading
        status.button?.title = "✓"
        let item = DispatchWorkItem { [weak self] in
            self?.setStatus("Bereit")
        }
        transientReset = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: item)
    }

    private func menuItem(_ title: String, _ action: Selector?, tag: Int = 0, enabled: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self; item.tag = tag; item.isEnabled = enabled
        return item
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        if busy {
            menu.addItem(menuItem(selecting ? "Bereich auswählen" : "Text wird erkannt …", nil, enabled: false))
        } else {
            menu.addItem(menuItem("Bereich als Text kopieren   \(shortcut)", #selector(takeRegion)))
        }
        if recognition.isRecognizing {
            menu.addItem(menuItem("Texterkennung abbrechen", #selector(cancelRecognition)))
        }
        menu.addItem(menuItem("Text aus Bild in der Zwischenablage", #selector(fromClipboard), enabled: !busy))
        menu.addItem(menuItem("Letzten Text erneut kopieren", #selector(copyLast), enabled: !busy && !lastText.isEmpty))
        menu.addItem(.separator())
        for (title, m) in [("Bildschirmtext ohne Autokorrektur", OCRMode.technical), ("Fließtext mit Sprachkorrektur", .accurate), ("Schnell (weniger genau)", .fast)] {
            let item = menuItem(title, #selector(changeMode(_:)), tag: m.rawValue)
            item.state = mode == m ? .on : .off
            menu.addItem(item)
        }
        let lines = menuItem("Als eine Zeile kopieren", #selector(toggleLines))
        lines.state = singleLine ? .on : .off
        menu.addItem(lines)
        menu.addItem(.separator())
        let login = menuItem("Bei Anmeldung starten", #selector(toggleLogin), tag: 100)
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        let approval = menuItem("Anmeldeobjekte öffnen …", #selector(openLoginSettings), tag: 101)
        approval.isHidden = SMAppService.mainApp.status != .requiresApproval
        menu.addItem(approval)
        menu.addItem(menuItem("Einrichtung und Kurzbefehl …", #selector(showWelcome)))
        menu.addItem(menuItem("ClipOCR beenden", #selector(quit)))
        status.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        menu.item(withTag: 100)?.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.item(withTag: 101)?.isHidden = SMAppService.mainApp.status != .requiresApproval
    }

    @objc func takeRegion() {
        guard !selecting else { return }
        if recognition.isRecognizing { cancelRecognition() }
        if setup?.step == .access {
            refreshSetup()
            if setup?.step == .access { showWelcome(); return }
        }
        let trial = setup?.step == .test ? setup : nil
        let version = NSPasteboard.general.changeCount
        if let trial {
            guard CGPreflightScreenCaptureAccess() else { refreshSetup(); return }
            trial.issue = nil
            trial.activity = .selecting
            welcome?.makeKeyAndOrderFront(nil)
        }
        selecting = true
        setStatus("Bereich auswählen", symbol: "viewfinder")
        rebuildMenu()
        capture.begin { [weak self] result in
            guard let self else { return }
            self.selecting = false
            if let trial, self.setup !== trial { self.finish(); return }
            if case .success(let data?) = result {
                self.process(data, clipboardVersion: version, trial: trial)
                return
            }
            trial?.activity = nil
            self.finish()
            let denied = !CGPreflightScreenCaptureAccess()
            if let trial {
                self.refreshSetup()
                if !denied, case .failure = result {
                    trial.issue = "Der Ausschnitt konnte nicht gelesen werden. Versuche es erneut."
                }
            } else if denied {
                self.showError(OCRFailure.screenAccess, screenAccess: true)
            } else if case .failure(let error) = result {
                self.showError(error)
            } else {
                self.setStatus("Abgebrochen")
            }
        }
    }

    @objc private func fromClipboard() {
        guard !busy else { return }
        let pasteboard = NSPasteboard.general
        let version = pasteboard.changeCount
        let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
            ?? autoreleasepool { NSImage(pasteboard: pasteboard)?.tiffRepresentation }
        guard let data else {
            showError(NSError(domain: "ClipOCR", code: 2, userInfo: [NSLocalizedDescriptionKey: "Die Zwischenablage enthält kein Bild. Kopiere zuerst einen Screenshot oder ein Bild."])); return
        }
        process(data, clipboardVersion: version)
    }

    private func process(_ data: Data, clipboardVersion: Int, trial: SetupModel? = nil) {
        trial?.activity = .recognizing
        setStatus("Text wird erkannt …", symbol: "ellipsis.circle")
        recognition.recognize(data, mode: trial == nil ? mode : .technical, onSlow: { [weak self] in
            self?.status.button?.imagePosition = .imageLeading
            self?.status.button?.title = "Liest Text …"
        }) { [weak self, singleLine] result in
            guard let self else { return }
            if let trial {
                trial.activity = nil
                self.finish()
                guard self.setup === trial else { return }
                switch result {
                case .success(let result):
                    if trial.copySample(result.text, to: .general, version: clipboardVersion) {
                        self.lastText = SetupModel.sample
                        self.feedback("Text kopiert")
                        self.rebuildMenu()
                    }
                case .failure(let error):
                    trial.issue = error.localizedDescription
                }
                return
            }
            switch result {
            case .success(let result):
                self.lastText = result.text
                self.finish()
                self.copyText(singleLine: singleLine, ifUnchangedSince: clipboardVersion)
            case .failure(let error):
                self.finish()
                self.showError(error)
            }
        }
        rebuildMenu()
    }

    @objc private func cancelRecognition() {
        recognition.cancel()
        setup?.activity = nil
        finish()
        setStatus("Abgebrochen")
    }

    private func finish() { setStatus("Bereit"); rebuildMenu() }
    private func copyText(singleLine: Bool, ifUnchangedSince version: Int? = nil) {
        do {
            try copyRecognizedText(formattedText(lastText, singleLine: singleLine), to: .general, ifUnchangedSince: version)
            feedback("Text kopiert")
        } catch { showError(error) }
    }
    @objc private func copyLast() { copyText(singleLine: singleLine) }
    @objc private func changeMode(_ item: NSMenuItem) { UserDefaults.standard.set(item.tag, forKey: "mode"); rebuildMenu() }
    @objc private func toggleLines() { UserDefaults.standard.set(!singleLine, forKey: "singleLine"); rebuildMenu() }
    private var loginStatus: SetupModel.Login {
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .requiresApproval: return .pending
        default: return .off
        }
    }

    private func setLogin(_ enabled: Bool) throws -> SetupModel.Login {
        if enabled && loginStatus == .off {
            try SMAppService.mainApp.register()
        } else if !enabled && loginStatus != .off {
            try SMAppService.mainApp.unregister()
        }
        return loginStatus
    }

    @objc private func toggleLogin() {
        do { _ = try setLogin(loginStatus == .off) }
        catch { showError(error, title: "Autostart konnte nicht geändert werden") }
        refreshSetup()
        rebuildMenu()
    }

    private func applyOptions() {
        setup?.apply(register: keys.register, setLogin: setLogin, access: CGPreflightScreenCaptureAccess())
        setStatus("Bereit")
        rebuildMenu()
    }

    @objc private func openLoginSettings() { SMAppService.openSystemSettingsLoginItems() }

    func applicationDidBecomeActive(_ notification: Notification) { refreshSetup() }
    func windowDidBecomeKey(_ notification: Notification) { refreshSetup() }

    private func refreshSetup() {
        setup?.refresh(access: CGPreflightScreenCaptureAccess(), login: loginStatus)
    }

    func windowWillClose(_ notification: Notification) {
        if setup?.testing == true { capture.dismiss(); recognition.cancel() }
        setup = nil
        welcome = nil
        if !busy { finish() }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func showError(_ error: Error, title: String = "Text konnte nicht kopiert werden", screenAccess: Bool = false) {
        setStatus("\(error.localizedDescription)", symbol: "exclamationmark.circle")
        let alert = NSAlert()
        alert.messageText = screenAccess ? "Bildschirm konnte nicht aufgenommen werden" : title
        alert.informativeText = screenAccess ? "\(error.localizedDescription)\n\nErlaube ClipOCR die Bildschirmaufnahme und starte die App neu. Ist der Zugriff bereits aktiviert, entferne den alten Eintrag und füge ClipOCR erneut hinzu." : error.localizedDescription
        alert.addButton(withTitle: screenAccess ? "Systemeinstellungen öffnen" : "Schließen")
        if screenAccess { alert.addButton(withTitle: "Schließen") }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn && screenAccess {
            showWelcome()
            requestScreenAccess()
        }
    }

    private func requestScreenAccess() {
        // Request once the user clicks, so macOS lists the actual app in Settings.
        if CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() {
            refreshSetup()
            return
        }
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        if !NSWorkspace.shared.open(url) {
            setup?.issue = "Öffne in den Systemeinstellungen „Datenschutz & Sicherheit“."
        }
    }

    private func checkScreenAccess() {
        refreshSetup()
        if setup?.step == .access {
            setup?.issue = "Kein Zugriff. Starte ClipOCR neu. Ist der Schalter schon an, entferne den Eintrag und füge die App erneut hinzu."
        }
    }

    @objc private func showWelcome() {
        guard !busy else { return }
        if let welcome {
            NSApp.activate(ignoringOtherApps: true)
            welcome.makeKeyAndOrderFront(nil)
            return
        }
        let model = SetupModel(defaults: .standard, login: loginStatus,
                               access: CGPreflightScreenCaptureAccess(), conflict: keys.current == nil)
        let view = SetupView(model: model,
                             apply: { [weak self] in self?.applyOptions() },
                             openLogin: { [weak self] in self?.openLoginSettings() },
                             requestAccess: { [weak self] in self?.requestScreenAccess() },
                             checkAccess: { [weak self] in self?.checkScreenAccess() },
                             selectRegion: { [weak self] in self?.takeRegion() },
                             close: { [weak self] in self?.welcome?.close() })
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: SetupView.size),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "ClipOCR einrichten"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: view)
        window.center()
        setup = model
        welcome = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        keys.stop()
        capture.dismiss()
        recognition.cancel()
    }
}
