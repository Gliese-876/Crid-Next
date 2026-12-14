# Crid Next

简体中文 · [繁體中文](README.zh-Hant.md) · [English](README.en.md)

Crid Next 是一款本地课表应用。你可以从北京师范大学北京、珠海两校区的教务系统导入课表，在「今天」查下一节课的教室，或在周课表核对单双周、连堂和换教室的安排。

**[下载 Android 2.2.0](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.apk)** · [Mac 构建与使用](macos/README.md) · [文档目录](docs/README.md)

## 应该用哪个版本

| 版本 | 系统 | 从哪里开始 |
| --- | --- | --- |
| Android 2.2.0 | Android 13 及以上 | 在[发行页](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.2.0)下载并打开 `Crid-Next-2.2.0.apk`。从 2.1.0 升级时保留原应用，直接覆盖安装。 |
| Android 2.1.0 | Android 12 | 下载[旧版安装包](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.1.0)或使用 [Gitee 旧版镜像](https://gitee.com/gliese-876/crid-next/releases/tag/v2.1.0)。这个版本尚未支持考试导入。 |
| Mac 源码版 | macOS 26 及以上 | [在本机编译](macos/README.md)，可查看周课表、导入考试和使用三种桌面小组件。 |

**期末考试单独显示。** [把考试安排加到课表](docs/考试导入与提醒.md)后，即使普通课因调休而变动，考试也会保留公布的日期。两端的课表和桌面小组件都会标出正在进行的课程和考试。[查看 2.2.0 更新](docs/releases/v2.2.0.md)

<p>
  <img src="docs/assets/week-material.png" width="165" alt="Android 浅色 Material 周课表，考试卡片带有琥珀色点纹">
  <img src="docs/assets/week-glass.png" width="165" alt="Android 深色 Liquid Glass 周课表与悬浮底栏">
  <img src="docs/assets/week-macos.png" width="435" alt="Mac 周课表，周二的考试保留，普通课调到周六">
</p>

上图使用虚构课表。带「考」字的圆点卡片表示考试。在 Mac 示例中，周二的普通课调到周六，考试仍在周二。

## 第一次导入

1. 在 Android 的「方案 → 新建学期」中核对开学日期、周数和节次作息。如果还没有课表文件，可以先下载[示例课表](examples/timetable.json)，用包含 16 个教学周和前四节作息的学期试用。
2. 在「方案 → 导入课表」中选择本地文件，或登录[北京校区](https://ss.bnu.edu.cn/)或[珠海校区](https://jwxt.bnuzh.edu.cn/caslogin)教务系统下载课表。其他学校的课表可按[数据格式](docs/课表格式.md)转换。
3. 首次导入选择「新建方案」，核对预览再确认。若某门课只列了周次，去「更多 → 管理课程」查看待排安排。
4. 想在桌面查课，可以添加[今日或本周小组件](docs/小组件设计.md)。要在上课前收到通知，请在「设置」中开启「上课前提醒」，再检查[提醒权限](docs/提醒送达设计.md)。

## 期末与换机

- **期末加考。** 把[示例考表](examples/exams.html)合并到已有方案，确认同名课程仍在。真实考表的入口和改期处理见[导入考试](docs/考试导入与提醒.md)。
- **遇到调休。** 应用会优先核对官方公告。只有开启「从系统日历补充」并授权后，才会在公告不可用时尝试识别全天日程。单独的补班标记无法确定学校要补哪天的课。[查看调休规则](docs/官方数据来源.md)
- **换设备。** 逐个方案导出 JSON 数据文件，并另记学期日期和节次作息。图片和 PDF 只能用来查看或分享。考试文件可能含座位号，分享前请核对内容。[导出与恢复](docs/导出设计.md)

## 参与项目

[Gliese-876](https://github.com/Gliese-876) 开发 Android 版并维护项目，[方缘（Fangyuanz06）](https://github.com/Fangyuanz06) 开发 Mac 版和桌面小组件。感谢 [ChiHuchen](https://github.com/ChiHuchen) 提供北京校区的课表样例。

遇到问题可[提交反馈](https://github.com/Gliese-876/Crid-Next/issues)。请注明平台、安装来源和复现步骤，上传课表前先[清除身份信息和隐藏元数据](tests/README.md)。准备修改代码时，请阅读[贡献指南](CONTRIBUTING.md)。

原 Flutter 项目 [Crid](https://github.com/Gliese-876/Crid) 已归档。迁移时请重新导入教务课表。Crid Next 中有权授权的原创部分采用 [MIT 许可](LICENSE)，第三方组件、商标和头像的使用范围见[许可说明](LICENSING.md)。
