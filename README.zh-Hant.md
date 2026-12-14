# Crid Next

[简体中文](README.md) · 繁體中文 · [English](README.en.md)

Crid Next 是適用於 Android 與 macOS 的本機課表應用程式，支援匯入北京師範大學北京校區及珠海校區的課程與考試安排。週課表依實際授課日期顯示單雙週課程、連堂課及補課，「今天」頁面提供目前課程與下一項安排的時間和地點。

**[下載 Android 2.2.0](https://github.com/Gliese-876/Crid-Next/releases/download/v2.2.0/Crid-Next-2.2.0.apk)** · [Mac 建置與使用](macos/README.md) · [文件目錄](docs/README.md)

## 版本與系統需求

| 版本 | 系統需求 | 安裝方式 |
| --- | --- | --- |
| Android 2.2.0 | Android 13 以上 | 從[發行頁](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.2.0)下載並開啟 `Crid-Next-2.2.0.apk`。從 2.1.0 升級時保留原有應用程式，直接安裝更新。 |
| Android 2.1.0 | Android 12 | 下載[舊版安裝包](https://github.com/Gliese-876/Crid-Next/releases/tag/v2.1.0)或使用 [Gitee 舊版鏡像](https://gitee.com/gliese-876/crid-next/releases/tag/v2.1.0)。此版本不支援考試匯入。 |
| Mac 原始碼版 | macOS 26 以上 | [在本機編譯](macos/README.md)後，可查看週課表、匯入考試及使用三種桌面小工具。 |

[考試安排](docs/考试导入与提醒.md)與一般課程分別儲存。一般課程因調休而變動時，考試仍依公告日期顯示。兩端的課表與桌面小工具均可標示進行中的課程與考試。[2.2.0 發行說明](docs/releases/v2.2.0.md)

<p>
  <img src="docs/assets/week-material.png" width="165" alt="Android 淺色 Material 週課表，考試卡片有琥珀色圓點">
  <img src="docs/assets/week-glass.png" width="165" alt="Android 深色 Liquid Glass 週課表與懸浮導覽列">
  <img src="docs/assets/week-macos.png" width="435" alt="Mac 週課表保留週二的考試，普通課調至週六">
</p>

以上畫面均採用虛構資料。考試卡片以琥珀色圓點標示。macOS 範例中，週二的一般課程調至週六，考試日期維持不變。

## 課表匯入

1. 在 Android 的「方案 → 新建學期」設定起訖日期、每週第一天及節次時間。使用[範例課表](examples/timetable.json)時，學期須至少包含 16 週，並設定前四節課的時間。完整的 18 週範例見[使用指南](docs/使用指南.md)。
2. 選擇「方案 → 匯入課表」，開啟本機檔案，或從[北京校區](https://ss.bnu.edu.cn/)或[珠海校區](https://jwxt.bnuzh.edu.cn/caslogin)教務系統下載。其他學校的課表可依[課表交換格式](docs/课表格式.md#繁體中文)轉換。
3. 首次匯入請選擇「新建方案」，核對預覽後確認。已知週次但尚未確定時間的記錄列於「更多 → 管理課程」。
4. [桌面小工具](docs/小组件设计.md)可顯示今天或本週的安排。如需課前通知，請在設定中啟用「上課前提醒」，並核對[通知與背景執行權限](docs/提醒送达设计.md)。

## 考試、調休與備份

| 功能 | 操作與資料範圍 |
| --- | --- |
| [考試匯入](docs/考试导入与提醒.md) | 將[範例考表](examples/exams.html)合併至現有方案。即使課程與考試名稱相同，兩筆記錄仍會分別保留。 |
| [調休更新](docs/官方数据来源.md) | 應用程式優先核對官方公告。僅在公告無法取得且使用者已授權時，才從系統行事曆的全天行程補充日期。補課對應日期仍以校方通知為準。 |
| [備份與還原](docs/导出设计.md) | 每份方案分別匯出為 JSON 檔案，並另行記錄學期日期及節次時間。圖片與 PDF 適合查閱和列印。分享考表前應核對座位號碼和備註。 |

## 貢獻者與致謝

[Gliese-876](https://github.com/Gliese-876) 負責 Android 版開發與專案維護。以下兩位參與專案開發、測試與資料驗證。

| 貢獻者 | 貢獻內容 |
| --- | --- |
| [方缘（Fangyuanz06）](https://github.com/Fangyuanz06) | 專案共同作者。開發原生 [macOS 應用程式與桌面小工具](https://github.com/Gliese-876/Crid-Next/pull/1)，參與早期測試與改進，並貢獻[週次切換、課程醒目標示、小工具與圖示改進](https://github.com/Gliese-876/Crid-Next/pull/3)。 |
| [ChiHuchen](https://github.com/ChiHuchen) | 提供北京校區的清單與格狀課表範例，用於[匯入解析與欄位一致性驗證](tests/README.md)。 |

## 問題回報與授權

[回報問題](https://github.com/Gliese-876/Crid-Next/issues)時，請註明平台、安裝來源和重現步驟。上傳課表前請[移除個人資訊與隱藏的中繼資料](tests/README.md)。程式碼貢獻流程見[貢獻指南](CONTRIBUTING.md)。

原 Flutter 專案 [Crid](https://github.com/Gliese-876/Crid) 已封存，移轉時需重新匯入課表。本專案中貢獻者有權授權的原創部分採用 [MIT 授權條款](LICENSE)。第三方元件、商標及頭像的使用範圍見[授權說明](LICENSING.md)。
