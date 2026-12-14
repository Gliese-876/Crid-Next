# Crid Next for Mac

[项目首页](../README.md) · [考试安排](../docs/考试导入与提醒.md) · [课表交换格式](../docs/课表格式.md)

Mac 版在一个窗口中显示七天的课程。点击日期可以查看当天的完整列表，点击课卡可以编辑安排。主程序随最后一个窗口关闭而退出，桌面小组件按系统时间线更新。

![周二停课但保留考试，周六显示补课的示例周课表](../docs/assets/week-macos.png)

## 在本机试用

当前主线要求 macOS 26 或更高版本，项目使用 Xcode 27 工具链验证。先在仓库根目录运行以下命令。脚本按本机架构构建主程序和小组件，检查签名后输出应用路径。

```sh
bash macos/scripts/build-local.sh
open "macos/build/local/Crid Next.app"
```

脚本默认替换 `macos/build/local/Crid Next.app`。如需保留现有构建，可传入另一个输出目录，例如 `bash macos/scripts/build-local.sh macos/build/preview`。它会把本机用户的小组件快照路径写入应用配置，本地包适合在构建它的 Mac 上试用。

## 导入一份课表

1. 在课表菜单中选择「导入课表…」，打开教务系统导出的 XLS、XLSX、HTML 或 Crid Next JSON 文件。没有文件时，可以先下载[示例课表](../examples/timetable.json)。
2. 要从学校获取文件，选择「从北师大教务系统获取课表」，再选校区。通过系统浏览器登录和下载后，回到应用选择已下载的课表。工作簿中有多张可用表时，选择包含课程的工作表。
3. 核对学期、周起始日和各节起止时间，再保存。示例可用 2026 年 9 月 7 日至 2027 年 1 月 10 日的学期。单独导入考试时，先选中目标课表，再点「导入考试安排…」。[两个校区的操作步骤](../docs/考试导入与提醒.md)

## 查看和修改

| 目的 | 操作 |
| --- | --- |
| 翻周 | 双指横滑或点击周次旁边的箭头。一次手势最多翻一周，松手后仍可反向拖动。开启「减少动态效果」后直接切换。 |
| 查看正在上的课 | 本周标题旁会显示状态，课卡、日期详情和课程列表会标出进行中的安排。重叠课程分别标记，考试保留点纹。 |
| 返回本周 | 点「今天」，或在课表菜单重新选择当前课表。 |
| 查看某天的所有课程 | 点击日期。相互重叠的课程仍可分别打开。 |
| 查找待排课程 | 打开「课程」，选择课程后补充上课日期或周次与时间。 |
| 改变外观 | 在「Crid Next → 设置」中选择跟随系统、浅色或深色。桌面小组件遵循系统的小组件外观。 |
| 把课表带到 Android | 选择「导出课表…」，在手机上新建对应学期后导入 JSON。请另记日期、节次和调休设置。 |

## 调休与小组件

应用默认按公告停课。打开应用、回到前台或日期改变时，应用会根据上次检查时间决定是否更新。在设置里可随时点「立即更新」。

若主动开启「从系统日历补充」，macOS 会要求日历完整访问权限，因为读取已有日程需要这项授权。当前主线只在公告不可用时识别全天日程，不会向日历写入提醒。关闭日历补充或撤权后重新打开应用，推算日期会被移除，已核实的公告会保留。[日历访问说明](https://developer.apple.com/documentation/EventKit/accessing-the-event-store)

学校确认补哪天的课后，在「按公告放假，安排补课」下选择补课日期和对应课表日期，再点「保存补课日期」。手动确认优先于日历提示，考试保持原日期。[调休来源与优先级](../docs/官方数据来源.md)

打开应用并保存课表后，在桌面的「编辑小组件」里搜索 Crid Next。可添加「周课表」「今日课程」或「下一节课」。小组件没有日历权限。如果切换构建后课表为空，先检查当前应用使用的数据目录和选中课表，再看[小组件排查](../docs/小组件设计.md)。

当有课或考试正在进行时，「周课表」的标题下方会显示时间、名称和地点。如果多项安排同时进行，小组件会优先显示考试。上课结束后，标题下方恢复显示日期范围。

## 在 Xcode 中构建

用 Xcode 打开 [CridNext.xcodeproj](CridNext.xcodeproj)，选择 `CridNext` 方案。要通过 App Group 共享课表，请为应用和扩展选择同一个开发团队，并让两个目标都有权使用 `CRID_APP_GROUP` 指定的组。默认值为 `<Team ID>.cn.crid.next.macos`。[Apple 的共享容器说明](https://developer.apple.com/documentation/xcode/accessing-app-group-containers)

只检查编译时，在仓库根目录运行以下命令即可。无签名构建用于检查工程，日常试用请使用上面的本机脚本。

```sh
swift run --package-path macos CridNextCoreChecks
xcodebuild -project macos/CridNext.xcodeproj -scheme CridNext \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath macos/build/xcode CODE_SIGNING_ALLOWED=NO build
```

产物位于 `macos/build/xcode/Build/Products/Release/Crid Next.app`。需要团队签名时，移除 `CODE_SIGNING_ALLOWED=NO` 并指定自己的 `DEVELOPMENT_TEAM`。本机版与团队签名版可能使用不同的数据容器，切换前请逐份导出课表。

需要验证完整操作时，在 Mac 桌面会话的仓库根目录运行 `bash macos/scripts/test-window.sh`。测试用独立的临时目录导入课表和考试，验证翻周、编辑保存及小组件快照，退出后会清理测试数据。

Mac 版和小组件由共同作者[方缘](https://github.com/Fangyuanz06)开发。许可与其他贡献者见[许可说明](../LICENSING.md)和[项目首页](../README.md)。
