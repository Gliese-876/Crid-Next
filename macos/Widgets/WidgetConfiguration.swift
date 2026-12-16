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

protocol ScheduleOptions {
    var appearance: WidgetAppearance { get }
    var weekLayout: WeekLayout { get }
}

@available(macOS 14, *)
struct ScheduleConfiguration: WidgetConfigurationIntent, ScheduleOptions {
    static let title: LocalizedStringResource = "Timetable Appearance"
    @Parameter(title: "Appearance", default: .automatic)
    var appearance: WidgetAppearance

    var weekLayout: WeekLayout { .automatic }
}

// Today also supports .systemLarge, so the family alone cannot identify a week widget.
@available(macOS 26, *)
struct WeekConfiguration: WidgetConfigurationIntent, ScheduleOptions {
    static let title: LocalizedStringResource = "Week Timetable"
    @Parameter(title: "Appearance", default: .automatic)
    var appearance: WidgetAppearance

    @Parameter(title: "Layout", default: "automatic", optionsProvider: WeekLayoutOptions())
    var layout: String

    var weekLayout: WeekLayout { WeekLayout(rawValue: layout) ?? .automatic }
}

extension ScheduleOptions {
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
