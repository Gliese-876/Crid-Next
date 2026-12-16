# Crid Next for Mac · 构建与使用指南

[项目首页](../README.md) · [考试安排](../docs/考试导入与提醒.md) · [课表交换格式](../docs/课表格式.md)

在侧栏中可在「今天」「周课表」「课程」和「待排时间」之间切换。点击学期名称或其右侧的空白区域可展开和收起课表，省略号菜单用于管理学期。关闭最后一个窗口后主程序退出，已登记的通知和桌面小组件仍由系统管理。

![Mac 版周课表与学期侧栏](../docs/assets/week-macos.png)

[2.3.0 发行说明](../docs/releases/v2.3.0.md)介绍了周课表、详情栏和小组件的变化。

## 下载与安装

2.3.0 需要 macOS 26 或更高版本。在苹果菜单的「关于本机」中查看芯片或处理器型号，选择相应的磁盘映像（DMG）。

- **Apple 芯片**适用 [arm64 版](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.0/Crid-Next-2.3.0-macOS-arm64.dmg)。主程序与小组件均只包含此架构的代码。
- **Intel 机型**适用 [x86_64 版](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.0/Crid-Next-2.3.0-macOS-x86_64.dmg)。
- **跨架构部署**可使用[通用版](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.0/Crid-Next-2.3.0-macOS-universal.dmg)。macOS 启动时会选择对应架构，但两种架构的代码均保留在磁盘上。

安装前，请将下载文件的 SHA-256 摘要与[发行校验文件](https://github.com/Gliese-876/Crid-Next/releases/download/v2.3.0/SHA256SUMS)核对。打开磁盘映像，将「Crid Next」拖入「应用程序」，推出映像后再启动应用。更新已安装的版本时，应先备份课表并退出旧版本。

主程序与小组件采用临时签名，未经 Apple 公证。若首次打开时提示无法验证开发者，确认来源可信且文件完整后，可在「系统设置」→「隐私与安全性」中点按「仍要打开」，再点按「打开」。[Apple 官方说明](https://support.apple.com/zh-cn/102445)

## 本机构建

项目使用 Xcode 27 工具链验证。在仓库根目录运行以下命令，可按当前处理器架构构建主程序和小组件。脚本完成签名检查后输出应用路径。

```sh
bash macos/scripts/build-local.sh
open "macos/build/local/Crid Next.app"
```

脚本默认替换 `macos/build/local/Crid Next.app`。如需保留现有构建，可指定其他输出目录。以下命令在 `arm64`、`x86_64` 和 `universal` 子目录中分别生成应用包。

```sh
bash macos/scripts/build-local.sh --all-architectures macos/build/architectures
```

独立构建使用当前用户目录下的 `Library/Application Support/Crid Next Widget/active.json` 共享快照，完整课表保留在主程序沙盒中。小组件只获得该快照的读取权限。使用开发团队签名和 App Group 的版本沿用共享容器。

## 课表与考试导入

在「文件」菜单或工具栏最右侧的菜单中选择「从北师大教务系统获取课表…」，选择校区后在应用内登录。打开「学生课表」，选择学期并导出列表或周课表。下载完成后，Crid Next 会打开导入预览。若工作簿包含多张工作表，请先选择存有课程的工作表。

如果需要使用默认浏览器登录，请点按「在浏览器中打开」。下载后，返回应用并选择「导入已下载的课表…」。已有文件也可拖到窗口中，或通过「文件 → 导入课表…」打开，支持 XLS、XLSX、HTML 和 Crid Next JSON 格式。

预览左侧可选择已有学期或新建学期。新建课表会保留原课表，合并会跳过重复安排并保留同名课程的不同授课时间。替换会覆盖整份目标课表，确认前请先备份。仅含考试的文件只能新建或合并。预览右侧列出源文件中的课程，点击整行可查看时间、教室和教师。

保存前请核对学期、周起始日和各节起止时间。[示例课表](../examples/timetable.json)可使用 2026 年 9 月 7 日至 2027 年 1 月 10 日的学期。若要[导入考试安排](../docs/考试导入与提醒.md)，请先选定目标课表，再选择「导入考试安排…」。

## 日常操作

同一学期的课表共用作息。若新作息会使已有课程超出学期或节次范围，应用会保留原作息。旧版的每份独立课表会分别保留原来的学期日期、节次和周起始日。

| 目的 | 操作 |
| --- | --- |
| 新建与切换 | 点按侧栏底部的「新建或导入」，可新建学期、课表或导入文件。选择课表后，今日安排、提醒和小组件会随之切换。 |
| 翻周与跳转 | 在周课表中双指横滑、点击右上方的箭头或按 ⌘← 和 ⌘→。点击周次标题可选日期，点击「今天」或按 ⌘T 返回本周。 |
| 查看今天 | 「今天」只显示当天的安排。课程和考试全部结束后，点按「今日安排」可展开回看。要查看其他日期，请用右上方的箭头按天浏览。 |
| 查看课程 | 点击课格或列表项，右侧会显示课程详情。纸笔图标表示考试，进行中的课程使用实色底和进度线。 |
| 编辑与删除 | 双击课格或在详情中点按「编辑…」。若只需修改一条安排，可点击对应的铅笔。删除最后一条安排时请先核对课程信息。 |
| 查找待排课程 | 在「待排时间」按课程、教师或教室搜索，打开对应安排后补充授课周次与节次。 |
| 课前提醒 | 在「设置 → 提醒」启用通知并选择提前分钟数，系统会同时安排普通课程和考试的提醒。 |
| 改变外观 | 在「设置 → 通用」选择颜色、语言、非本周课程和休息时段的显示方式。 |
| 分享与打印 | 点击工具栏的分享图标或按 ⌘E，在左侧预览，右侧选择格式和日期范围。图片和文档省略座位号与备注。 |
| 迁移至 Android | 在导出窗口选择「课表数据」。手机需另建相应学期，并核对周起始日、节次与调休。 |

## 调休与小组件

应用默认依据公告安排停课。启动应用、返回前台或日期变化时，应用根据上次检查时间判断是否需要更新。也可在设置中选择「立即更新」。

启用「从系统日历补充」后，macOS 需要完整日历访问权限才能读取已有日程。应用仅在公告不可用时识别全天日程，不向日历写入提醒。停用日历补充或撤销权限后，应用在下次打开时清除推算日期，保留已核实的公告。[日历访问说明](https://developer.apple.com/documentation/EventKit/accessing-the-event-store)

学校公布补课对应关系后，在「按公告放假，安排补课」中指定补课日期和课表来源日，再选择「保存补课日期」。手动确认优先于日历提示，考试保持原日期。[调休来源与优先级](../docs/官方数据来源.md)

打开应用并保存课表后，在桌面的「编辑小组件」中搜索 Crid Next。可添加「周课表」「今日课程」或「下一节课」。右键点击组件并选择「编辑小组件」可单独调整颜色模式。小组件没有日历权限。如果切换构建后课表为空，先检查当前应用使用的数据目录和选中课表，再参照[小组件排查](../docs/小组件设计.md)。

从 2.3.1 开始，右键点击桌面的「周课表」，选择「编辑小组件」→「周课表布局」。默认的「自动」会根据宽度排版，也可固定为「每天一行」或「每天一列」。分列时七天始终等宽，长课名会先换行，空间不足时才显示省略号。课程密集时，各列会分别调整课格高度，以便显示上课时间。同一桌面上的两份周课表可以分别设置。[查看两种布局](../docs/小组件设计.md#macos)

当有课或考试正在进行时，「周课表」的标题下方会显示时间、名称和地点。如果多项安排同时进行，小组件会优先显示考试。上课结束后，日期范围会回到标题右侧。

## Xcode 工程与团队签名

用 Xcode 打开 [CridNext.xcodeproj](CridNext.xcodeproj)，选择 `CridNext` 方案。要通过 App Group 共享课表，请为应用和扩展选择同一个开发团队，并让两个目标都有权使用 `CRID_APP_GROUP` 指定的组。默认值为 `<Team ID>.cn.crid.next.macos`。[Apple 的共享容器说明](https://developer.apple.com/documentation/xcode/accessing-app-group-containers)

以下命令在仓库根目录执行核心回归和无签名构建，适用于工程检查。需要运行应用时，请使用本机构建脚本或指定开发团队签名。

```sh
swift run --package-path macos CridNextCoreChecks
xcodebuild -project macos/CridNext.xcodeproj -scheme CridNext \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath macos/build/xcode CODE_SIGNING_ALLOWED=NO build
```

产物位于 `macos/build/xcode/Build/Products/Release/Crid Next.app`。需要团队签名时，移除 `CODE_SIGNING_ALLOWED=NO` 并指定自己的 `DEVELOPMENT_TEAM`。本机版与团队签名版可能使用不同的数据容器，切换前请逐份导出课表。

## 窗口集成测试

在已登录的 Mac 桌面会话中，进入仓库根目录并运行 `bash macos/scripts/test-window.sh`。窗口测试在临时目录中使用模拟教务页面，验证校区选择、课表下载与预览、考试导入、翻周、编辑保存及小组件快照。测试退出后会清理临时数据。

Mac 版和小组件由共同作者[方缘](https://github.com/Fangyuanz06)开发。许可与其他贡献者见[许可说明](../LICENSING.md)和[项目首页](../README.md)。
