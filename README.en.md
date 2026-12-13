# Crid Next

[简体中文](README.md) · [繁體中文](README.zh-Hant.md) · [English](README.en.md)

**A little clarity for every week.**

Crid Next is a lightweight, native Android timetable app designed for students at **Beijing Normal University's Beijing and Zhuhai campuses**. It makes today's classes and the week ahead easy to read while keeping the details that real timetables depend on: alternating weeks, separate teaching blocks, and changing teachers and rooms. From your first import to your end-of-term backup, clear views and thoughtful interactions make it a comfortable everyday companion.

The app supports timetable imports from both campuses' academic portals. Students at other universities can use the [AI conversion workflow below](#use-ai-to-convert-another-timetable-format) to turn their own timetable into Crid Next JSON and import it into the app.

**Android 12 or later · 简体中文 / 繁體中文 / English · 2.1.0**

The current development build requires Android 13 or later. Under **Settings → Appearance → Interface theme**, choose Material Design Expressive to use your system colors or Liquid Glass to adjust the tint under **Tinted**. Either theme can follow the system or stay in light or dark mode.

While browsing another week, tap the selected **Timetable** tab or sidebar item again to return to this week. If you visit another page first, switching back to **Timetable** keeps the week you were viewing.

[![GitHub Download](https://img.shields.io/badge/GitHub-Download-181717?style=for-the-badge&logo=github&logoColor=white)](https://github.com/Gliese-876/Crid-Next/releases/latest)
[![Gitee Download](https://img.shields.io/badge/Gitee-Download-C71D23?style=for-the-badge&logo=gitee&logoColor=white)](https://gitee.com/gliese-876/crid-next/releases)
[![GitHub Source](https://img.shields.io/badge/GitHub-Source-181717?style=for-the-badge&logo=github&logoColor=white)](https://github.com/Gliese-876/Crid-Next)
[![Gitee Source](https://img.shields.io/badge/Gitee-Source-C71D23?style=for-the-badge&logo=gitee&logoColor=white)](https://gitee.com/gliese-876/crid-next)

[Changelog](CHANGELOG.md)

## macOS

See all seven days in a native SwiftUI timetable, click a class to edit it, or add the Week, Today, and Next Class widgets to your desktop. The app stores its data on your Mac and exchanges Crid Next JSON v1 timetables with Android.

Open the Beijing or Zhuhai campus portal from Get BNU Timetable and import the downloaded timetable. The app and widgets follow the same holiday settings. By default, classes are suspended on announced days off.

The macOS project targets macOS 27 for testing and supports macOS 26 and later. [Build, import, and widget setup](macos/README.md)

## Add exams to your timetable

On Android, open **Plans → Import**. On Mac, choose **Import Exams…** from the timetable menu. In the Zhuhai portal, open **学生应用 → 考试安排 → 考试安排表**, search for your semester and read the current page. The Beijing portal lists exams under **学生应用 → 考试安排**. If the portal asks you to sign in again or opens an external browser, you can copy the exam table with its column headings and paste it into the app.

Review the dates, times, rooms and seats before saving. Amber dots identify exams, which keep their announced dates even when regular classes are cancelled for a holiday. Importing the same sitting twice keeps one copy. If a room or seat changes, review the new entry and remove the old one. Timetable data files retain seat numbers and notes, so check the contents before sharing.

To try the import, add the [sample exams](examples/exams.html) to the [sample timetable](examples/timetable.json) covering the first week of January 2027.

## Holiday updates

Under **Settings → Holidays**, Android and Mac check the State Council’s public holiday notices automatically. Starting in September, the app also checks for next year’s notice. Select **Check now** to refresh at any time.

To use all-day events when a notice is unavailable, enable **Use calendar as a fallback** and grant calendar access. The app checks events on your device without uploading or editing them. You can review the dates it found in the same settings panel.

A working weekend alone cannot tell the app which classes to move. To show a make-up class, choose the option that includes make-up classes and use an all-day event that names the original date, such as “补 10 月 6 日的课”. Exams keep their announced dates.

## Built around campus life

### Clear to read, natural to use

The **Material Design Expressive** theme uses soft course colors, a clear text hierarchy, and balanced spacing to give class names, times, and rooms their own place. Each course keeps its color across views, making it easy to recognize as you switch pages. Light and dark themes share a consistent visual style, while illustrations bring a little warmth to a day without classes.

As you swipe between pages, the page and navigation indicator follow your finger together. Menus and dialogs open from where you tapped and return along the same path. Expand the course details panel with a drag, or swipe it down to close, with a natural flow between viewing, switching, and returning.

### See your next class and the week ahead

Today puts your current and upcoming classes in view, while the weekly timetable helps you plan your week. Today and weekly widgets bring class times, names, and rooms to your home screen; reminders before class give you one less thing to keep track of.

Browse on your phone or spread out on a tablet. Widgets adapt their layout and level of detail to the space available. Larger system text gets more room in the app and widgets, keeping everyday information easy to read.

### Keep the details that make a timetable yours

Crid Next preserves odd/even-week schedules, separate week ranges, and changes of teacher and room. Classes marked as awaiting a time stay in your plan, ready to complete later. An import preview surfaces missing details and time conflicts before you confirm, giving you a clearer picture of what you are saving.

Multiple semesters and plans let you keep different arrangements. Custom class periods, course editing, and holiday and makeup-class settings help the timetable follow your school's schedule.

### Small to install, easy to take with you

The universal APK is about **4.1 MB**. Timetables stay on your device, and everyday viewing and editing work offline, including when the campus connection is unreliable.

For sharing, PNG and PDF exports carry the app's daily and weekly layouts into a day, week, month, or full-semester view. For keeping your data, JSON preserves course and lesson details for backup and reimport.

## Install

Download the `.apk` file from the [GitHub releases](https://github.com/Gliese-876/Crid-Next/releases/latest) or [Gitee releases](https://gitee.com/gliese-876/crid-next/releases), open it, and follow the installation prompts. When installing through a browser or file manager for the first time, allow that app to install apps from unknown sources. The APK supports ARM64, ARM32, x86, and x86_64 devices.

## Get started

1. Open **Plans**, create a term, and check its dates, week count, and daily class periods. Courses imported by period number use the times you set here.
2. Tap **Import**. Choose a saved file, or open the Beijing Normal University Beijing or Zhuhai campus portal, sign in, and download your timetable. The built-in parser supports list and grid timetable exports from these portals, as well as Crid Next JSON files.
3. Review the courses and target semester, select **New plan**, and confirm the import. You can also merge with or replace an existing plan. To enter courses manually, create an empty plan first.
4. Open **Today** or **Timetable** to see your classes. Tap a course to edit it. **More → Manage courses** includes all courses, including those awaiting a class time. Switch the active timetable in **Plans**.

If the Zhuhai portal does not load its semester options, switch repeatedly between **按列表显示** (list view) and **按课表显示** (timetable view), then select the semester and export. If a download does not complete in the app, save the file with your system browser and import it from local storage.

## Use AI to convert another timetable format

If the built-in parser does not support your file, an AI that can read it can help convert it to Crid Next JSON. Support for spreadsheets, PDFs, and images depends on the AI you choose.

1. Download the [example JSON timetable](examples/timetable.json). Its courses, teachers, and locations are fictional.
2. Send **the prompt below, your original timetable, and the JSON example** to the AI together. You can remove names, student IDs, and other details unrelated to scheduling before sending the file.
3. Answer any questions about missing information, save the generated `timetable.json`, and choose **Import → From a local file** in Crid Next. Check weeks, weekdays, times, teachers, and locations before saving.

<details>
<summary>Expand and copy the AI conversion prompt</summary>

```text
Convert my original timetable file into JSON that Crid Next can import. The attached timetable.json is a format example only. Do not include its sample courses in my timetable.

Read the original file and preserve every course and teaching arrangement, including odd/even weeks, separate week ranges, and the teacher, location, and notes associated with each arrangement. Ask me about unreadable, ambiguous, or missing essential scheduling information before proceeding. Do not guess or silently omit courses. Use empty strings for teachers, locations, and credits that the source does not provide.

Follow this structure and these rules exactly:
1. The root contains only format, version, name, and courses. Use "crid-next" for format and the number 1 for version. Set name to a nonblank plan name and courses to a nonempty array.
2. Each course uses name, credits, extra, and lessons. name is a nonblank course name; credits is a string; extra is an object with string keys and string values for details such as a course code; lessons is a nonempty array of teaching arrangements. Omit id and color so the app generates identifiers and chooses colors. Teachers and locations belong to individual lessons, not to the course object.
3. Each lesson uses only weeks, weekday, startPeriod, endPeriod, date, startTime, endTime, location, teacher, note, and unscheduled. location, teacher, and note are strings; unscheduled is a boolean.
4. For recurring classes, weeks is an ascending array of unique positive integers listing the actual teaching weeks. Expand ranges and odd/even weeks; set date to null. For a class on a specific date, use "YYYY-MM-DD" for date and [] for weeks. weekday is Monday=1 through Sunday=7 and must match any specific date, regardless of the app's first-day-of-week setting. Ask how weeks map to the semester if needed.
5. For scheduled classes, unscheduled is false. Use one time representation: for numbered periods, startPeriod and endPeriod are positive integers, endPeriod is at least startPeriod, and startTime/endTime are null; for clock times, startTime/endTime use 24-hour "HH:mm", the start is before the end, and startPeriod/endPeriod are null. Split nonconsecutive periods and arrangements with different times, teachers, or locations into separate lessons. Do not fill gaps between classes.
6. Use unscheduled:true and weekday:0 only when the source explicitly leaves the class time unassigned and provides teaching weeks. Keep weeks, and set date, startPeriod, endPeriod, startTime, and endTime to null. Do not use this flag to hide recognition failures or missing information.
7. Do not add a semester object, app settings, account details, student IDs, passwords, keys, or unlisted fields. Do not store personal identifiers or credentials in extra. A plan can contain at most 500 courses and 3000 lessons, with at most 366 week entries per lesson.

Check the result against the original file before output: no courses or lessons omitted, no extra teaching weeks, and no mismatched teachers or locations. Once all essential information is clear, output only the UTF-8 contents of timetable.json or provide that file, without Markdown fences or explanatory text.
```

</details>

A JSON file stores one timetable plan and its courses. Set semester dates, daily periods, and personal preferences in the app. To try the example, create a semester with at least 16 weeks and daily periods 1–4.

## Reminders and your data

Turn on reminders in **Settings**, then check notification, exact-alarm, and background permissions in **Reminder settings**. Enable **Alarm-clock reminders** if needed. Some phones, particularly models with strict manufacturer background controls, also require permission to auto-start and run in the background, plus an exemption from battery restrictions. Delivery depends on these system policies; force-stopping the app can also affect reminders. Test a reminder after changing phones or system settings. [Reminder delivery details](docs/提醒送达设计.md)

Timetables are stored on your device, and file imports are processed locally. When using the AI conversion workflow above, you send the file to the AI service you choose. Export a JSON backup before uninstalling. PNG / PDF files are for viewing and sharing; use JSON to restore courses.

## From Crid to Crid Next

Crid Next continues the timetable app idea behind [Crid](https://github.com/Gliese-876/Crid). Gliese-876 rewrote it from scratch as a native Android app using Kotlin, Jetpack Compose, and Material 3. The original Flutter-based Crid retains its Apache-2.0 license and is archived for reference. Development continues in Crid Next.

The projects use separate data formats. When moving from the original Crid, import your campus timetable again or convert it to Crid Next JSON using the workflow above, then set up the semester and daily periods.

Crid Next is also an experiment in **vibe coding with frontier models**. Real timetable needs guide the work, with natural-language collaboration shaping implementation, interface refinements, and testing. The result is an app you can download, inspect, and build on. Contributions drawn from everyday campus use are welcome.

## Feedback and contributions

Report problems or suggest improvements through [GitHub Issues](https://github.com/Gliese-876/Crid-Next/issues). For import problems, include an anonymized timetable, the expected result, and the app version. For interface problems, include your device model and a screenshot when useful. Remove real names, student IDs, and hidden metadata before submitting files. The [public fixture guide](tests/README.md) describes the existing examples and checks.

### Co-authors

- [![Gliese-876](https://img.shields.io/badge/Gliese--876-181717?style=flat-square&logo=github&logoColor=white)](https://github.com/Gliese-876) developed the Android app and maintains Crid Next.
- [![Fangyuanz06 (方缘)](https://img.shields.io/badge/Fangyuanz06%20%28%E6%96%B9%E7%BC%98%29-181717?style=flat-square&logo=github&logoColor=white)](https://github.com/Fangyuanz06) developed the macOS app and desktop widgets and helped test and improve Crid Next.

### Special thanks

- [![ChiHuchen](https://img.shields.io/badge/ChiHuchen-181717?style=flat-square&logo=github&logoColor=white)](https://github.com/ChiHuchen) for Beijing campus timetable data.

Thanks to everyone who shares feedback or contributes.

## For developers: build and test

Install JDK 21, Android SDK 37, and Build Tools 37, then open the repository root in Android Studio. The first build downloads Gradle and its dependencies. On Windows, run these commands in PowerShell:

```powershell
./tools/build.ps1 -Task ':core:test', ':app:testDebugUnitTest', ':app:assembleDebug'
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

On other systems, use the Gradle Wrapper:

```sh
sh ./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug
```

- `core/`: timetable models, import parsers, validation, and schedule calculations.
- `app/`: Android interface, storage, reminders, widgets, and exports.
- `examples/timetable.json`: an importable fictional timetable.
- `tests/`: public anonymized fixtures and field-by-field expectations; `tests/private/` is ignored by Git.
- `docs/`: design and validation records.

See the [release workflow](docs/发布流程.md) for release builds and signing, and the [technical design](docs/技术方案.md) and [parser validation](docs/解析验证.md) for implementation details. The JSON format is defined by [PlanCodec](core/src/main/kotlin/cn/crid/next/core/PlanCodec.kt), the [data models](core/src/main/kotlin/cn/crid/next/core/Models.kt), and the [validation rules](core/src/main/kotlin/cn/crid/next/core/DataValidator.kt). These supporting documents are currently in Simplified Chinese.

## License

Unless otherwise stated, Crid Next's original source code, documentation and original assets are available under the [MIT License](LICENSE), to the extent the project has the right to license them, for use, modification and redistribution on its terms. Third-party components retain their own licenses; brand icons and avatars have separate rights notices. Bundling them with the app does not relicense them under MIT. See [Licensing scope](LICENSING.md#english-summary); third-party license texts are also available offline in **Settings → About**.
