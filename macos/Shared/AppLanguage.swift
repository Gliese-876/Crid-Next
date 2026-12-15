import Foundation

enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case system
    case simplified = "zh-Hans"
    case traditional = "zh-Hant"
    case english = "en"

    var locale: Locale { self == .system ? .autoupdatingCurrent : Locale(identifier: rawValue) }
    static var selected: Self {
        UserDefaults.standard.string(forKey: "interfaceLanguage").flatMap(Self.init(rawValue:)) ?? .system
    }
}

extension String {
    /// SwiftUI reads the environment locale, while strings created for AppKit,
    /// exported documents and notifications need the matching resource bundle.
    init(crid key: String.LocalizationValue, language: AppLanguage = .selected) {
        let bundle: Bundle
        if language != .system, let url = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"),
           let localized = Bundle(url: url) { bundle = localized }
        else { bundle = .main }
        self.init(localized: key, bundle: bundle, locale: language.locale)
    }
}

enum AppAppearance: String, Codable, Sendable {
    static let defaultsKey = "appAppearance"
    case system, light, dark

    static func load(from defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .system
    }
}

struct WidgetInterface: Codable, Equatable, Sendable {
    var appearance: AppAppearance = .system
    var language: AppLanguage = .system
}
