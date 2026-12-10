import Foundation
import AppKit

// Translations live in Localization/<language>.lproj/Localizable.strings and are copied into the app
// by build.sh. Text("…") and other SwiftUI labels look their words up by themselves. Everything that
// is built as a plain String (log lines, summaries, labels returned from functions) goes through L.

/// The translation of a piece of text written in the code. Interpolated values keep their place.
func L(_ key: String.LocalizationValue) -> String { String(localized: key) }

/// The translation of text that is only known when the app runs: a printf-style format, an ink
/// name, a built-in theme name. These keys are listed by hand in Localization/extra-keys.txt.
func LF(_ key: String) -> String { Bundle.main.localizedString(forKey: key, value: key, table: nil) }

/// The languages the app is translated into, for the picker in Settings.
enum AppLanguage {
    /// (code, name in its own language). "" follows the Mac's language.
    static let all: [(code: String, name: String)] = [
        ("en", "English"),
        ("es", "Español (México)"),
        ("fr", "Français"),
        ("zh-Hans", "中文（简体）"),
    ]

    /// The language picked in Settings, or "" when the app follows the Mac.
    static var chosen: String {
        get {
            // Only the app's own setting counts, not the system-wide language list.
            let own = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
            return (own?["AppleLanguages"] as? [String])?.first ?? ""
        }
        set {
            if newValue.isEmpty {
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            } else {
                UserDefaults.standard.set([newValue], forKey: "AppleLanguages")
            }
        }
    }

    /// What the setting was when the app opened. A different value now means a reopen is pending.
    static let launched: String = chosen

    /// Opens a fresh copy of the app and closes this one, so a new language takes effect.
    static func relaunch() {
        UserDefaults.standard.synchronize()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-n", Bundle.main.bundlePath]
        try? p.run()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
    }
}
