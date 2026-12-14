# Crid Next

简体中文 · [繁體中文](README.zh-Hant.md) · [English](README.en.md)

Crid Next 是一款适用于 Android 和 macOS 的本地课表应用，支持导入北京师范大学北京校区和珠海校区的教务课表与考试安排。周课表按实际授课日期显示单双周课程、连堂课和补课，「今天」页面提供当前课程和下一项安排的时间与地点。

## 2.2.0 下载与系统要求

[![下载 Android ARM64 APK](docs/assets/download-android.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-arm64-v8a.apk) [![下载 macOS Apple 芯片 DMG](docs/assets/download-macos.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-arm64.dmg)

<details>
<summary>其他架构与通用版</summary>

**Android 13 及以上**

[![下载 Android 通用版 APK](docs/assets/download-android-universal.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.apk) [![下载 Android armeabi-v7a APK](docs/assets/download-android-armeabi-v7a.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-armeabi-v7a.apk) [![下载 Android x86_64 APK](docs/assets/download-android-x86_64.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-x86_64.apk) [![下载 Android x86 APK](docs/assets/download-android-x86.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-x86.apk)

**macOS 26 及以上**

[![下载 macOS Intel DMG](docs/assets/download-macos-x86_64.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-x86_64.dmg) [![下载 macOS 通用版 DMG](docs/assets/download-macos-universal.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-universal.dmg)

</details>

<details>
<summary>历史版本与商店分发</summary>

**Android 12 设备**

Android 12 设备推荐使用 2.1.0。历史版本不支持考试导入。

[![下载 Android 2.1.0 APK](docs/assets/download-apk-2.1.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.1.0/Crid-Next-2.1.0.apk) [![下载 Android 2.0.0 APK](docs/assets/download-apk-2.0.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.0.0/Crid-Next-2.0.0.apk)

**应用商店分发（AAB）**

以下文件供应用商店分发。直接安装请使用 APK。

[![下载 Android 2.2.0 AAB](docs/assets/download-aab-2.2.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.aab) [![下载 Android 2.1.0 AAB](docs/assets/download-aab-2.1.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.1.0/Crid-Next-2.1.0.aab) [![下载 Android 2.0.0 AAB](docs/assets/download-aab-2.0.0.svg)](https://github.com/Gliese-876/Crid-Next/releases/download/v2.0.0/Crid-Next-2.0.0.aab)

</details>

[发行说明](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.2.0) · [文档目录](docs/README.md)

### Android 13 及以上

多数手机和平板适用 [ARM64 安装包](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-arm64-v8a.apk)。若不确定设备架构，请使用[通用安装包](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.apk)。从 2.1.0 正式版升级时可直接覆盖安装。其他架构见[安装包选择说明](docs/releases/v2.2.0.md)。

Android 12 设备请继续使用 [2.1.0](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.1.0) 或 [Gitee 旧版镜像](https://gitee.com/gliese-876/crid-next/releases/tag/v2.1.0)。该版本不支持考试导入。

### macOS 26 及以上

本分支的 [Mac 版说明](macos/README.md)介绍应用内教务导入、连堂显示、系统节假日日历和可移除的课程提醒。[三版完整应用实测](macos/README.md#完整应用实测)列出了测量方法和限制。下方链接指向上游发布包，试用本分支改动请从源码构建。

使用 Apple 芯片的 Mac 推荐下载 [arm64 版](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-arm64.dmg)，Intel 机型请使用 [x86_64 版](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-x86_64.dmg)。[通用版](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-universal.dmg)包含两种架构，适用于需要在不同机型间共用安装包的场景。

安装和首次打开的操作步骤见 [Mac 使用指南](macos/README.md)。

## 主要功能

[考试安排](docs/考试导入与提醒.md)与普通课程分别保存。课程因调休而变更时，考试仍按公布的日期显示。两端的课表和桌面小组件均可标记进行中的课程与考试。[2.2.0 发行说明](docs/releases/v2.2.0.md)

<p>
  <img src="docs/assets/week-material.png" width="165" alt="Android 浅色 Material 周课表，考试卡片带有琥珀色点纹">
  <img src="docs/assets/week-glass.png" width="165" alt="Android 深色 Liquid Glass 周课表与悬浮底栏">
  <img src="docs/assets/week-macos.png" width="435" alt="Mac 周课表，周二的考试保留，普通课调到周六">
</p>

以上截图均采用虚构数据。考试卡片使用琥珀色点纹。macOS 示例中，周二的普通课程调至周六，考试日期保持不变。

## 课表导入

1. 在 Android 的「方案 → 新建学期」中设置起止日期、周起始日和节次时间。使用[示例课表](examples/timetable.json)时，学期应至少包含 16 周，并定义前四个节次。完整的 18 周示例见[使用指南](docs/使用指南.md)。
2. 打开「方案 → 导入课表」，选择本地文件，或从[北京校区](https://ss.bnu.edu.cn/)或[珠海校区](https://jwxt.bnuzh.edu.cn/caslogin)教务系统下载。其他学校的课表可按[课表交换格式](docs/课表格式.md)转换。
3. 首次导入请选择「新建方案」，核对预览后确认。已知周次但未确定上课时间的记录列于「更多 → 管理课程」。
4. [桌面小组件](docs/小组件设计.md)可显示今日或本周安排。如需课前通知，请在设置中启用「上课前提醒」，并核对[通知和后台权限](docs/提醒送达设计.md)。

## 考试、调休与备份

| 功能 | 操作与数据范围 |
| --- | --- |
| [考试导入](docs/考试导入与提醒.md) | 将[示例考表](examples/exams.html)合并至现有方案。即使课程与考试名称相同，两条记录也会分别保留。 |
| [调休更新](docs/官方数据来源.md) | Android 优先核对公告。本分支的 Mac 版可选用一个节假日日历，也可主动获取公告。学校的补课对应关系仍以校方通知为准。 |
| [备份与恢复](docs/导出设计.md) | 每份方案单独导出为 JSON 文件，并另行记录学期日期和节次作息。图片和 PDF 适合查阅及打印。分享考表前应核对座位号和备注。 |

## 项目作者

[Gliese-876](https://github.com/Gliese-876) 与 [方缘（Fangyuanz06）](https://github.com/Fangyuanz06) 共同开发 Crid Next。

Gliese-876 负责 Android 版开发与项目维护。方缘负责[原生 macOS 应用与桌面小组件](https://github.com/Gliese-876/Crid-Next/pull/1)的开发，参与早期测试与改进，并优化了[翻周交互、课程高亮、小组件与图标](https://github.com/Gliese-876/Crid-Next/pull/3)。

## 特别鸣谢

感谢 [ChiHuchen](https://github.com/ChiHuchen) 提供北京校区的列表与网格课表样例，为[导入解析和字段一致性验证](tests/README.md)提供依据。

## 问题反馈与许可

[提交问题](https://github.com/Gliese-876/Crid-Next/issues)时，请注明平台、安装来源和复现步骤。上传课表前请[移除个人信息与隐藏元数据](tests/README.md)。代码贡献流程见[贡献指南](CONTRIBUTING.md)。

原 Flutter 项目 [Crid](https://github.com/Gliese-876/Crid) 已归档，迁移时需重新导入课表。本项目中贡献者有权授权的原创部分采用 [MIT 许可](LICENSE)。第三方组件、商标和头像的使用范围见[许可说明](LICENSING.md)。
