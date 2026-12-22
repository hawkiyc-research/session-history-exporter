import Foundation
import Observation
import os

/// Languages the app's own text is written in.
public enum AppLanguage: String, CaseIterable, Sendable, Identifiable {
    case english = "en" // first: used when no preferred language matches
    case traditionalChinese = "zh-Hant"
    case spanish = "es"
    case german = "de"
    case french = "fr"
    case japanese = "ja"
    case korean = "ko"

    public var id: String { rawValue }

    /// The language's name written in that language, as language pickers usually show it.
    public var nativeName: String {
        switch self {
        case .english: "English"
        case .traditionalChinese: "繁體中文"
        case .spanish: "Español"
        case .german: "Deutsch"
        case .french: "Français"
        case .japanese: "日本語"
        case .korean: "한국어"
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

/// Returns the text in the current language. Chinese and English sit side by side at each
/// call site; the other languages are looked up in `Translations.table` by the English text
/// and fall back to English.
public func tr(_ zh: String, _ en: TranslatableText) -> String {
    let language: KeyPath<Translation, String>
    switch AppLanguage.current {
    case .traditionalChinese: return zh
    case .english: return en.text
    case .spanish: language = \.es
    case .german: language = \.de
    case .french: language = \.fr
    case .japanese: language = \.ja
    case .korean: language = \.ko
    }
    return en.filling(Translations.table[en.key]?[keyPath: language])
}

/// An English text that remembers which parts were inserted, so that a translation can put
/// them in another order: `"\(3) of \(5) selected"` has the key `"{1} of {2} selected"`.
public struct TranslatableText: ExpressibleByStringInterpolation, Sendable {
    /// The finished English text.
    let text: String
    /// The text with `{1}`, `{2}`, … in place of the inserted values.
    let key: String
    private let values: [String]

    public init(stringLiteral value: String) {
        text = value
        key = value
        values = []
    }

    public init(stringInterpolation: StringInterpolation) {
        text = stringInterpolation.text
        key = stringInterpolation.key
        values = stringInterpolation.values
    }

    public struct StringInterpolation: StringInterpolationProtocol {
        fileprivate var text = ""
        fileprivate var key = ""
        fileprivate var values: [String] = []

        public init(literalCapacity: Int, interpolationCount: Int) {}

        public mutating func appendLiteral(_ literal: String) {
            text += literal
            key += literal
        }

        public mutating func appendInterpolation<Value>(_ value: Value) {
            values.append(String(describing: value))
            text += values[values.count - 1]
            key += "{\(values.count)}"
        }
    }

    /// Puts the values into a translation; English when there is no translation. Inserted
    /// values are not scanned, so a value that itself contains `{1}` stays as it is.
    func filling(_ translation: String?) -> String {
        guard let translation else { return text }
        guard !values.isEmpty else { return translation }
        var result = ""
        var rest = Substring(translation)
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            result += rest[..<open]
            if let number = Int(rest[rest.index(after: open)..<close]), values.indices.contains(number - 1) {
                result += values[number - 1]
            } else {
                result += rest[open...close]
            }
            rest = rest[rest.index(after: close)...]
        }
        return result + rest
    }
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
