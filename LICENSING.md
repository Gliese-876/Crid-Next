# Crid Next 许可范围与分发材料

[English](#licensing-scope) · [许可正文](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.txt) · [图片来源](docs/assets/ATTRIBUTION.md)

Crid Next 贡献者有权许可的原创代码、构建脚本、测试、文档、示例、图标和插画采用 [MIT 许可](LICENSE)，具体文件另有说明时以该说明为准。使用、修改、商业分发或再许可这些内容时，请在副本或实质部分中保留原版权声明和许可声明。完整安装包还包含下列独立授权的内容。

## 组件许可与随附材料

| 内容 | 适用条款 | 随附材料 |
| --- | --- | --- |
| Kotlin、kotlinx、AndroidX、Compose、Material、Material Symbols Rounded、Guava ListenableFuture、JSpecify 和 JetBrains 注解 | [Apache License 2.0](third_party/licenses/Apache-2.0.txt) | 许可、适用的版权及 NOTICE 声明。分发修改过的文件时注意标明修改。 |
| jsoup 1.18.3 | [jsoup 的 MIT 许可](third_party/licenses/jsoup-MIT.txt) | 该库的版权和许可声明。 |
| JExcelAPI 2.6.12 | [GNU 宽通用公共许可证第 2.1 版或更新版本](third_party/licenses/LGPL-2.1-or-later.txt) | 许可、对应源码、可重新链接的应用材料和[重建方法](docs/REBUILDING.md)。 |
| Simple Icons 的 GitHub、Gitee 路径 | [CC0 1.0](third_party/licenses/CC0-1.0.txt) | [来源版本与文件](docs/assets/ATTRIBUTION.md)记录了图标出处和权利边界。 |

Android 发行包包含 JExcelAPI。用户可以为自己修改组合程序、替换该库、重新构建，并为调试这些修改进行逆向工程。项目依照 LGPL 2.1 第 6(a)、6(d) 条的方式，在二进制下载处同时提供匹配的应用源码、[JExcelAPI 完整源码](third_party/README.md)、许可和构建说明。重新分发时请按实际包含的组件核对条款。[Apache 第 4 条](https://www.apache.org/licenses/LICENSE-2.0#redistribution) · [LGPL 第 6 条](https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html#section6)

## 项目名称、平台标志与个人头像

CC0 只覆盖声明人有权处理的权利。[其第 4 条](https://creativecommons.org/publicdomain/zero/1.0/legalcode.en)保留商标和专利方面的限制。平台标志用于指向项目页面，不能据此推定平台认可或赞助本项目。

GitHub 头像用于识别作者及致谢对象，未纳入本项目的 MIT 许可。公开可访问的头像可能包含他人的作品，账号持有人也未必拥有底层作品的著作权。再次使用、修改或分发前，请核对版权、肖像、隐私等权利及适用依据。[来源记录](docs/assets/ATTRIBUTION.md) · [GitHub 服务条款](https://docs.github.com/en/site-policy/github-terms/github-terms-of-service)

原 Flutter 项目 [Crid](https://github.com/Gliese-876/Crid) 独立保留原有 Apache-2.0 及各项第三方许可。归档不改变上述授权。

## Licensing scope

The [MIT License](LICENSE) applies to original Crid Next sources, scripts, tests, documentation, examples and artwork to the extent the contributors hold the necessary rights. Individual files may carry separate terms. Keep the copyright and permission notices in copies or substantial portions.

Each dependency retains its own license. The table above links the Apache 2.0, jsoup MIT, LGPL and CC0 texts. For the Android distribution, the [bundled notices](app/src/main/assets/licenses/THIRD_PARTY_NOTICES.txt) contain the full license texts. The [third-party source inventory](third_party/README.md) identifies the corresponding library sources.

You may modify the combined work for your own use and reverse engineer it to debug those modifications. The project offers matching application source, [JExcelAPI sources](third_party/README.md) and [relinking instructions](docs/REBUILDING.md) alongside Android binaries under LGPL 2.1 sections 6(a) and 6(d).

Platform marks and profile images have [separate rights](docs/assets/ATTRIBUTION.md). CC0 does not grant trademark or patent rights. The project’s MIT grant excludes profile images. The original Flutter project keeps its existing license. The respective license texts govern each component.
