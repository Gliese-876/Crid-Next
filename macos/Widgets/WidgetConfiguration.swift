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

// All three widgets shipped with this intent in 2.3.0. Changing its identity
// prevents WidgetKit from delivering saved configurations to the provider.
@available(macOS 26, *)
struct ScheduleConfiguration: WidgetConfigurationIntent {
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
