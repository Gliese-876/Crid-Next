# Crid Next

[简体中文](README.md) · [繁體中文](README.zh-Hant.md) · English

Crid Next stores timetables locally on Android and macOS. It imports class and exam schedules from Beijing Normal University’s Beijing and Zhuhai campuses. The weekly timetable reflects alternating weeks, consecutive periods and make-up classes. The Today view lists times and locations for current and upcoming events.

## Version 2.3.3 · Build 49

[Version 2.3.3](docs/releases/v2.3.3.md) fixes a loading issue that could leave the extra-large Week Timetable widget blank on Mac. Open Crid Next once after updating to refresh existing widgets.

## Version 2.3.3 downloads and requirements

[![Download Android ARM64 APK](docs/assets/download-android.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3-arm64-v8a.apk) [![Download macOS Apple silicon DMG](docs/assets/download-macos.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3-macOS-arm64.dmg)

The Mac disk images use ad hoc signatures and have not been notarized by Apple.

<details>
<summary>Other architectures and universal builds</summary>

**Android 13 or later**

[![Download Android Universal APK](docs/assets/download-android-universal.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3.apk) [![Download Android armeabi-v7a APK](docs/assets/download-android-armeabi-v7a.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3-armeabi-v7a.apk) [![Download Android x86_64 APK](docs/assets/download-android-x86_64.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3-x86_64.apk) [![Download Android x86 APK](docs/assets/download-android-x86.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3-x86.apk)

**macOS 26 or later**

[![Download macOS Intel DMG](docs/assets/download-macos-x86_64.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3-macOS-x86_64.dmg) [![Download macOS Universal DMG](docs/assets/download-macos-universal.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3-macOS-universal.dmg)

</details>

<details>
<summary>Previous versions and store distribution</summary>

**Earlier Android packages**

Use 2.1.0 on Android 12. That version predates exam imports.

[![Download Android 2.3.2 APK](docs/assets/download-apk-2.3.2.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.2/Crid-Next-2.3.2.apk) [![Download Android 2.3.1 APK](docs/assets/download-apk-2.3.1.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.1/Crid-Next-2.3.1.apk) [![Download Android 2.3.0 APK](docs/assets/download-apk-2.3.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.0/Crid-Next-2.3.0.apk) [![Download Android 2.2.0 APK](docs/assets/download-apk-2.2.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.apk) [![Download Android 2.1.0 APK](docs/assets/download-apk-2.1.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.1.0/Crid-Next-2.1.0.apk) [![Download Android 2.0.0 APK](docs/assets/download-apk-2.0.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.0.0/Crid-Next-2.0.0.apk)

**Store distribution (AAB)**

App bundles are intended for store distribution. For direct installation, use an APK.

[![Download Android 2.3.3 AAB](docs/assets/download-aab-2.3.3.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3.aab) [![Download Android 2.3.2 AAB](docs/assets/download-aab-2.3.2.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.2/Crid-Next-2.3.2.aab) [![Download Android 2.3.1 AAB](docs/assets/download-aab-2.3.1.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.1/Crid-Next-2.3.1.aab) [![Download Android 2.3.0 AAB](docs/assets/download-aab-2.3.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.0/Crid-Next-2.3.0.aab) [![Download Android 2.2.0 AAB](docs/assets/download-aab-2.2.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.aab) [![Download Android 2.1.0 AAB](docs/assets/download-aab-2.1.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.1.0/Crid-Next-2.1.0.aab) [![Download Android 2.0.0 AAB](docs/assets/download-aab-2.0.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.0.0/Crid-Next-2.0.0.aab)

</details>

[Release notes](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.3.3) · [Documentation](docs/README.md)

### Android 13 or later

The [ARM64 APK](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3-arm64-v8a.apk) is suitable for most phones and tablets. If the device architecture is unknown, use the [universal APK](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3.apk). You can install this update over the official 2.3.2 release. See the [package guide](docs/releases/v2.3.3.md) for other architectures.

Android 12 devices can use [2.1.0](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.1.0) or its [Gitee mirror](https://gitee.com/gliese-876/crid-next/releases/tag/v2.1.0). This version predates exam imports.

### macOS 26 or later

Use the [arm64 disk image](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3-macOS-arm64.dmg) for Apple silicon or the [x86_64 disk image](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3-macOS-x86_64.dmg) for Intel. The [universal disk image](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.3/Crid-Next-2.3.3-macOS-universal.dmg) contains both architectures for deployment on different Mac models.

See the [Mac guide](macos/README.md) for installation and first launch.

## Features

[Imported exams](docs/考试导入与提醒.md) retain their published dates when a holiday moves a class. Both platforms highlight current classes and exams on the timetable and in widgets. [Release notes for 2.3.3](docs/releases/v2.3.3.md)

On the Android timetable, swipe a short distance horizontally to change weeks. To switch pages, swipe across more than half the timetable or swipe with two fingers together. The left and right edges remain available for the system back gesture. The screenshots show the same week using fictional classes.

<p>
  <img src="docs/assets/week-material.png" width="137" alt="Light Android timetable with a paper and pencil icon for an exam">
  <img src="docs/assets/today-android-dark.png" width="137" alt="Dark Android agenda with class progress">
  <img src="docs/assets/week-macos.png" width="465" alt="Mac timetable with a semester sidebar">
</p>

A paper-and-pencil icon identifies an exam, while a progress indicator marks a class in session. On Mac, the sidebar switches between terms and timetables, and the inspector opens alongside the selected class. Both apps can preview and export a day, week, month or semester. [Platform comparison](docs/功能对照.md) · [Interface and icon guide](docs/视觉规范.md)

## Importing a timetable

1. In **Plans → New term**, set the dates, teaching weeks and class periods. The [sample timetable](examples/timetable.json) requires at least 16 weeks and four defined periods. The [user guide](docs/使用指南.md) includes an 18-week example.
2. Choose **Import** and open a local file, or download the timetable through the [Beijing](https://ss.bnu.edu.cn/) or [Zhuhai](https://jwxt.bnuzh.edu.cn/caslogin) portal. For another school, use the [JSON conversion guide](docs/课表格式.md#english).
3. Choose **New plan** and review the preview before saving. If a course only lists teaching weeks, check **More → Manage courses** for meetings without an assigned time.
4. Add a [home screen widget](docs/小组件设计.md) for your next class, today’s schedule or the week. For advance alerts, enable class reminders in Settings and check [notification and background permissions](docs/提醒送达设计.md).

## Exams, holidays and backups

| Feature | Behavior and data scope |
| --- | --- |
| [Exam imports](docs/考试导入与提醒.md) | Merge the [sample exam table](examples/exams.html) into an existing plan. A class and an exam with the same name remain separate. |
| [Holiday updates](docs/官方数据来源.md) | Both apps prioritize official notices. If a notice is unavailable, the optional calendar fallback checks all-day events on the device after authorization. The school determines which classes move to a make-up day. |
| [Backup and restore](docs/导出设计.md) | Export each plan as JSON and record the term dates and period times separately. Images and PDF files support viewing and printing. Check seat numbers and notes before sharing the JSON file. |

## Authors

[Gliese-876](https://github.com/Gliese-876) and [方缘 (Fangyuanz06)](https://github.com/Fangyuanz06) are the co-authors of Crid Next.

Gliese-876 develops the Android app and maintains the project. Fangyuanz06 develops the [native macOS app and desktop widgets](https://github.com/Gliese-876/Crid-Next/pull/1), contributed to early testing and improved [week navigation, current class indicators, widgets and icons](https://github.com/Gliese-876/Crid-Next/pull/3).

## Special thanks

[ChiHuchen](https://github.com/ChiHuchen) provided Beijing campus timetables in both list and grid formats for [import and field consistency tests](tests/README.md).

## Issue reporting and licensing

When [reporting a problem](https://github.com/Gliese-876/Crid-Next/issues), include the platform, build source and steps to reproduce it. [Remove personal data and hidden metadata](tests/README.md) before sharing a file. For code changes, start with the [contributing guide](CONTRIBUTING.md).

The original Flutter project [Crid](https://github.com/Gliese-876/Crid) is archived. To migrate, import a fresh timetable from the portal.

The [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE) covers original work that Crid Next contributors have the right to license. It permits commercial use but excludes Anthropic and the other parties defined in Section 2. Earlier releases retain the licenses they shipped with. See [licensing scope](LICENSING.md#licensing-scope) for dependencies, trademarks and profile images.
