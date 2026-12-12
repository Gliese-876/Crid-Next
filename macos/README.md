# Crid Next for macOS 2.1.0

在 Mac 上查看星期一到星期日的课程，按时间区分同一天的安排。点击课程卡片可以编辑课程，点击日期可以查看当天的完整列表。课表、课程和授课安排均在设备本地保存。

## 开始使用

1. 打开「从北师大教务系统获取课表」，选择北京或珠海校区。在系统浏览器登录，导出学生课表的列表或周网格，再点「导入已下载的课表」。支持 XLS、XLSX 和 HTML。「导入课表」也可直接打开这些文件，以及 Android 导出的 Crid Next JSON v1。[JSON 课表示例](../examples/timetable.json)
2. 在保存前核对学期日期、周起始日、节次作息和导入提示。识别到北师大 2026–2027 秋季学期时，预填 2026 年 9 月 7 日至 2027 年 1 月 10 日。学期、作息和假期设置保存在设备上。[北师大教学安排](https://jwb.bnu.edu.cn/docs/2026-03/dc2edd85c53b482bb41e7f6d5383b331.pdf)
3. 在课表上用触控板双指左右滑动，一次手势最多翻一周。轻拖时课表跟手，快速划动时页面会限速。缓缓松手时，课表减速归位。带速度松手时，课表保留少许惯性。用力拉过页边后松手，会看到一次短回弹。点「今天」时，即使相距多周，当前周也会从相应方向滑入。开启系统「减少动态效果」时直接切换。也可以用「上一周」「下一周」翻页。在「课程」中可以找到待排的授课安排。选择「导出课表」可把当前课表保存为 Android 可读取的 JSON 文件。
4. 在「Crid Next › 设置 › 外观」选择「跟随系统」「浅色」或「深色」。默认跟随系统，选好即刻生效，下次打开时会记住。桌面小组件使用 macOS 的小组件外观。

单双周和分段周次按实际授课周号保存。指定日期的课按该日期显示，显式时刻优先于节次。待排安排保留在课程管理和导出的 JSON 中。

### 正在上课

本周标题旁会显示「正在上课」。周课表用加粗字、色条和描边标出每一节正在上的课，课程列表和当天详情也有标记。上课时开始高亮，下课时取消。同时上课的课程分别标出，假期停课不会高亮，确认的补课按实际日期显示。

「周课表」和「今日课程」小组件沿用相同的标记，课表很满时优先显示正在上的课。「下一节课」在上课时显示当前课程，课间再显示下一节。浅色、深色和系统着色下都能通过轮廓区分当前课程。[Apple 小组件外观指南](https://developer.apple.com/documentation/widgetkit/optimizing-your-widget-for-accented-rendering-mode-and-liquid-glass)

主窗口只为下一次上下课或本地午夜安排一次唤醒，系统校时、时区变化或电脑唤醒时会重新判断。最后一个窗口关闭后主程序退出，小组件继续使用 WidgetKit 时间线。实际刷新时间由系统调度。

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

### 翻周与高刷新率

从第 1 个逻辑点的明确横向输入开始跟手，普通拖动使用 AppKit 报告的位移。拖满 12 点后松手翻到相邻周，手指按住时的快速位移封顶为每秒 1,200 点。纵向手势仍交给课表内的时间轴。松手时保留适度惯性，拉过页边才触发独立的短回弹。翻页途中可再次接手。[Apple 触控板事件文档](https://developer.apple.com/documentation/appkit/nsevent/scrollingdeltax)

翻周时仅移动整张课表，落定后只保留当前周。触控板按事件时间计算位移。每次松手或点击按钮时，应用读取[当前屏幕的刷新率上限](https://developer.apple.com/documentation/appkit/nsscreen/maximumframespersecond)。高刷屏通过 [Core Animation](https://developer.apple.com/documentation/quartzcore/caanimation/preferredframeraterange) 请求最高可用刷新率，系统可根据功耗和负载调整。没有常驻的逐帧计时器。

合成输入覆盖 60、90、120、144、165、240、360 Hz 和同一次接触中的频率变化，检查限速、单次翻周、回弹和动画时长。实机只有 60 Hz，尚未在高刷新率屏幕上验证实际帧率。

### 2.1.0 与 2.0.1 对比

![Mac 版翻周、内存和包体对比](../docs/assets/macos-2.1-performance.png)

同一台 Apple Silicon Mac，macOS 27.2.1、27.2 SDK、Swift 6.4.2。两个版本使用相同的 Release 选项。2.0.1 来自 `283d2e8`，在测试副本中也显式选用 SwiftUI 的 `State` 属性包装器，以适配本机命令行工具。应用占盘使用 `du -sk`，含主程序和扩展。ZIP 使用 `ditto -c -k --norsrc --keepParent`。

| 指标 | 2.0.1 | 2.1.0 |
| --- | ---: | ---: |
| 翻周平均帧率 | 59.71 帧/秒 | 59.85 帧/秒 |
| 帧间隔第 95 百分位 | 20.04 ms | 19.42 ms |
| ≥ 25 ms 的间隔 | 5 / 702 | 4 / 701 |
| 拖动到首次可见位移的中位时间 | 51.76 ms | 46.18 ms |
| 翻周命令到首次可见位移的中位时间 | 48.26 ms | 49.53 ms |
| 初始内存 | 36.80 MiB | 24.75 MiB |
| 翻周峰值内存 | 56.92 MiB | 30.94 MiB |
| 静置内存 | 40.25 MiB | 26.77 MiB |
| 应用占盘 | 1.91 MiB | 1.53 MiB |
| ZIP 安装包 | 1.17 MiB | 0.77 MiB |

两个版本使用同一份含 28 节课的匿名课表，在 1,120 × 660 点、2× 的主窗口中交替回放三轮。每轮包含四次 0.5 秒合成拖动和两次翻周命令。每秒传入 120 个位移样本，实际显示器为 60 Hz。窗口测试使用应用的课表视图，跳过磁盘加载和小组件刷新。内存为关闭采集时的进程物理足迹，峰值取三轮峰值的中位数，静置约三秒后取最后半秒的中位数再汇总。

帧率来自 ScreenCaptureKit 记录的窗口画面变化，合并运动区间计算。起滑延迟单列，松手交接计入帧间隔。2.1.0 的四次长帧均在松手阶段，最长 37.82 ms。平均帧率接近这块屏幕的刷新上限，微小差异受系统调度影响。

本机已用 SwiftUI 渲染器检查小组件在浅色和深色下的全彩、着色和鲜明模式。桌面 Clear、Tinted 外观的最终合成效果还需实机确认。

课块保留原生按钮的点击、键盘焦点和辅助功能。底色、圆角、色条与描边由系统图层绘制，文字使用单通道遮罩。翻页前先准备即将进入窗口的课块，避免拖动中途出现空列。两份图标保留原有像素尺寸，改用高精度绘制渐变再编码为 8 位 PNG。与 2.0.1 的 19 组 AppKit 渲染对比中，RGB 单通道最大差异为 3/255。

<details>
<summary>历史测试 · 1.1.9 与 2.0.0</summary>

在 macOS 27.2.1 的固定 60 Hz 显示器上，使用 ScreenCaptureKit 读取 1,120 × 660 点匿名窗口的合成画面。相同的 AppKit 事件回放覆盖了双向跟手、松手和快捷键，统计画面中课表的位置变化。

| 每周课节数 | 手指拖动，1.1.9 → 2.0.0 | 2.0.0 松手 | 2.0.0 快捷键 |
| --- | ---: | ---: | ---: |
| 28 节 | 55.9 → 59.9 帧/秒 | 60.0 帧/秒 | 59.8 帧/秒 |
| 84 节 | 40.6 → 59.6 帧/秒 | 60.0 帧/秒 | 约 60 帧/秒 |

28 节课表的 214 个测量间隔均短于 25 毫秒。84 节课表的首次可见位移由 133.4 毫秒降至 67.4 毫秒，有一次起滑间隔为 33.6 毫秒。画面开始移动之后，跟手与松手的间隔均低于 25 毫秒。以上为系统合成事件回放。

#### 安装包与内存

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

</details>

macOS 版和桌面小组件由 Crid Next 共同作者方缘开发。[方缘的 GitHub 主页](https://github.com/Fangyuanz06)

项目遵循仓库的 MIT 许可，构建的应用内附许可全文。[MIT 许可](../LICENSE)
