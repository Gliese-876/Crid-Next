# Crid Next for Mac · 构建与使用指南

[项目首页](../README.md) · [考试安排](../docs/考试导入与提醒.md) · [课表交换格式](../docs/课表格式.md)

Crid Next for Mac 以单周为单位显示课程和考试。选择日期可查看当日清单，选择课程卡片可编辑具体安排。关闭最后一个窗口后主程序退出，桌面小组件仍可依据系统时间线更新。

![周二停课但保留考试，周六显示补课的示例周课表](../docs/assets/week-macos.png)

## 下载与安装

本分支与 Android 同为 2.2.0（32）。以下 DMG 是上游已发布的构建，试用本分支的改动请按文末说明自行编译。需要 macOS 26 或更高版本。在苹果菜单的「关于本机」中查看芯片或处理器型号，选择相应的磁盘映像（DMG）。

- **Apple 芯片**适用 [arm64 版](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-arm64.dmg)。主程序与小组件均只包含此架构的代码。
- **Intel 机型**适用 [x86_64 版](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-x86_64.dmg)。
- **跨架构部署**可使用[通用版](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0-macOS-universal.dmg)。macOS 启动时会选择对应架构，但两种架构的代码均保留在磁盘上。

安装前，请将下载文件的 SHA-256 摘要与[发行校验文件](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/SHA256SUMS)核对。打开磁盘映像，将「Crid Next」拖入「应用程序」，推出映像后再启动应用。更新已安装的版本时，应先备份课表并退出旧版本。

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

1. 在课表菜单中选择「导入课表…」，打开教务系统导出的 XLS、XLSX、HTML 或 Crid Next JSON 文件。可使用[示例课表](../examples/timetable.json)验证导入流程。
2. 选择「从北师大教务系统获取课表」及对应校区，在学校页面自行登录。打开「我的课表」，选好学期并检索。建议先按列表方式显示，再点「读取当前页课表」。也可在网页上导出表格，或在系统浏览器下载后打开文件。多工作表文件会提示选择。
3. 核对学期、周起始日和各节起止时间，再保存。示例可用 2026 年 9 月 7 日至 2027 年 1 月 10 日的学期。单独导入考试时，请先选定目标课表，再选择「导入考试安排…」。[两个校区的操作步骤](../docs/考试导入与提醒.md)

教务窗口使用系统 WebKit 的临时会话。工具栏可缩放页面。读取按钮只会从支持的教务页面提取选中学期和可识别的可见表格。分多页显示时请核对课程数量，必要时用完整的导出文件。返回或关闭导入窗口后结束会话。普通课表、设置和小组件不创建网页。

## 周课表操作

| 目的 | 操作 |
| --- | --- |
| 翻周 | 双指横滑或点击周次旁边的箭头。一次手势最多翻一周，松手后仍可反向拖动。开启「减少动态效果」后直接切换。 |
| 查看连堂 | 同一天同一门课在同一教室连续上课，节次相邻且间隔不足 30 分钟时，周视图合为长条。点日期可看分段时间。课间不高亮，编辑、导出和提醒保留原始安排。 |
| 查看进行中的课程 | 本周标题显示正在上课或考试的状态，空闲时显示今天的下一项安排。课卡、日期详情和课程列表会标出进行中的安排。重叠课程分别标记，考试保留点纹。 |
| 返回本周 | 点击「今天」，或在课表菜单重新选择当前课表。 |
| 查看当日安排 | 点击日期。相互重叠的课程仍可分别打开。 |
| 查找待排课程 | 打开「课程」，选择课程后补充上课日期或周次与时间。 |
| 改变外观 | 在「Crid Next → 设置」中选择跟随系统、浅色或深色。桌面小组件遵循系统的小组件外观。 |
| 迁移至 Android | 选择「导出课表…」，在手机上新建对应学期后导入 JSON。请另记日期、节次和调休设置。 |

## 调休与小组件

打开「设置 → 通用」，可选一个节假日日历。macOS 要求完全访问权限。初次授权后若能明确识别中国大陆节假日日历，应用会优先选用它。手动选过其他来源或「无」后不再替你选择。日历只读选中来源的全天假期和工作日，支持放假并补课、放假不补课和仅法定节假日三种方式。应用不内置年度调休安排。放假公告可按需联网检查，自动更新默认关闭。

「设置 → 课程提醒」允许预览并一次性写入今后的课程和考试，自行指定可写日历及提醒时间。课表变动后可移除原批次，再重新添加。移除操作校验事件归属，保留无关日程。提醒默认不写入。若选择了同步日历，日程将遵循该日历的同步设置。

学校公布补课对应关系后，在「按公告放假，安排补课」中指定补课日期和课表来源日，再选择「保存补课日期」。手动确认优先于日历提示，考试保持原日期。[调休来源与优先级](../docs/官方数据来源.md)

打开应用并保存课表后，在桌面的「编辑小组件」中搜索 Crid Next。可添加「周课表」「今日课程」或「下一节课」。「今日课程」调到大号会显示完整一周。两种视图都合并连堂。周课表在空间允许时会把三节及以上连堂课的卡片加长，保留当天其他课的位置。下一节课在上课时显示整段，课间显示下一节的实际开始时间。小组件没有日历权限。如果切换构建后课表为空，先检查当前应用使用的数据目录和选中课表，再参照[小组件排查](../docs/小组件设计.md)。

当有课或考试正在进行时，「周课表」的标题下方会显示时间、名称和地点。如果多项安排同时进行，小组件会优先显示考试。上课结束后，标题下方恢复显示日期范围。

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

在已登录的 Mac 桌面会话中，进入仓库根目录并运行 `bash macos/scripts/test-window.sh`。测试用独立的临时目录导入课表和考试，验证翻周、编辑保存及小组件快照，退出后会清理测试数据。

Mac 版和小组件由共同作者[方缘](https://github.com/Fangyuanz06)开发。许可与其他贡献者见[许可说明](../LICENSING.md)和[项目首页](../README.md)。
