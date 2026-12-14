# Crid Next

[简体中文](README.md) · [繁體中文](README.zh-Hant.md) · English

Crid Next keeps your timetable on your device. Import a schedule from Beijing Normal University’s Beijing or Zhuhai campus, check the room for your next class, and see alternating weeks or changes of teacher in the weekly view.

**[Download Android 2.2.0](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.apk)** · [Build for Mac](macos/README.md) · [Documentation](docs/README.md)

## Choose a build

| Build | System | Installation |
| --- | --- | --- |
| Android 2.2.0 | Android 13 or later | Download `Crid-Next-2.2.0.apk` from the [release page](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.2.0) and open it. If you use 2.1.0, install the update over your existing copy. |
| Android 2.1.0 | Android 12 | Use the [previous release](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.1.0) or its [Gitee mirror](https://gitee.com/gliese-876/crid-next/releases/tag/v2.1.0). This version predates exam imports. |
| Mac source | macOS 26 or later | [Build locally](macos/README.md) for the weekly timetable, exam imports and three desktop widgets. |

**Exams keep their published dates.** When you [add exams to a timetable](docs/考试导入与提醒.md), holiday changes can move a class without moving its exam. On Android and Mac, the timetable and widgets highlight classes and exams in progress. [See what changed in 2.2.0](docs/releases/v2.2.0.md).

<p>
  <img src="docs/assets/week-material.png" width="165" alt="Light Material timetable on Android with dotted exam cards">
  <img src="docs/assets/week-glass.png" width="165" alt="Dark Liquid Glass timetable on Android with floating navigation">
  <img src="docs/assets/week-macos.png" width="435" alt="Mac timetable with an exam on Tuesday and a make-up class on Saturday">
</p>

The screenshots use fictional schedules, with amber dots marking exams. In the Mac example, Tuesday’s class moves to Saturday while the exam stays on Tuesday.

## Import your first timetable

1. In **Plans → New term**, set the dates, teaching weeks and class periods. To try the [sample timetable](examples/timetable.json), use a term of at least 16 weeks with the first four periods defined.
2. Choose **Import** and open a local file, or download the timetable through the [Beijing](https://ss.bnu.edu.cn/) or [Zhuhai](https://jwxt.bnuzh.edu.cn/caslogin) portal. For another school, use the [JSON conversion guide](docs/课表格式.md#english).
3. Choose **New plan** and review the preview before saving. If a course only lists teaching weeks, check **More → Manage courses** for meetings without an assigned time.
4. Add a [home screen widget](docs/小组件设计.md) for today or the week. For advance alerts, enable class reminders in Settings and check [notification and background permissions](docs/提醒送达设计.md).

## Exams, holidays and backups

- **Exams.** Merge the [sample exam table](examples/exams.html) into a plan while keeping the class with the same name. See the [exam guide](docs/考试导入与提醒.md) for campus navigation and rescheduling.
- **Holidays.** Both apps check official notices first. If a notice is unavailable, the optional **Use calendar as a fallback** setting lets the app check all-day events locally after you grant access. A working weekend alone cannot tell the app which classes to move. See the [holiday rules](docs/官方数据来源.md).
- **Backups.** Export each plan as JSON and record your term dates and period times separately. Images and PDF files are for viewing or sharing. Review seat numbers and notes before sharing an exam schedule. See [export and restore](docs/导出设计.md).

## Contribute

[Gliese-876](https://github.com/Gliese-876) builds the Android app and maintains the project. [Fangyuanz06](https://github.com/Fangyuanz06) created the Mac app and desktop widgets. Thanks to [ChiHuchen](https://github.com/ChiHuchen) for the Beijing campus timetable samples.

When [reporting a problem](https://github.com/Gliese-876/Crid-Next/issues), include the platform, build source and steps to reproduce it. [Remove personal data and hidden metadata](tests/README.md) before sharing a file. For code changes, start with the [contributing guide](CONTRIBUTING.md).

The original Flutter project [Crid](https://github.com/Gliese-876/Crid) is archived. To migrate, import a fresh timetable from the portal. The [MIT License](LICENSE) covers original work that Crid Next contributors have the right to license. See [licensing scope](LICENSING.md) for dependencies, trademarks and profile images.
