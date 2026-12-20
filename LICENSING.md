# Crid Next 许可范围与分发材料

[English](#licensing-scope) · [许可正文](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.txt) · [图片来源](docs/assets/ATTRIBUTION.md)

Crid Next 贡献者有权许可的原创代码、构建脚本、测试、文档、示例、图标和插画采用 [MIT + NO CLAUDE 许可（MITNC-1.0）](LICENSE)。具体文件另有说明时以该说明为准。此前发布的版本仍适用各自随附的许可，例如 [2.3.3 的 MIT 许可](https://github.com/Gliese-876/Crid-Next/blob/v2.3.3/LICENSE)。

[MITNC-1.0](https://github.com/the-shop/mitnc/blob/c60939f0d38bcd3368c16680de33d2cf96adb87a/LICENSE) 允许商业使用，但不向第 2 条所列的 Anthropic 等主体授权。由于许可排除了特定主体，MITNC-1.0 不符合[开放源代码促进会《开源定义》第 5 条](https://opensource.org/osd)。

复制作品的全部或实质部分时，须保留版权声明、许可声明和第 2 条全文。再分发、再许可和衍生作品也须遵守第 2 条。第三方组件和素材沿用各自的许可。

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

GitHub 头像用于识别作者及致谢对象，不在项目许可范围内。公开可访问的头像可能包含他人的作品，账号持有人也未必拥有底层作品的著作权。再次使用、修改或分发前，请核对版权、肖像、隐私等权利及适用依据。[来源记录](docs/assets/ATTRIBUTION.md) · [GitHub 服务条款](https://docs.github.com/en/site-policy/github-terms/github-terms-of-service)

原 Flutter 项目 [Crid](https://github.com/Gliese-876/Crid) 独立保留原有 Apache-2.0 及各项第三方许可。归档不改变上述授权。

## Licensing scope

The [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE) applies to original Crid Next sources, scripts, tests, documentation, examples and artwork to the extent the contributors hold the necessary rights. Individual files may carry separate terms. Earlier releases retain their original licenses, including the [MIT License for 2.3.3](https://github.com/Gliese-876/Crid-Next/blob/v2.3.3/LICENSE).

[MITNC-1.0](https://github.com/the-shop/mitnc/blob/c60939f0d38bcd3368c16680de33d2cf96adb87a/LICENSE) permits commercial use but excludes Anthropic and the other parties defined in Section 2. Because of this exclusion, the license does not meet [Section 5 of the Open Source Initiative’s Open Source Definition](https://opensource.org/osd).

Copies of the work or substantial portions of it must include the copyright notice, permission notice and Section 2 in full. Redistributions, sublicenses and derivative works must remain subject to Section 2.

Each dependency retains its own license. The table above links the Apache 2.0, jsoup MIT, LGPL and CC0 texts. For the Android distribution, the [bundled notices](app/src/main/assets/licenses/THIRD_PARTY_NOTICES.txt) contain the full license texts. The [third-party source inventory](third_party/README.md) identifies the corresponding library sources.

You may modify the combined work for your own use and reverse engineer it to debug those modifications. The project offers matching application source, [JExcelAPI sources](third_party/README.md) and [relinking instructions](docs/REBUILDING.md) alongside Android binaries under LGPL 2.1 sections 6(a) and 6(d).

Platform marks and profile images have [separate rights](docs/assets/ATTRIBUTION.md). CC0 does not grant trademark or patent rights. The project license excludes profile images. The original Flutter project keeps its existing license. The respective license texts govern each component.

<details>
<summary>2.3.3 版版权与许可声明 · Copyright and license notice for version 2.3.3</summary>

以下声明保留了 2.3.3 版的授权条款，不为后续改动提供额外授权。

The following notice preserves the terms of version 2.3.3 and grants no additional rights to subsequent changes.

```text
MIT License

Copyright (c) 2026 Gliese-876 and Crid Next contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

</details>
