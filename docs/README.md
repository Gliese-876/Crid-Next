# Crid Next 文档

[项目首页](../README.md)提供安装包与源码入口。Android 13 及以上版本可安装 [2.3.3](releases/v2.3.3.md)。Android 12 适用 [2.1.0](releases/v2.1.0.md)。macOS 26 及以上版本可选择[Apple 芯片、Intel 或通用安装包](../macos/README.md)，也可从源码构建。

## 使用与配置

| 使用场景 | 文档 |
| --- | --- |
| 两端功能与操作入口 | [Android 和 Mac 对照](功能对照.md) |
| 学期创建与首次导入 | [学期、方案和周次](使用指南.md) |
| 考试安排导入与合并 | [两个校区的考试入口、预览和改期](考试导入与提醒.md) |
| 放假与补课判定 | [官方数据与日历回退](官方数据来源.md) |
| 课前提醒延迟、重复或缺失 | [课前提醒排查](提醒送达设计.md) |
| 桌面小组件配置与显示异常 | [小组件](小组件设计.md) |
| 课表分享、备份与跨设备迁移 | [导出和恢复](导出设计.md) |
| macOS 安装与课表管理 | [Mac 使用与构建](../macos/README.md) |
| 第三方课表格式转换 | [JSON 格式和三语转换说明](课表格式.md) |

## 开发与维护

[贡献指南](../CONTRIBUTING.md)列出了按改动选择测试的方法。修改排课规则前，请先核对[技术方案](技术方案.md)中的数据边界和[测试样例](../tests/README.md)中的预期结果。

| 工作 | 资料 |
| --- | --- |
| 构建 Android 和替换表格库 | [构建与重新链接](REBUILDING.md) · [兼容性](Android兼容性.md) |
| 验证界面与性能 | [回归检查](验证.md) · [两端视觉规范](视觉规范.md) · [计算基准](../tools/performance/README.md) |
| 打包与分发 | [发布流程](发布流程.md) · [许可范围](../LICENSING.md) · [第三方源码](../third_party/README.md) · [图片归属](assets/ATTRIBUTION.md) |
| 版本记录与历史资料 | [更新日志](../CHANGELOG.md) · [2.3.3](releases/v2.3.3.md) · [2.3.2](releases/v2.3.2.md) · [2.3.1](releases/v2.3.1.md) · [2.3.0](releases/v2.3.0.md) · [2.2.0](releases/v2.2.0.md) · [2.1.0](releases/v2.1.0.md) · [2.0.0](releases/v2.0.0.md) · [早期版本与原始验证记录](history/README.md) |
