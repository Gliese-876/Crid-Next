// swift-tools-version: 6.0
import Foundation
import PackageDescription

let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let buildDirectories = ["build", "DerivedData"].filter {
    FileManager.default.fileExists(atPath: directory.appending(path: $0).path)
}

let package = Package(
    name: "CridNextCoreChecks",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "CridNextCoreChecks",
            path: ".",
            exclude: [
                "App", "Configuration", "CridNext.xcodeproj", "scripts", "README.md",
                "Widgets/AgendaWidgetViews.swift", "Widgets/CridNextWidgets.swift",
                "Widgets/WeekWidgetView.swift", "Widgets/DeskWidgetViews.swift", "Widgets/MonthWidgetView.swift",
                "Widgets/WidgetStyle.swift", "Widgets/Resources", "Widgets/CridNextWidget.icns"
            ] + buildDirectories,
            sources: [
                "Shared", "Import", "Paging", "Tests",
                "Widgets/ScheduleWidgetTimeline.swift", "Widgets/DeskSchedule.swift", "Widgets/WeekGrid.swift", "Widgets/WidgetConfiguration.swift"
            ]
        )
    ]
)
