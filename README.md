<img src="Resources/AppIcon.png" alt="" width="88" align="right">

# ClipOCR

Kopiere Text aus Screenshots, pausierten Videos und eingescannten PDFs. ClipOCR erkennt Deutsch und Englisch direkt auf deinem Mac.

**[ClipOCR für macOS herunterladen](../../releases/latest/download/ClipOCR-macOS-arm64.zip)**

Für Macs mit Apple Silicon und macOS 14 oder neuer.

## Erste Schritte

1. Entpacke die ZIP-Datei, ziehe **ClipOCR** in den Ordner **Programme** und öffne die App.
2. Wähle dein Tastenkürzel und entscheide, ob ClipOCR bei der Anmeldung starten soll.
3. Erlaube ClipOCR die Bildschirmaufnahme. Die App öffnet die passenden Systemeinstellungen und führt dich durch einen kurzen Kopiertest.

Die App ist nicht von Apple notarisiert. [Warum macOS den Start blockieren kann](https://support.apple.com/de-de/102445)

## Text kopieren

Drücke dein Tastenkürzel (standardmäßig **⌘⌥⇧O**) und ziehe einen Rahmen um den Text. Sobald das Häkchen in der Menüleiste erscheint, kannst du den Text mit **⌘V** einfügen. **Esc** bricht die Auswahl ab.

<img src="docs/setup.png" width="48%" alt="Kurzbefehl und Autostart wählen"> <img src="docs/test.png" width="48%" alt="Kopiertest mit dem Text München 42">

Über das ClipOCR-Symbol in der Menüleiste kannst du das Kürzel ändern, Text aus einem kopierten Bild lesen oder den letzten Text erneut kopieren.

## Datenschutz

ClipOCR verarbeitet den Ausschnitt lokal und löscht die Bilddatei nach dem Einlesen. Die App nimmt keinen Ton auf und sendet weder Bilder noch Text an einen Server.

<details>
<summary>Aus dem Quellcode installieren</summary>

Mit den Xcode Command Line Tools kannst du im Projektordner `zsh build.sh` ausführen. Ziehe anschließend `build/ClipOCR.app` in den Ordner **Programme**.

</details>

[MIT-Lizenz](LICENSE)
