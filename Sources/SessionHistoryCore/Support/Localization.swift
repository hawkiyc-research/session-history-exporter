import Foundation
import Observation
import os

/// Languages the app's own text is written in.
public enum AppLanguage: String, CaseIterable, Sendable, Identifiable {
    case english = "en"
    case traditionalChinese = "zh-Hant"

    public var id: String { rawValue }

    /// The language's name written in that language, as language pickers usually show it.
    public var nativeName: String {
        switch self {
        case .english: "English"
        case .traditionalChinese: "繁體中文"
        }
    }

    /// The user's formatting preferences (region, 24-hour clock) with this language.
    public var locale: Locale {
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(identifier: rawValue)
        return Locale(components: components)
    }

    /// The language used for text produced from now on. The app sets it from the user's
    /// choice; tests and command-line tools get Traditional Chinese unless they set it.
    ///
    /// Reading it inside a SwiftUI body registers an Observation dependency, so views
    /// that show text through `tr(_:_:)` redraw when it changes.
    public static var current: AppLanguage {
        get { override ?? store.value }
        set { store.value = newValue }
    }

    /// Per-task override that wins over `current`; lets tests pick a language without
    /// changing it for tests running in parallel.
    @TaskLocal public static var override: AppLanguage?

    private static let store = LanguageStore()

    /// The best match for a list of preferred languages, picked by the same rules macOS
    /// uses to choose an app localization; English when nothing matches.
    public static func matching(_ preferredLanguages: [String]) -> AppLanguage {
        let available = allCases.map(\.rawValue)
        let best = Bundle.preferredLocalizations(from: available, forPreferences: preferredLanguages).first
        return best.flatMap(AppLanguage.init(rawValue:)) ?? .english
    }

    /// The system-wide preferred languages, ignoring a language chosen for this app only.
    public static var systemPreferredLanguages: [String] {
        let global = CFPreferencesCopyValue(
            "AppleLanguages" as CFString, kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        )
        return global as? [String] ?? Locale.preferredLanguages
    }
}

/// Returns `zh` or `en` for the current language. Both versions of a text sit side by
/// side at each call site, so a change to one is easy to carry over to the other.
public func tr(_ zh: String, _ en: String) -> String {
    AppLanguage.current == .english ? en : zh
}

/// Thread-safe storage for the current language that also reports reads and writes to
/// Observation.
private final class LanguageStore: Observable, Sendable {
    private let registrar = ObservationRegistrar()
    private let lock = OSAllocatedUnfairLock(initialState: AppLanguage.traditionalChinese)

    var value: AppLanguage {
        get {
            registrar.access(self, keyPath: \.value)
            return lock.withLock { $0 }
        }
        set {
            guard newValue != lock.withLock({ $0 }) else { return }
            registrar.withMutation(of: self, keyPath: \.value) {
                lock.withLock { $0 = newValue }
            }
        }
    }
}
