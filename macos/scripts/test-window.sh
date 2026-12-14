#!/bin/bash
# Compile the window with only temporary storage. Run from a Mac desktop with Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/crid-window.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
app="$work/WindowJourney.app/Contents"
src="$work/Sources"
mkdir -p "$app/MacOS" "$src"
cp App/*.swift Shared/*.swift "$src/"
plist="$app/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleIdentifier -string cn.crid.next.windowTests "$plist"
plutil -insert CFBundleExecutable -string WindowJourney "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert LSUIElement -bool true "$plist"

# Do not compile any reader for app data, shared containers or personal calendars.
sed -i '' -e '/^    static func forApp()/,/^    }/d' -e '/^    static func loadActive()/,/^    }/d' \
    -e '/^    private static func sharedStorage()/,/^    }/d' \
    -e '/^    private static let localWidgetSnapshotURL:/,/^    }()/c\
    private static var localWidgetSnapshotURL: URL? { WindowJourney.snapshot }
' "$src/TimetableStorage.swift"
sed '/^struct ScheduleWidgetTimeline:/,/^}/d' Widgets/ScheduleWidgetTimeline.swift > "$src/WidgetSchedule.swift"
sed -i '' '/^    static func refresh(/,$d' "$src/HolidayUpdate.swift"
echo '}' >> "$src/HolidayUpdate.swift"
cp scripts/calendar-checks/MockEventKit.swift "$src"
sed -i '' '/^import EventKit$/d' "$src/"*.swift
sed -i '' '/\.EKEventStoreChanged))/,+2d' "$src/CridNextApp.swift"
sed -i '' -e 's/URL.applicationSupportDirectory/WindowJourney.directory/g' \
    -e '/UserDefaults.standard.set(id, forKey: Self.sourceKey)/d' \
    -e 's/var sourceID = UserDefaults.standard.string(forKey: sourceKey) ?? ""/var sourceID = ""/' "$src/CalendarIntegration.swift"
sed -i '' -e 's/TimetableStorage.forApp()/WindowJourney.isolatedStore()/g' \
    -e 's/WidgetCenter.shared.reloadAllTimelines()/()/g' \
    -e '/^    func checkHolidays(/,/^    }/c\
    func checkHolidays(manual: Bool = false, ignoreAge: Bool = false) {}
' -e 's/at instant: Date = .now/at instant: Date = WindowJourney.now/' \
    -e 's/let now = Date()/let now = WindowJourney.now/g' "$src/TimetableLibrary.swift"
sed -i '' 's/\.accessibilityReduceMotion/.journeyReduceMotion/g' "$src/WeekSheet.swift" "$src/CridNextApp.swift"
sed -i '' -e '/private var library = TimetableLibrary()/a\
    @State private var journey = WindowJourney()
' -e '/\.frame(minWidth: 920,/a\
                .environment(\\.journeyReduceMotion, journey.reduced)\
                .task { await journey.run(library) }
' -e '/^        \.defaultSize(width: 1120/i\
        .defaultLaunchBehavior(.presented)
' "$src/CridNextApp.swift"
grep -q 'await journey.run(library)' "$src/CridNextApp.swift"
cp scripts/WindowJourney.swift "$src"
if grep -Eq 'forApp\(|loadActive\(|containerURL|applicationSupportDirectory|getpwuid_r|WidgetCenter\.shared|import EventKit' "$src"/*.swift; then
    echo 'Test isolation failed. Check storage and calendar dependencies.' >&2
    exit 1
fi
# Support standalone Swift toolchains without SwiftUIMacros.
printf '%s\n' 'import SwiftUI' 'typealias LocalState<Value> = SwiftUI.State<Value>' > "$src/LocalState.swift"
sed -i '' 's/@State /@LocalState /g' "$src/"*.swift
xcrun --sdk macosx swiftc -swift-version 6 -parse-as-library -target "$(uname -m)-apple-macos26.0" \
    -module-cache-path "${CLANG_MODULE_CACHE_PATH:-$work/Modules}" -module-name WindowJourney Import/*.swift Paging/*.swift \
    "$src"/*.swift -o "$app/MacOS/WindowJourney"
if otool -L "$app/MacOS/WindowJourney" | grep 'EventKit.framework'; then
    echo 'Window test unexpectedly linked EventKit.' >&2
    exit 1
fi
codesign -s - "$work/WindowJourney.app"
"$app/MacOS/WindowJourney" -AppleLanguages '(en)'
