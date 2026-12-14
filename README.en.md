# Crid Next

[简体中文](README.md) · [繁體中文](README.zh-Hant.md) · English

Crid Next stores timetables locally on Android and macOS. It imports class and exam schedules from Beijing Normal University’s Beijing and Zhuhai campuses. The weekly timetable reflects alternating weeks, consecutive periods and make-up classes. The Today view lists times and locations for current and upcoming events.

## Version 2.2.0 downloads and requirements

[![Download Android ARM64 APK](docs/assets/download-android.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-arm64-v8a.apk) [![Download macOS Apple silicon DMG](docs/assets/download-macos.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-arm64.dmg)

<details>
<summary>Other architectures and universal builds</summary>

**Android 13 or later**

[![Download Android Universal APK](docs/assets/download-android-universal.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.apk) [![Download Android armeabi-v7a APK](docs/assets/download-android-armeabi-v7a.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-armeabi-v7a.apk) [![Download Android x86_64 APK](docs/assets/download-android-x86_64.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-x86_64.apk) [![Download Android x86 APK](docs/assets/download-android-x86.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-x86.apk)

**macOS 26 or later**

[![Download macOS Intel DMG](docs/assets/download-macos-x86_64.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-x86_64.dmg) [![Download macOS Universal DMG](docs/assets/download-macos-universal.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-universal.dmg)

</details>

<details>
<summary>Previous versions and store distribution</summary>

**Android 12**

Version 2.1.0 is recommended for Android 12. Earlier versions do not support exam imports.

[![Download Android 2.1.0 APK](docs/assets/download-apk-2.1.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.1.0/Crid-Next-2.1.0.apk) [![Download Android 2.0.0 APK](docs/assets/download-apk-2.0.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.0.0/Crid-Next-2.0.0.apk)

**Store distribution (AAB)**

App bundles are intended for store distribution. For direct installation, use an APK.

[![Download Android 2.2.0 AAB](docs/assets/download-aab-2.2.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.aab) [![Download Android 2.1.0 AAB](docs/assets/download-aab-2.1.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.1.0/Crid-Next-2.1.0.aab) [![Download Android 2.0.0 AAB](docs/assets/download-aab-2.0.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.0.0/Crid-Next-2.0.0.aab)

</details>

[Release notes](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.2.0) · [Documentation](docs/README.md)

### Android 13 or later

The [ARM64 APK](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-arm64-v8a.apk) is suitable for most phones and tablets. If the device architecture is unknown, use the [universal APK](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.apk). The update installs over the official 2.1.0 release. See the [package guide](docs/releases/v2.2.0.md) for other architectures.

Android 12 devices can use [2.1.0](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.1.0) or its [Gitee mirror](https://gitee.com/gliese-876/crid-next/releases/tag/v2.1.0). This version predates exam imports.

### macOS 26 or later

Use the [arm64 disk image](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-arm64.dmg) for Apple silicon or the [x86_64 disk image](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-x86_64.dmg) for Intel. The [universal disk image](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-universal.dmg) contains both architectures for deployment on different Mac models.

See the [Mac guide](macos/README.md) for installation and first launch.

## Features

[Imported exams](docs/考试导入与提醒.md) retain their published dates when a holiday moves a class. Both platforms highlight current classes and exams on the timetable and in widgets. [Release notes for 2.2.0](docs/releases/v2.2.0.md)

<p>
  <img src="docs/assets/week-material.png" width="165" alt="Light Material timetable on Android with dotted exam cards">
  <img src="docs/assets/week-glass.png" width="165" alt="Dark Liquid Glass timetable on Android with floating navigation">
  <img src="docs/assets/week-macos.png" width="435" alt="Mac timetable with an exam on Tuesday and a make-up class on Saturday">
</p>

The screenshots use fictional schedules, with amber dots marking exams. In the Mac example, Tuesday’s class moves to Saturday while the exam stays on Tuesday.

## Importing a timetable

1. In **Plans → New term**, set the dates, teaching weeks and class periods. The [sample timetable](examples/timetable.json) requires at least 16 weeks and four defined periods. The [user guide](docs/使用指南.md) includes an 18-week example.
2. Choose **Import** and open a local file, or download the timetable through the [Beijing](https://ss.bnu.edu.cn/) or [Zhuhai](https://jwxt.bnuzh.edu.cn/caslogin) portal. For another school, use the [JSON conversion guide](docs/课表格式.md#english).
3. Choose **New plan** and review the preview before saving. If a course only lists teaching weeks, check **More → Manage courses** for meetings without an assigned time.
4. Add a [home screen widget](docs/小组件设计.md) for today or the week. For advance alerts, enable class reminders in Settings and check [notification and background permissions](docs/提醒送达设计.md).

## Exams, holidays and backups

| Feature | Behavior and data scope |
| --- | --- |
| [Exam imports](docs/考试导入与提醒.md) | Merge the [sample exam table](examples/exams.html) into an existing plan. A class and an exam with the same name remain separate. |
| [Holiday updates](docs/官方数据来源.md) | Both apps prioritize official notices. If a notice is unavailable, the optional calendar fallback checks all-day events on the device after authorization. The school determines which classes move to a make-up day. |
| [Backup and restore](docs/导出设计.md) | Export each plan as JSON and record the term dates and period times separately. Images and PDF files support viewing and printing. Review seat numbers and notes before sharing exam schedules. |

## Authors

[Gliese-876](https://github.com/Gliese-876) and [方缘 (Fangyuanz06)](https://github.com/Fangyuanz06) are the co-authors of Crid Next.

Gliese-876 develops the Android app and maintains the project. Fangyuanz06 develops the [native macOS app and desktop widgets](https://github.com/Gliese-876/Crid-Next/pull/1), contributed to early testing and improved [week navigation, current class indicators, widgets and icons](https://github.com/Gliese-876/Crid-Next/pull/3).

## Special thanks

[ChiHuchen](https://github.com/ChiHuchen) provided Beijing campus timetables in both list and grid formats for [import and field consistency tests](tests/README.md).

## Issue reporting and licensing

When [reporting a problem](https://github.com/Gliese-876/Crid-Next/issues), include the platform, build source and steps to reproduce it. [Remove personal data and hidden metadata](tests/README.md) before sharing a file. For code changes, start with the [contributing guide](CONTRIBUTING.md).

The original Flutter project [Crid](https://github.com/Gliese-876/Crid) is archived. To migrate, import a fresh timetable from the portal. The [MIT License](LICENSE) covers original work that Crid Next contributors have the right to license. See [licensing scope](LICENSING.md) for dependencies, trademarks and profile images.
