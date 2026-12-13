# 公开发行以前的版本与验证记录

[当前功能](../../README.md) · [公开发行记录](../../CHANGELOG.md) · [复查当前版本](../验证.md)

早期 Android 版本均为本地开发或交付构建。公开仓库从 2.0.0 开始，因此 1.x 安装包、私有提交与原始设备日志没有随仓库发布。下表链接指向[公开仓库保存的记录](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/CHANGELOG.md)，可核对当时的条件、版本号和未测项目。日期采用北京时间。

## 怎样追查一次变更

要确认旧功能是否仍然存在，请先查[当前使用指南](../使用指南.md)。要定位某次改动的测试范围，可从下表打开对应版本的原始报告。例如，1.17.0 沿用了 1.16.1 的功能验证，所以核对界面变化时应查 1.16.1。

| 版本与报告 | 日期 | 主要变更 |
| --- | --- | --- |
| [1.0.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/验证记录.md) | 2026-09-27 | Android 首版用 Kotlin 和 Jetpack Compose 实现周课表、学期、方案和导出。 |
| [1.1.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.1.md) | 2026-09-27 | 简化页头，为图标补上无障碍名称，并修正解析结果。 |
| [1.2.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.2.md) | 2026-09-27 | 首次本地签名交付，按实际日期判定冲突，保留分周的教师和教室。 |
| [1.3.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.3.md) | 2026-09-27 | 将连续节次合成一张课卡，保留原始授课记录。 |
| [1.4.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.4.md) | 2026-09-27 | 用色相和明度区分普通课程，恢复浅色填充。 |
| [1.5.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.5.md) | 2026-09-27 | 将浅色填充用于导出和小组件，试用高动态范围显示。 |
| [1.6.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.6.md) | 2026-09-27 | 固定周课表日期行，让时间轴与课卡同步滚动。 |
| [1.7.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.7.md) | 2026-09-28 | 修复切换方案时周课表顶部跳动。 |
| [1.7.1](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.7.1.md) | 2026-09-28 | 调整日历图标的装订和课程格。 |
| [1.8.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.8.md) | 2026-09-28 | 恢复教师与地点标签，测试外部模型转换表格。 |
| [1.9.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.9.md) | 2026-09-28 | 最低系统降至 Android 12，今天页试用文学摘句。 |
| [1.10.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.10.md) | 2026-09-29 | 今天页改用课程状态，桌面小组件采用系统圆角。 |
| [1.10.1](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.10.1.md) | 2026-09-30 | 隐藏今天页没有课程的时段。 |
| [1.11.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.11.md) | 2026-09-30 | 移除高动态范围显示开关，保留广色域支持。 |
| [1.12.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.12.md) | 2026-09-30 | 调整课卡高度与时长的关系，给短课留出阅读空间。 |
| [1.13.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.13.md) | 2026-09-30 | 放大小组件日期，让课程状态与日期并排显示。 |
| [1.14.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.14.md) | 2026-09-30 | 区分课程整体操作与单次授课编辑。 |
| [1.14.1](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.14.1.md) | 2026-09-30 | 修改课程结束和未开始时的状态提示。 |
| [1.14.2](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.14.2.md) | 2026-09-30 | 在关于页增加方缘的署名和主页链接。 |
| [1.14.3](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.14.3.md) | 2026-09-30 | 调整窄屏边距，检查七列课表。 |
| [1.15.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.15.md) | 2026-10-01 | 移除应用内模型解析、服务设置和相关保存逻辑。 |
| [1.15.1](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.15.1.md) | 2026-10-01 | 将提醒开关和提前时间移到设置首页。 |
| [1.15.2](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.15.2.md) | 2026-10-01 | 恢复四种处理器架构的构建。 |
| [1.15.3](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.15.3.md) | 2026-10-01 | 在窄屏或大字号下把编辑与删除移到课程标题下方。 |
| [1.16.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.16.0.md) | 2026-10-03 | 为排课建立索引，减少分组、预览和提醒的重复计算。 |
| [1.16.1](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.16.1.md) | 2026-10-04 | 重新调整页面留白、快捷方式图标和导出样式。 |
| [1.17.0](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.17.0.md) | 2026-10-04 | 只更新发行标识，功能验证沿用上一版本的结果。 |
| [1.17.1](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.17.1.md) | 2026-10-04 | 导入菜单从实际点击的按钮展开。 |
| [1.17.2](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/迭代验证-1.17.2.md) | 2026-10-04 | 让更多菜单收回到按钮位置。 |

[首次签名版的迁移说明](../releases/v1.2.0.md)介绍了旧设备备份。离线查阅需要包含提交 `1102ab9` 的 Git 克隆。例如，下面的命令可显示 1.16.0 的原始报告。

```sh
git show 1102ab9:docs/迭代验证-1.16.0.md
```

## 按问题查证据

| 主题 | 历史结论与适用范围 | 今天从哪里开始 |
| --- | --- | --- |
| 功能范围 | [首版验收表](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/验收矩阵.md)区分已测与待验项目。[旧版需求说明](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/需求文档.md)涵盖公开发行初期的产品设计。 | [功能入口](../README.md)与[技术方案](../技术方案.md) |
| 课表解析 | [六份课表逐项对照](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/解析验证.md)记录了列表、网格、待排和连堂显示的差异。 | [匿名样例和期望值](../../tests/README.md) |
| 外部模型 | 1.8.0 的[七次请求](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/AI解析实测.md)中，春季表漏掉 40 条安排中的一条，完整性检查拦下了导入。1.15.0 已移除应用内服务。 | [外部转换为 JSON](../课表格式.md) |
| 摘句 | 1.9.0 离线收录中英文原作，1.10.0 改为显示当天上课进度。 | [作者、作品和原文](摘句出处.md) |
| 运行时间 | [10 月 2 日的排课实验](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/性能优化验证-2026-10-02.md)用 500 门课、3,000 条安排计算 112 天，记录的耗时从 82.45 毫秒降至 3.34 毫秒。旧对照提交未公开，数值仅反映当时的计算任务。 | [重新测量](../../tools/performance/README.md) |
| 安装包 | [10 月 3 日的签名包对照](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/安装包瘦身验证-2026-10-03.md)中，安装包减小了 289,432 字节。这个差值只适用于当时同一组构建。 | [发行清单与附件](../发布流程.md) |
| 材质 | [iOS 26 素材目录](https://github.com/Gliese-876/Crid-Next/blob/1102ab9f7df3f27fcb66a9a2127b8e2e6b3162e4/docs/iOS26液态玻璃实机素材.md)列出了工具栏、菜单和触摸过程的原始出处。 | [视觉检查](../液态玻璃验证.md) |
