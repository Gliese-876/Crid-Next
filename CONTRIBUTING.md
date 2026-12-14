# Crid Next 贡献指南

[使用指南](docs/README.md) · [技术方案](docs/技术方案.md) · [测试样例](tests/README.md) · [提交问题](https://github.com/Gliese-876/Crid-Next/issues)

## 问题报告与隐私

问题报告应注明平台、系统版本、安装来源和复现步骤，并分别说明预期行为与实际结果。对于从源码构建的版本，请附上 `git rev-parse --short HEAD` 的输出。

涉及排课问题时，请使用虚构样例说明周起始日、学期范围和节次。截图应遮盖身份信息、教室与座位号。请勿提交教务凭据、登录后的完整页面、原始日历数据或签名材料。[如何制作公开样例](tests/README.md)

## 模块分工与验证范围

| 改动 | 主要位置 | 提交前重点检查 |
| --- | --- | --- |
| 解析和课表交换 | [Kotlin 核心](core/src/main/kotlin/cn/crid/next/core/) · [Mac 导入](macos/Import/) · [Swift 共用模型](macos/Shared/) | 同一份文件在两端的课程、待排、考试及导出结果是否一致。 |
| 日期、调休与提醒 | [排课引擎](core/src/main/kotlin/cn/crid/next/core/ScheduleEngine.kt) · [Android 平台服务](app/src/main/java/cn/crid/next/platform/) · [Mac 排课](macos/Shared/ScheduleEngine.swift) | 选取包含停课、补课和考试的教学周，对照主界面、小组件与提醒。 |
| Android 界面 | [应用界面](app/src/main/java/cn/crid/next/ui/) · [资源](app/src/main/res/) | 浅色、深色、大字、短窗口、横屏和两种主题。 |
| Mac 界面 | [主窗口](macos/App/) · [翻周](macos/Paging/) · [小组件](macos/Widgets/) | 触控板中途反向、窄窗口、跨日及小组件更新。 |

## 本地构建与测试

先按[Android 构建说明](docs/REBUILDING.md)或 [Mac 构建说明](macos/README.md)准备环境。在仓库根目录选用相关平台的命令。

```sh
sh ./gradlew :core:test :app:testDebugUnitTest :app:assembleDebug
```

```sh
swift run --package-path macos CridNextCoreChecks
```

涉及 macOS 导入、翻周或课程编辑的改动应运行[窗口端到端测试](macos/scripts/test-window.sh)。脚本在临时目录构建独立测试应用，使用虚构课表检查交互、持久化及小组件快照。

```sh
bash macos/scripts/test-window.sh
```

修改系统权限、导航、桌面小组件或通知时，请按[回归检查](docs/验证.md)在隔离设备上核对实际行为。要比较计算开销，先确认[计算基准](tools/performance/README.md)的输出相同。

## 合并请求与贡献署名

提交前应同步目标分支，并将同一问题的修复、回归用例和文档纳入同一合并请求。可独立交付的功能宜分开提交，尤其应区分外观调整和涉及设备数据写入的功能。

在合并请求中说明用户遇到的问题、修复后的行为、验证过的平台及尚未测试的情形。涉及界面时可附相同数据与窗口大小的前后截图，涉及性能时请说明对照提交、设备、构建类型和测量方法。加入第三方资源前请核对[许可与归属](LICENSING.md)。

合并时请保留原作者及共同作者的署名。对于样例提供、问题复现、测试和其他协助，可按参与者公开使用的名称及主页注明贡献，并同步更新[简体中文](README.md)、[繁體中文](README.zh-Hant.md)和[英文](README.en.md)项目首页。请勿依据课表、私有账号或其他非公开资料推断身份。
