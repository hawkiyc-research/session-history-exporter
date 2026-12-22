import Foundation
import Observation
import SessionHistoryCore

/// The interface language the user picked in Settings.
public enum LanguagePreference: String, CaseIterable, Identifiable, Sendable {
    case system
    case traditionalChinese
    case english
    case spanish
    case german
    case french
    case japanese
    case korean

    public var id: String { rawValue }

    /// The language picked explicitly, or nil to follow the system.
    var fixedLanguage: AppLanguage? {
        switch self {
        case .system: nil
        case .traditionalChinese: .traditionalChinese
        case .english: .english
        case .spanish: .spanish
        case .german: .german
        case .french: .french
        case .japanese: .japanese
        case .korean: .korean
        }
    }
}

/// Owns the interface-language choice for the whole app (one instance: the language is
/// app-wide and the Settings window and the main window must agree on it).
///
/// Text drawn by the app switches as soon as the choice changes. Menu bar items and other
/// text supplied by macOS follow the language the app was started in, so the choice is
/// also stored as this app's `AppleLanguages`, which macOS reads at the next launch.
@MainActor
@Observable
public final class LanguageSettings {
    public static let shared = LanguageSettings()

    private static let preferenceKey = "interfaceLanguage"
    private static let appleLanguagesKey = "AppleLanguages"

    @ObservationIgnored private let defaults: UserDefaults

    /// The language macOS used for its own menus when the app started.
    public let launchLanguage: AppLanguage

    public var preference: LanguagePreference {
        didSet { apply() }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.string(forKey: Self.preferenceKey).flatMap(LanguagePreference.init(rawValue:))
        preference = saved ?? .system
        launchLanguage = Self.resolve(saved ?? .system)
        AppLanguage.current = launchLanguage
    }

    /// Applies the saved choice; call once at launch before any text is shown.
    public static func prepare() {
        _ = shared
    }

    /// The language the app's own text uses now.
    public var language: AppLanguage { AppLanguage.current }

    /// What following the system would give right now.
    public var systemLanguage: AppLanguage {
        AppLanguage.matching(AppLanguage.systemPreferredLanguages)
    }

    /// True when macOS menus still show the language the app started with.
    public var needsRelaunchForMenus: Bool { language != launchLanguage }

    private func apply() {
        defaults.set(preference.rawValue, forKey: Self.preferenceKey)
        if let fixed = preference.fixedLanguage {
            defaults.set([fixed.rawValue], forKey: Self.appleLanguagesKey)
        } else {
            defaults.removeObject(forKey: Self.appleLanguagesKey)
        }
        AppLanguage.current = Self.resolve(preference)
    }

    private static func resolve(_ preference: LanguagePreference) -> AppLanguage {
        preference.fixedLanguage ?? AppLanguage.matching(AppLanguage.systemPreferredLanguages)
    }
}
