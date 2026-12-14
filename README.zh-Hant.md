# Crid Next

[简体中文](README.md) · 繁體中文 · [English](README.en.md)

Crid Next 會將課表保存在裝置上。你可以匯入北京師範大學北京、珠海兩校區的教務課表，在「今天」查下一節課的教室，或在週課表核對單雙週、連堂及教室變更。

**[下載 Android 2.2.0](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.apk)** · [Mac 建置與使用](macos/README.md) · [文件目錄](docs/README.md)

## 選擇版本

| 版本 | 系統 | 使用方式 |
| --- | --- | --- |
| Android 2.2.0 | Android 13 以上 | 從[發行頁](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.2.0)下載並開啟 `Crid-Next-2.2.0.apk`。從 2.1.0 升級時保留原有應用程式，直接安裝更新。 |
| Android 2.1.0 | Android 12 | 下載[舊版安裝包](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.1.0)或使用 [Gitee 舊版鏡像](https://gitee.com/gliese-876/crid-next/releases/tag/v2.1.0)。這個版本尚未支援考試匯入。 |
| Mac 原始碼版 | macOS 26 以上 | [在本機編譯](macos/README.md)後，可查看週課表、匯入考試及使用三種桌面小工具。 |

**期末考試獨立顯示。** [將考試安排加到課表](docs/考试导入与提醒.md)後，即使一般課程因調休而變動，考試也會保留公告日期。兩端的課表及桌面小工具都會標出進行中的課程與考試。[查看 2.2.0 更新](docs/releases/v2.2.0.md)

<p>
  <img src="docs/assets/week-material.png" width="165" alt="Android 淺色 Material 週課表，考試卡片有琥珀色圓點">
  <img src="docs/assets/week-glass.png" width="165" alt="Android 深色 Liquid Glass 週課表與懸浮導覽列">
  <img src="docs/assets/week-macos.png" width="435" alt="Mac 週課表保留週二的考試，普通課調至週六">
</p>

上圖使用虛構課表，帶「考」字的圓點卡片代表考試。在 Mac 範例中，週二的課調到週六，考試仍在週二。

## 第一次匯入

1. 在 Android 的「方案」頁新增學期，確認開學日期、週數和節次時間。如果還沒有課表，可以先下載[範例課表](examples/timetable.json)，選用至少 16 週且已設定前四節作息的學期。
2. 選擇「匯入課表」，開啟本機檔案，或登入[北京校區](https://ss.bnu.edu.cn/)或[珠海校區](https://jwxt.bnuzh.edu.cn/caslogin)教務系統下載課表。其他學校的課表可依[資料格式與轉換範例](docs/课表格式.md#繁體中文)整理。
3. 第一次匯入請建立新方案，核對預覽後再確認。如果某門課只列出週次，可以到「更多 → 管理課程」查看待排安排。
4. 想從桌面查課，可以加入[課表小工具](docs/小组件设计.md)。要收到上課提醒，請在設定中啟用提醒並檢查[通知和背景執行權限](docs/提醒送达设计.md)。

## 期末與換機

- **匯入考試。** 將[範例考表](examples/exams.html)合併到已有課表，同名課程仍會保留。教務入口與改期處理請看[考試指南](docs/考试导入与提醒.md)。
- **核對調休。** 應用程式優先讀取官方公告。啟用「從系統日曆補充」並授權後，如果公告暫時無法取得，應用程式才會在本機辨識全天行程。只有補班標記時，無法確定要補哪天的課。[查看判斷規則](docs/官方数据来源.md)
- **備份課表。** 逐一匯出各方案的 JSON 資料檔，另記學期日期與節次作息。圖片及 PDF 只能用於查看和分享。考表可能含座位號，分享前請先檢查。[匯出與還原](docs/导出设计.md)

## 參與專案

[Gliese-876](https://github.com/Gliese-876) 開發 Android 版並維護專案，[方缘（Fangyuanz06）](https://github.com/Fangyuanz06) 開發 Mac 版及桌面小工具。感謝 [ChiHuchen](https://github.com/ChiHuchen) 提供北京校區的課表範例。

[回報問題](https://github.com/Gliese-876/Crid-Next/issues)時請附上平台、安裝來源及重現步驟。上傳前請先[清除個人資料與隱藏欄位](tests/README.md)。若要修改程式碼，請參閱[貢獻指南](CONTRIBUTING.md)。

原 Flutter 專案 [Crid](https://github.com/Gliese-876/Crid) 已封存。轉用 Crid Next 時請重新匯入教務課表。Crid Next 中有權授權的原創部分採用 [MIT 授權](LICENSE)，第三方元件、商標與頭像的使用範圍見[授權說明](LICENSING.md)。
