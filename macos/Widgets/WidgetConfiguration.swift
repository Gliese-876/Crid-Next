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

// macOS 27.2 can pass the default AppEnum to the provider even when the saved
// value is "columns". Preserve the same identifiers and localize only the menu.
struct WeekLayoutOptions: DynamicOptionsProvider {
    func results() async throws -> IntentItemCollection<String> {
        let items = WeekLayout.allCases.map { IntentItem($0.rawValue, title: $0.title) }
        return IntentItemCollection(sections: [IntentItemSection(items: items)])
    }
}

enum WidgetAppearance: String, AppEnum {
    case automatic, app, light, dark

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Appearance"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .automatic: "Follow System", .app: "Follow App", .light: "Light", .dark: "Dark"
    ]
}

// All three widgets shipped with this intent in 2.3.0. Changing its identity
// prevents WidgetKit from delivering saved configurations to the provider.
@available(macOS 26, *)
struct ScheduleConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Timetable Appearance"
    @Parameter(title: "Appearance", default: .automatic)
    var appearance: WidgetAppearance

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
        switch appearance {
        case .automatic: result.appearance = .system
        case .app: break
        case .light: result.appearance = .light
        case .dark: result.appearance = .dark
        }
        return result
    }
}
