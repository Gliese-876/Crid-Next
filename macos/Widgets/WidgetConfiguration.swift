import AppIntents
import Foundation

extension WeekLayout {
    var title: LocalizedStringResource {
        let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.main.bundleURL)
        switch self {
        case .automatic: return LocalizedStringResource("Automatic", bundle: bundle)
        case .rows: return LocalizedStringResource("One day per row", bundle: bundle)
        case .columns: return LocalizedStringResource("One day per column", bundle: bundle)
        }
    }
}

// macOS 27.2 can resolve a saved AppEnum to its default when delivering a
// timeline. Keep the original identifiers and localize only the menu labels.
struct WeekLayoutOptions: DynamicOptionsProvider {
    func results() async throws -> IntentItemCollection<String> {
        let items = WeekLayout.allCases.map { IntentItem($0.rawValue, title: $0.title) }
        return IntentItemCollection(sections: [IntentItemSection(items: items)])
    }
}

enum WidgetAppearance: String, CaseIterable {
    case automatic, app, light, dark

    var title: LocalizedStringResource {
        let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.main.bundleURL)
        switch self {
        case .automatic: return LocalizedStringResource("Follow System", bundle: bundle)
        case .app: return LocalizedStringResource("Follow App", bundle: bundle)
        case .light: return LocalizedStringResource("Light", bundle: bundle)
        case .dark: return LocalizedStringResource("Dark", bundle: bundle)
        }
    }
}

struct WidgetAppearanceOptions: DynamicOptionsProvider {
    func results() async throws -> IntentItemCollection<String> {
        let items = WidgetAppearance.allCases.map { IntentItem($0.rawValue, title: $0.title) }
        return IntentItemCollection(sections: [IntentItemSection(items: items)])
    }
}

@available(macOS 14, *)
protocol WidgetPreferences: WidgetConfigurationIntent {
    var appearance: String { get }
    func weekLayout(for mode: ScheduleWidgetMode) -> WeekLayout
}

@available(macOS 26, *)
struct DeskConfiguration: WidgetPreferences {
    static let title: LocalizedStringResource = "Timetable Appearance"
    @Parameter(title: "Appearance", default: "automatic", optionsProvider: WidgetAppearanceOptions())
    var appearance: String

    func weekLayout(for mode: ScheduleWidgetMode) -> WeekLayout { .automatic }
}

// This intent keeps the saved week layout and appearance identifiers.
@available(macOS 26, *)
struct ScheduleConfiguration: WidgetPreferences {
    static let title: LocalizedStringResource = "Timetable Appearance"
    @Parameter(title: "Appearance", default: "automatic", optionsProvider: WidgetAppearanceOptions())
    var appearance: String

    // Existing widgets have no layout field. A missing value must be valid.
    @Parameter(title: "Week Layout", default: "automatic", optionsProvider: WeekLayoutOptions())
    var layout: String?

    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .oneOf, [.systemLarge, .systemExtraLarge]) {
            Summary {
                \.$appearance
                \.$layout
            }
        } otherwise: {
            Summary { \.$appearance }
        }
    }

    func weekLayout(for mode: ScheduleWidgetMode) -> WeekLayout {
        // The large Today widget shares a family with the week widget.
        guard mode == .week, let layout else { return .automatic }
        return WeekLayout(rawValue: layout) ?? .automatic
    }
}

@available(macOS 14, *)
extension WidgetPreferences {
    func effective(_ source: WidgetInterface) -> WidgetInterface {
        var result = source
        switch WidgetAppearance(rawValue: appearance) ?? .automatic {
        case .automatic: result.appearance = .system
        case .app: break
        case .light: result.appearance = .light
        case .dark: result.appearance = .dark
        }
        return result
    }
}

@available(macOS 26, *)
struct BrowseMonth: AppIntent {
    static let title: LocalizedStringResource = "Browse Calendar"
    static let isDiscoverable = false

    @Parameter(title: "Date") var target: String
    @Parameter(title: "Wide") var wide: Bool

    init() {}

    init(date: Date?, wide: Bool) {
        self.target = date.map { ScheduleDate.format($0, calendar: ScheduleDate.calendar(in: .current)) } ?? ""
        self.wide = wide
    }

    static func key(wide: Bool) -> String { wide ? "calendar.detail" : "calendar.grid" }

    func perform() async throws -> some IntentResult {
        let calendar = ScheduleDate.calendar(in: .current)
        let saved = ScheduleDate.parse(target, calendar: calendar).map {
            MonthSelection(on: .now, target: $0, calendar: calendar).stored
        }
        UserDefaults.standard.set(saved, forKey: Self.key(wide: wide))
        return .result()
    }
}
