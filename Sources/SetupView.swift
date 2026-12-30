import SwiftUI

struct SetupView: View {
    static let size = CGSize(width: 504, height: 448)
    @ObservedObject var model: SetupModel
    let apply: () -> Void
    let openLogin: () -> Void
    let requestAccess: () -> Void
    let checkAccess: () -> Void
    let selectRegion: () -> Void
    let close: () -> Void

    private var heading: String {
        switch model.step {
        case .options: return "Bildschirmtext kopieren"
        case .access: return "Bildschirmzugriff erlauben"
        case .test: return "Kopiere den Beispieltext"
        case .complete: return "Text kopiert"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable().frame(width: 92, height: 92)
                .accessibilityHidden(true)
            Text(heading)
                .font(.system(size: 25, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 8)
            VStack(spacing: 20) {
                switch model.step {
                case .options: options
                case .access: access
                case .test: test
                case .complete:
                    Text("„\(SetupModel.sample)“ liegt in der Zwischenablage.\nMit ⌘V kannst du den Text jetzt einfügen.")
                    Text("ClipOCR bleibt in der Menüleiste. Dort kannst du das Kürzel und den Autostart ändern.")
                }
                if let issue = model.issue {
                    Text(issue).font(.system(size: 13, weight: .medium))
                }
            }
            .font(.system(size: 14))
            .foregroundStyle(.primary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 12)
            Spacer(minLength: 16)
            HStack(spacing: 12) {
                if model.step != .complete {
                    Button("Später") { model.deferSetup(); close() }
                        .buttonStyle(.link)
                }
                Spacer()
                if model.step == .access || model.step == .test {
                    Button("Zurück") { model.back() }
                }
                switch model.step {
                case .options:
                    if model.loginPending {
                        Button("Anmeldeobjekte öffnen", action: openLogin).keyboardShortcut(.defaultAction)
                    } else {
                        Button("Weiter", action: apply).keyboardShortcut(.defaultAction)
                    }
                case .access:
                    Button("Einstellungen öffnen", action: requestAccess).keyboardShortcut(.defaultAction)
                case .test:
                    Button("Bereich auswählen", action: selectRegion).keyboardShortcut(.defaultAction)
                case .complete:
                    Button("Fertig", action: close).keyboardShortcut(.defaultAction)
                }
            }
            .disabled(model.testing)
            .controlSize(.large)
        }
        .padding(.horizontal, 36)
        .padding(.top, 16)
        .padding(.bottom, 28)
        .frame(width: Self.size.width, height: Self.size.height)
    }

    @ViewBuilder private var options: some View {
        Text("Mit dem Kurzbefehl wählst du einen Bereich aus.\nClipOCR erkennt den Text direkt auf deinem Mac.")
        VStack(spacing: 16) {
            HStack {
                Text("Kurzbefehl")
                Spacer()
                Picker("Kurzbefehl", selection: $model.shortcut) {
                    ForEach(Shortcut.allCases, id: \.self) { shortcut in
                        Text(shortcut.title + (shortcut == .recommended ? "  (empfohlen)" : ""))
                            .tag(shortcut)
                    }
                }
                .labelsHidden()
                .frame(width: 190)
                .onChange(of: model.shortcut) { _, _ in model.issue = nil }
            }
            HStack {
                Text("Bei Anmeldung starten")
                Spacer()
                Toggle("Bei Anmeldung starten", isOn: $model.wantsLogin)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .onChange(of: model.wantsLogin) { _, _ in model.issue = nil }
            }
        }
        .padding(.horizontal, 8)
        if model.loginPending {
            Text("Erlaube ClipOCR in den Anmeldeobjekten oder schalte den Autostart aus.")
        }
    }

    @ViewBuilder private var access: some View {
        Text("ClipOCR liest den Text im markierten Bereich.\nDie App nimmt keinen Ton auf.")
        Text("Aktiviere ClipOCR unter „Bildschirm- & Systemaudioaufnahme“. Falls macOS nachfragt, wähle „Beenden & erneut öffnen“.")
        Button("Zugriff erneut prüfen", action: checkAccess)
            .buttonStyle(.link)
            .foregroundStyle(Color.accentColor)
    }

    @ViewBuilder private var test: some View {
        Text("Drücke \(model.shortcut.title) und ziehe einen Rahmen um die Zeile.\nDer Test ersetzt den Inhalt der Zwischenablage.")
        SetupSample()
        switch model.activity {
        case .selecting: Text("Mit Esc kannst du die Auswahl abbrechen.")
        case .recognizing: Text("Text wird erkannt …")
        case nil: EmptyView()
        }
    }
}

struct SetupSample: View {
    var body: some View {
        Text(SetupModel.sample)
            .font(.system(size: 34, weight: .medium))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 92)
            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
    }
}
