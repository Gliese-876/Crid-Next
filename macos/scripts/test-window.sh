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
mkdir -p "$app/Resources"
xcrun actool --compile "$app/Resources" --platform macosx --target-device mac \
    --minimum-deployment-target 26.0 App/Artwork.xcassets >/dev/null
plist="$app/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleIdentifier -string cn.crid.next.windowTests "$plist"
plutil -insert CFBundleExecutable -string WindowJourney "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert LSUIElement -bool true "$plist"
cp Configuration/AppIcon.icns "$app/Resources/AppIcon.icns"
plutil -insert CFBundleIconFile -string AppIcon "$plist"

# Do not compile any reader for app data, shared containers or personal calendars.
sed -i '' -e '/^    static func forApp()/,/^    }/d' -e '/^    static func loadActive()/,/^    }/d' \
    -e '/^    private static func sharedStorage()/,/^    }/d' \
    -e '/^    private static let localWidgetSnapshotURL:/,/^    }()/c\
    private static var localWidgetSnapshotURL: URL? { WindowJourney.snapshot }
' "$src/TimetableStorage.swift"
cp Widgets/ScheduleWidgetTimeline.swift Widgets/DeskSchedule.swift "$src/"
sed -i '' -e '/^import EventKit/d' -e '/^    static var authorized:/,$d' "$src/HolidayUpdate.swift"
cat >> "$src/HolidayUpdate.swift" <<'SWIFT'
    static let authorized = false
    static func requestAccess() async -> Bool { false }
}
SWIFT
sed -i '' -e 's/TimetableStorage.forApp()/WindowJourney.isolatedStore()/g' \
    -e 's/WidgetCenter.shared.reloadAllTimelines()/()/g' \
    -e '/^    func checkHolidays(/,/^    }/c\
    func checkHolidays(manual: Bool = false, ignoreAge: Bool = false) {}
' -e 's/at instant: Date = .now/at instant: Date = WindowJourney.now/' \
    -e 's/let now = Date()/let now = WindowJourney.now/g' "$src/TimetableLibrary.swift"
sed -i '' 's/\.accessibilityReduceMotion/.journeyReduceMotion/g' "$src/WeekSheet.swift" "$src/CridNextApp.swift"
sed -i '' -e '/private var library = TimetableLibrary()/a\
    @State private var journey = WindowJourney()
' -e '/\.frame(minWidth: 820,/a\
                .environment(\\.journeyReduceMotion, journey.reduced)\
                .task { await journey.run(library) }
' -e '/^        \.defaultSize/i\
        .defaultLaunchBehavior(.presented)
' "$src/CridNextApp.swift"
grep -q 'await journey.run(library)' "$src/CridNextApp.swift"
cp scripts/WindowJourney.swift "$src"
# Observe actual hit regions without adding a target to the production view.
sed -i '' '/\.accessibilityValue(expanded/a\
        .background(DisclosureHitProbe(expanded: expanded))
' "$src/DisclosureRow.swift"
sed -i '' -e '/WeeklyProgressRing(progress: progress)$/a\
                            .background(TimeColumnProbe(ring: true))
' -e '/Text(ScheduleTime.format(minute))$/a\
                    .background(TimeColumnProbe(ring: false))
' "$src/WeekBoard.swift"
# Exercise WebKit and file downloads without visiting a live sign-in page.
sed -i '' -e 's|view.load(URLRequest(url: entry))|view.loadHTMLString("<html><body>Campus</body></html>", baseURL: entry)|' \
    -e '/Button("Open in Browser"/s/$/.keyboardShortcut("3")/' \
    -e '/Button("Import Exams from This Page"/s/$/.keyboardShortcut("4")/' \
    -e 's|NSWorkspace.shared.open(portal.entry)|WindowJourney.openBrowser(portal.entry)|' "$src/CampusPortal.swift"
sed -i '' -e '/Button("Beijing Campus"/s/$/.keyboardShortcut("1")/' \
    -e '/Button("Zhuhai Campus"/s/$/.keyboardShortcut("2")/' "$src/CampusImportSheet.swift"
if grep -Eq 'view\.load\(URLRequest|NSWorkspace\.shared\.open|openURL' "$src/CampusPortal.swift" "$src/CampusImportSheet.swift"; then
    echo 'The portal test must stay offline.' >&2
    exit 1
fi
if grep -Eq 'forApp\(|loadActive\(|containerURL|applicationSupportDirectory|getpwuid_r|WidgetCenter\.shared|EKEventStore' "$src"/*.swift; then
    echo 'Test isolation failed. Check storage and calendar dependencies.' >&2
    exit 1
fi
xcrun --sdk macosx clang++ -std=c++20 -O3 -fno-exceptions -target "$(uname -m)-apple-macos26.0" \
    -c App/NapModel/NapGeometry.cpp -o "$work/NapGeometry.o"
xcrun --sdk macosx clang++ -std=c++20 -O2 -I App/NapModel scripts/CheckNapGeometry.cpp \
    "$work/NapGeometry.o" -o "$work/CheckNapGeometry"
"$work/CheckNapGeometry"
xcrun --sdk macosx swiftc -D WINDOW_JOURNEY -import-objc-header App/NapModel/NapGeometry.h "$work/NapGeometry.o" -lc++ -swift-version 6 -parse-as-library -target "$(uname -m)-apple-macos26.0" \
    -module-cache-path "$work/Modules" -module-name WindowJourney Import/*.swift Paging/*.swift \
    "$src"/*.swift -o "$app/MacOS/WindowJourney"
codesign -s - "$work/WindowJourney.app"
"$app/MacOS/WindowJourney" -AppleLanguages '(en)'
