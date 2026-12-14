# 参与 Crid Next

[使用指南](docs/README.md) · [技术方案](docs/技术方案.md) · [测试样例](tests/README.md) · [提交问题](https://github.com/Gliese-876/Crid-Next/issues)

## 反馈问题

请先说明使用 Android 还是 Mac、系统版本、安装来源和复现步骤。如果使用源码构建的版本，请附上 `git rev-parse --short HEAD` 的结果。写清预期和实际结果各是什么。

若问题与某节课有关，请附上周起始日、学期起止日期、节次和一个虚构例子。发截图前请遮住身份信息、教室和座位号。教务凭据、登录后的整页内容、日历原始数据和签名材料请留在本机。[如何制作公开样例](tests/README.md)

## 从哪里改起

| 改动 | 主要位置 | 提交前重点检查 |
| --- | --- | --- |
| 解析和课表交换 | [Kotlin 核心](core/src/main/kotlin/cn/crid/next/core/) · [Mac 导入](macos/Import/) · [Swift 共用模型](macos/Shared/) | 同一份文件在两端的课程、待排、考试及导出结果是否一致。 |
| 日期、调休与提醒 | [排课引擎](core/src/main/kotlin/cn/crid/next/core/ScheduleEngine.kt) · [Android 平台服务](app/src/main/java/cn/crid/next/platform/) · [Mac 排课](macos/Shared/ScheduleEngine.swift) | 用包含停课、补课和考试的一周比较页面、小组件和提醒。 |
| Android 界面 | [应用界面](app/src/main/java/cn/crid/next/ui/) · [资源](app/src/main/res/) | 浅色、深色、大字、短窗口、横屏和两种主题。 |
| Mac 界面 | [主窗口](macos/App/) · [翻周](macos/Paging/) · [小组件](macos/Widgets/) | 触控板中途反向、窄窗口、跨日及小组件更新。 |

## 在本机复现

先按[Android 构建说明](docs/REBUILDING.md)或 [Mac 构建说明](macos/README.md)准备环境。在仓库根目录选用相关平台的命令。

```sh
sh ./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug
```

```sh
swift run --package-path macos CridNextCoreChecks
```

在 Mac 上改动导入、翻周或课程编辑时，运行 [窗口端到端测试](macos/scripts/test-window.sh)。它会在临时目录中构建独立测试应用，使用虚构课表检查界面操作、保存与小组件快照。

```sh
bash macos/scripts/test-window.sh
```

修改系统权限、导航、桌面小组件或通知时，请按[回归检查](docs/验证.md)在隔离设备上核对实际行为。要比较计算开销，先确认[计算基准](tools/performance/README.md)的输出相同。

## 提交合并请求

先同步目标分支，再把同一问题的修复、回归用例和相关说明放在一起。可以独立交付的功能建议分开提交，尤其是外观改动和会写入设备数据的功能。

在合并请求中说明用户遇到的问题、修复后的行为、验证过的平台及尚未测试的情形。涉及界面时可附相同数据与窗口大小的前后截图，涉及性能时请说明对照提交、设备、构建类型和测量方法。加入第三方资源前请核对[许可与归属](LICENSING.md)。
