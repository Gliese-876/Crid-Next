# Crid Next for macOS

在 Mac 上查看星期一到星期日的课程，按时间区分同一天的安排。点击课程卡片可以编辑课程，点击日期可以查看当天的完整列表。课表、课程和授课安排均在设备本地保存。

## 开始使用

1. 打开「从北师大教务系统获取课表」，选择北京或珠海校区。在系统浏览器登录，导出学生课表的列表或周网格，再点「导入已下载的课表」。支持 XLS、XLSX 和 HTML。「导入课表」也可直接打开这些文件，以及 Android 导出的 Crid Next JSON v1。[JSON 课表示例](../examples/timetable.json)
2. 在保存前核对学期日期、周起始日、节次作息和导入提示。识别到北师大 2026–2027 秋季学期时，预填 2026 年 9 月 7 日至 2027 年 1 月 10 日。学期、作息和假期设置保存在设备上。[北师大教学安排](https://jwb.bnu.edu.cn/docs/2026-03/dc2edd85c53b482bb41e7f6d5383b331.pdf)
3. 在课表上用触控板双指左右滑动，一次手势最多翻一周。轻拖时课表跟手，快速划动时页面会限速。缓缓松手时，课表减速归位。带速度松手时，课表保留少许惯性。用力拉过页边后松手，会看到一次短回弹。点「今天」时，即使相距多周，当前周也会从相应方向滑入。开启系统「减少动态效果」时直接切换。也可以用「上一周」「下一周」翻页。在「课程」中可以找到待排的授课安排。选择「导出课表」可把当前课表保存为 Android 可读取的 JSON 文件。
4. 在「Crid Next › 设置 › 外观」选择「跟随系统」「浅色」或「深色」。默认跟随系统，选好即刻生效，下次打开时会记住。桌面小组件使用 macOS 的小组件外观。

单双周和分段周次按实际授课周号保存。指定日期的课按该日期显示，显式时刻优先于节次。待排安排保留在课程管理和导出的 JSON 中。桌面小组件显示当前选中的课表。「下一节课」在上课时显示「正在上课」，「今日课程」和「周课表」会提亮正在进行的课程。

## 节假日

从「Crid Next › 设置」或工具栏菜单的「应用设置」可以调整节假日。和 Android 版一样，「法定节假日」是总开关，开启后可选择以下三种调休模式。

- 「启用」按公告放假。在学校确认补课日和对应课表日期后，可录入整日补课安排。
- 「启用且不补班（补课）」是默认模式，按公告放假，原补班日继续按该天本来的课表排课。
- 「禁用」仅在法定节假日停课，其他公告连休日按原课表排课。

周课表会标出停课，桌面小组件使用同一规则，「下一节课」会跳过已停的课。应用内置 2026 和 2027 年公告日期，节假日可以离线查看。[2026 年放假通知](https://www.gov.cn/zhengce/zhengceku/202511/content_7047091.htm) · [2027 年放假通知](https://www.xinhuanet.com/politics/20261105/f90cd6ad4df94ab4833b141e52ccfc13/c.html)

## 从源码构建

主要开发目标为 **macOS 27**，最低系统为 macOS 26。用 **Xcode 27** 打开 `macos/CridNext.xcodeproj`，选择 `CridNext` scheme。在应用和 Widget 扩展的 **Signing & Capabilities** 中使用同一个 Apple Developer Team，再构建并运行。默认共享组为 `<Team ID>.cn.crid.next.macos`。也可以将 `CRID_APP_GROUP` 设为该团队已注册且两个目标都获授权的共享组。[Apple App Group 配置](https://developer.apple.com/documentation/xcode/accessing-app-group-containers)

也可以从仓库根目录运行命令行构建。

```sh
xcodebuild -project macos/CridNext.xcodeproj -scheme CridNext \
  -configuration Release -derivedDataPath macos/build/xcode \
  DEVELOPMENT_TEAM=YOUR_TEAM_ID build
```

签名构建位于 `macos/build/xcode/Build/Products/Release/Crid Next.app`。打开一次应用，在桌面选择「编辑小组件」，搜索「Crid Next」即可预览当前课表。「今日课程」在中号显示当天课程，改成大号会直接显示同一个学期的完整七天。「周课表」支持大号和超大号。大号按开课时间对齐各天，相同时间的课处在同一行。课量密集时改为逐日紧凑排列，空间仍不足时标出剩余节数。正在上的课会提亮。小组件跟随 macOS 的全彩、Clear 或 Tinted 外观。[查看大号周课表示例](../docs/assets/macos-week-widget.png)

只有 Command Line Tools 时，可以从仓库根目录运行下面的命令，构建并安装到 `~/Applications/Crid Next.app`。安装器会在更新时退出旧版小组件扩展，注册新扩展，并请求 WidgetKit 刷新桌面上的课表。此构建按当前用户的路径签名，主程序将桌面小组件所需的本地快照写入「资源库」的 Application Support 目录。团队签名的构建通过 App Group 共享课表。

```sh
macos/scripts/build-local.sh
macos/scripts/install-local.sh
```

## 验证

```sh
swift run --package-path macos CridNextCoreChecks
```

核心检查覆盖上游 JSON 样例、六份两校区匿名导出、XLSX、单双周、假期和补课模式、指定日期、自定义作息、夏令时、本地保存、每次手势的翻周限制、松手速度和边缘回弹的触发条件。GitHub Actions 的 macOS 检查用 Xcode 27 构建主程序和 WidgetKit 扩展。

### 翻周帧率

从第 1 个逻辑点的明确横向输入开始跟手，普通拖动使用 AppKit 报告的位移。拖满 12 点后松手翻到相邻周，手指按住时的快速位移封顶为每秒 1,200 点。纵向手势仍交给课表内的时间轴。松手时保留适度惯性，拉过页边才触发独立的短回弹。翻页途中可再次接手。[Apple 触控板事件文档](https://developer.apple.com/documentation/appkit/nsevent/scrollingdeltax)

2.0 将课程绘制与原生交互控件放在同一周页面，由 Core Animation 移动页面。静置时仅保留当前周。翻周时保持已经画好的课表跟随移动，课表布局只在数据或尺寸改变、加入新页面时更新。[Apple Core Animation 文档](https://developer.apple.com/documentation/quartzcore)

在 macOS 27.2.1 的固定 60 Hz 显示器上，使用 ScreenCaptureKit 读取 1,120 × 660 点匿名窗口的合成画面。相同的 AppKit 事件回放覆盖了双向跟手、松手和快捷键，统计画面中课表的位置变化。

| 每周课节数 | 手指拖动，1.1.9 → 2.0.0 | 2.0.0 松手 | 2.0.0 快捷键 |
| --- | ---: | ---: | ---: |
| 28 节 | 55.9 → 59.9 帧/秒 | 60.0 帧/秒 | 59.8 帧/秒 |
| 84 节 | 40.6 → 59.6 帧/秒 | 60.0 帧/秒 | 约 60 帧/秒 |

28 节课表的 214 个测量间隔均短于 25 毫秒。84 节课表的首次可见位移由 133.4 毫秒降至 67.4 毫秒，有一次起滑间隔为 33.6 毫秒。画面开始移动之后，跟手与松手的间隔均低于 25 毫秒。以上为系统合成事件回放。

### 安装包与内存

Apple Silicon 本机签名构建包含主程序和 WidgetKit 扩展。两个版本使用同一 `ditto` ZIP 参数。图标保留原有七种像素尺寸，AppKit 在 1× 和 2× 下的 12 组图标绘制逐像素相同。Apple Silicon 的 Release 使用 Swift Thin LTO。

| 指标 | 1.1.9 | 2.0.0 |
| --- | ---: | ---: |
| 应用实际占盘 | 2.09 MiB | 1.89 MiB |
| ZIP 安装包 | 1.31 MiB | 1.17 MiB |
| 打开 28 节课测试窗口后的初始内存 | 34.88 MiB | 35.56 MiB |
| 连续六次翻周的内存峰值 | 52.47 MiB | 48.05 MiB |
| 六次翻周后静置的内存 | 49.05 MiB | 37.95 MiB |

内存使用 macOS 的进程物理足迹。内存回放关闭屏幕采集，使用相同的 1,120 × 660 点匿名课表窗口。每个课程块按当前显示比例实际占用的矩形绘制，落定后释放离开视口的页面。

![Crid Next 1.1.9 与 2.0.0 的翻周帧率、内存、应用占盘和 ZIP 安装包对比](../docs/assets/macos-2.0-performance.png)

主程序随最后一个窗口关闭而退出。WidgetKit 读取当前课表的本地数据，在日期或课程切换时更新。新建、改动或切换当前课表会通知 WidgetKit 刷新。

macOS 版和桌面小组件由 Crid Next 共同作者方缘开发。[方缘的 GitHub 主页](https://github.com/Fangyuanz06)

项目遵循仓库的 MIT 许可，构建的应用内附许可全文。[MIT 许可](../LICENSE)
