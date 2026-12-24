import SwiftUI
import ZabuCore

/// The language of the app, kept where System Settings keeps it too, so both always agree.
struct AppLanguage {
    private static let key = "AppleLanguages"
    var defaults = UserDefaults.standard
    var domain = Bundle.main.bundleIdentifier ?? "dev.zabu.Zabu"

    /// Nil when the app follows the Mac.
    var chosen: Language? {
        // Asking `defaults` directly would also find the languages of the Mac.
        (defaults.persistentDomain(forName: domain)?[Self.key] as? [String]).map(Language.best)
    }

    func choose(_ language: Language?) {
        if let language { defaults.set([language.rawValue], forKey: Self.key) } else { defaults.removeObject(forKey: Self.key) }
    }

    /// What the app will speak after it was reopened.
    var next: Language {
        let ofTheMac = CFPreferencesCopyValue(
            Self.key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return chosen ?? .best(of: ofTheMac as? [String] ?? [])
    }

    /// A new copy has to wait until this one has given the mic key back.
    @MainActor static func reopen() {
        let waiting = Process()
        waiting.executableURL = URL(filePath: "/bin/sh")
        waiting.arguments = [
            "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$2\"", "sh",
            String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath,
        ]
        guard (try? waiting.run()) != nil else { return }
        NSApp.terminate(nil)
    }
}

struct LanguagePicker: View {
    let canReopen: Bool
    private let setting = AppLanguage()
    @State private var chosen: Language?

    init(canReopen: Bool) {
        self.canReopen = canReopen
        _chosen = State(initialValue: setting.chosen)
    }

    var body: some View {
        Section("ภาษา / Language") {
            Picker(L("ภาษาของ Zabu", "Zabu's language"), selection: $chosen) {
                Text(L("ตามเครื่อง", "Same as this Mac")).tag(Language?.none)
                Text("ไทย").tag(Language?.some(.thai))
                Text("English").tag(Language?.some(.english))
            }
            .onChange(of: chosen) { setting.choose(chosen) }
            if setting.next != Language.current {
                LabeledContent(L("มีผลเมื่อเปิด Zabu ใหม่", "Applies after reopening Zabu")) {
                    Button(L("เปิดใหม่ตอนนี้", "Reopen now")) { AppLanguage.reopen() }.disabled(!canReopen)
                }
            }
        }
    }
}
