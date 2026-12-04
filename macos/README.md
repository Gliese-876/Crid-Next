# Crid Next for macOS

在 Mac 上查看星期一到星期日的课程，按时间区分同一天的安排。点击课程卡片可以编辑课程，点击日期可以查看当天的完整列表。课表、课程和授课安排均在设备本地保存。

## 开始使用

1. 打开「从北师大教务系统获取课表」，选择北京或珠海校区。在系统浏览器登录，导出学生课表的列表或周网格，再点「导入已下载的课表」。支持 XLS、XLSX 和 HTML。「导入课表」也可直接打开这些文件，以及 Android 导出的 Crid Next JSON v1。[JSON 课表示例](../examples/timetable.json)
2. 在保存前核对学期日期、周起始日、节次作息和导入提示。识别到北师大 2026–2027 秋季学期时，预填 2026 年 9 月 7 日至 2027 年 1 月 10 日。学期、作息和假期设置保存在设备上。[北师大教学安排](https://jwb.bnu.edu.cn/docs/2026-03/dc2edd85c53b482bb41e7f6d5383b331.pdf)
3. 在课表上用触控板双指左右滑动，一次手势最多翻一周。拖过页边时会逐渐感到阻力，达到上限后松手，每次都会从相同位置弹回。点「今天」时，即使相距多周，当前周也会从相应方向滑入。开启系统「减少动态效果」时直接切换。也可以用「上一周」「下一周」翻页。在「课程」中可以找到待排的授课安排。选择「导出课表」可把当前课表保存为 Android 可读取的 JSON 文件。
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

签名构建位于 `macos/build/xcode/Build/Products/Release/Crid Next.app`。打开一次应用，在桌面选择「编辑小组件」，搜索「Crid Next」即可预览当前课表。大号和超大号「周课表」显示七天。课量超出桌面空间时，卡片末尾会标出剩余节数，点进应用可以查看全部。macOS 的 Liquid Glass 外观由系统管理，组件跟随系统全彩、Clear 或 Tinted 渲染。

只有 Command Line Tools 时，可以从仓库根目录运行下面的命令，生成用于本机试用的 `macos/build/local/Crid Next.app`。此构建按当前用户的路径签名，主程序将桌面小组件所需的本地快照写入「资源库」的 Application Support 目录。团队签名的构建通过 App Group 共享课表。

```sh
macos/scripts/build-local.sh
```

## 验证

```sh
swift run --package-path macos CridNextCoreChecks
```

核心检查覆盖上游 JSON 样例、六份两校区匿名导出、XLSX、单双周、假期和补课模式、指定日期、自定义作息、夏令时、本地保存和单次手势的翻周限制。GitHub Actions 的 macOS 检查用 Xcode 27 构建主程序和 WidgetKit 扩展。

### 翻周与占用

停稳时仅构建当前周。横滑开始后按方向构建一张邻周，跨周点「今天」时构建目标周。页边弹性回到对齐的位置时由 SwiftUI 弹簧完成。[Apple 的滚动弹性文档](https://developer.apple.com/documentation/appkit/nsscrollview/elasticity)

在同一台运行 macOS 27.2.1 的 Mac 上，用 28 节模拟课程回放相同的八次横滑。内存为系统报告的测试窗口进程物理足迹，应用包为本机 Apple Silicon 构建并包含 WidgetKit 扩展。

| 指标 | 1.1.3 | 1.1.5 | 1.1.6 |
| --- | ---: | ---: | ---: |
| 应用包 | 3.83 MiB | 2.04 MiB | 2.04 MiB |
| 测试窗口静置 | 59.3 MiB | 35.3 MiB | 35.4 MiB |
| 八次翻周后 | 77.2 MiB | 61.9 MiB | 49.8 MiB |

在 1.1.6 的测试窗口中，四组不同强度和松手时机的 AppKit 输入均在离页边 24 点的位置开始回弹。回放还覆盖了强拉后立即反向、连续手势的衔接、从相隔多周的位置返回「今天」以及减少动态效果。实际触控板手感仍需实体操作核对。

主程序随最后一个窗口关闭而退出。WidgetKit 读取当前课表的本地数据，在日期或课程切换时更新。新建、改动或切换当前课表会通知 WidgetKit 刷新。

macOS 版和桌面小组件由 Crid Next 共同作者方缘开发。[方缘的 GitHub 主页](https://github.com/Fangyuanz06)

项目遵循仓库的 MIT 许可，构建的应用内附许可全文。[MIT 许可](../LICENSE)
