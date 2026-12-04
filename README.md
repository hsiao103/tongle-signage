# 同樂電子看板 v2（內網照片＋Google Sheet 文字）

## 運作方式
| 內容 | 來源 | 是否出校園網路 |
|---|---|---|
| 活動照片 | 學校內網資料夾（NAS／網路磁碟機／共用資料夾） | 否 |
| 標語、教育新知、公告 | 你的 Google 帳號下的 Google Sheet | 只有文字 |

看板電腦上的 `update-data.ps1` 每 5 分鐘：掃描照片資料夾、從 Google Sheet 抓文字，整理成 `data.js`；網頁只讀本機的 `data.js`，所以任何一邊暫時斷線，都會沿用上次成功的內容。

## 檔案
- `index.html`　看板畫面（1920×1080，自動等比縮放）
- `update-data.ps1`　資料更新程式（Windows PowerShell，免安裝）
- `start-signage.bat`　一鍵啟動：更新資料 → 背景持續更新 → 全螢幕開看板
- `settings.json`　設定檔
- `Code.gs`　貼到 Google Apps Script，只負責提供 Sheet 文字（不含照片）

## 設定步驟
1. **照片資料夾**：編輯 `settings.json` 的 `photoPath`。
   - 網路共用：`"//NAS/school/activity-photos"`　　網路磁碟機：`"Z:/activity-photos"`（路徑用斜線 `/`）。
   - 資料夾結構（`layout`）：`"flat"` = `photoPath／活動資料夾／照片`（例如 `Z:/115學年度/002教導處` 底下直接是 `1150915班親會`）；`"year"` = `photoPath／年度／活動資料夾／照片`。
   - 年度資料夾：`115年度`、`115`、`2026` 都可以（民國或西元皆自動判斷，以曆年計算）。
   - 活動資料夾開頭是日期（民國 7 碼 `1150915班親會` 也可以），後面接活動名稱：`1126_運動會`、`0926 校外教學`、`11-26_xxx`、`20261126_xxx`、`1151126_xxx` 皆可；底線可用半形或全形。
   - **只播放「本月＋前兩個月」**（現在是 9、10、11 月）。範圍由 `settings.json` 的 `monthsBack`（預設 2）控制，進入下個月時視窗會自動往後移。
   - 每個活動最多取 `maxPerActivity`（預設 20）張，依拍攝時間均勻挑選，避免照片很多的活動佔滿整個輪播。
   - 不在範圍內的月份，連照片清單都不會列，所以對 NAS 的負擔很小。
   - 畫面下方顯示的活動名稱取自資料夾名稱日期後面的文字，日期取自資料夾開頭的日期。
   - 資料夾開頭沒有日期的會被略過，並記錄在 `update.log`。
   - 看板電腦登入的 Windows 帳號必須有權限讀取該資料夾。
2. **Google Sheet**：建立一份看板用試算表 → 擴充功能 → Apps Script → 貼上 `Code.gs`，填入 `SHEET_ID`，執行一次 `initSheets`（自動建立「標語／新知／公告」三個分頁）。
3. **部署**：Apps Script → 部署 → 網頁應用程式 → 執行身分「我」、存取權「任何人」→ 複製 `/exec` 網址，貼到 `settings.json` 的 `sheetApi`。
   （存取權要選「任何人」，因為看板電腦上的更新程式沒有 Google 登入；內容只有標語與公告，網址不公開張貼即可。）
4. 雙擊 `start-signage.bat`。要開機自動啟動：按 `Win+R` 輸入 `shell:startup`，把 `start-signage.bat` 的捷徑放進去。
5. 建議整個資料夾放在英文路徑，例如 `C:\signage\`。

## Windows 一步一步設定（建議新手照做）
雙擊 `setup-windows.bat`，精靈會逐步檢查照片資料夾與 Sheet 連線、設定永不睡眠、關閉螢幕保護，並建立 3 個自動排程：
- `TongleSignage-Start`：登入後自動啟動看板
- `TongleSignage-Watchdog`：每 10 分鐘檢查，看板或更新程式不見就拉起來（`watchdog.ps1`）
- `TongleSignage-DailyRestart`：週一到週五定時重啟（預設 06:30）

Windows Update 使用時間、勿擾模式、自動登入、BIOS 來電開機這 4 件事需手動完成，詳見「Windows 新手設定手冊」。要移除排程：`setup-windows.bat -Remove`。

## 日常維護
- 加照片：放進對應的 `年度／日期＿活動` 資料夾即可，5 分鐘內自動出現；過了第三個月的活動會自動下架（照片不會被刪）。
- 改文字：直接編輯 Google Sheet。「啟用」欄填 `N` 暫停該筆；「到期日」過了自動下架。
- 紀錄：`update.log` 會寫下每次更新結果（照片張數、Sheet 是否成功、錯誤原因）。

## 快捷鍵
`F` 全螢幕　`→` 下一張　`R` 立刻重新讀取 data.js

## 疑難排解
- 畫面顯示「尚無照片」：看 `update.log`。常見原因：`photoPath` 寫錯、帳號讀不到共用資料夾，或活動資料夾名稱開頭不是日期（log 會列出被略過的資料夾）。
- 照片清單有、但畫面不顯示：改把共用資料夾「連線網路磁碟機」成 `Z:`，`photoPath` 改成 `Z:/…`。
- 內容不更新：確認 `sheetApi` 網址，並在瀏覽器開啟該網址看是否回傳 JSON。
