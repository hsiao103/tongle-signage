/**
 * 同樂電子看板 — Google Sheet 文字內容 API（只提供標語／新知／公告，不含照片）
 *
 * 照片放在學校內網，不經過 Google。
 * 看板電腦上的 update-data.ps1 會定時呼叫這支網頁應用程式，取得文字內容。
 *
 * 部署：部署 → 新增部署 → 網頁應用程式
 *       執行身分：我　／　誰可以存取：任何人（update-data.ps1 沒有 Google 登入）
 * 內容只有標語與公告，網址不要公開張貼即可。
 *
 * 第一次使用：填入 SHEET_ID，在編輯器選 initSheets → 執行，會建立三個分頁與範例列。
 */
const SHEET_ID = '請貼上你的 Google Sheet ID';   // 網址 /d/ 與 /edit 中間那串

function doGet() {
  try {
    const slogans = readSlogans_(), tips = readTips_(), notices = readNotices_(), english = readEnglish_();
    return json_({
      slogans: slogans,
      tips:    tips,
      notices: notices,
      english: english,
      counts:  { slogans: slogans.length, tips: tips.length, notices: notices.length, english: english.length },   // 除錯用：各分頁讀到幾筆
      updated: new Date().toISOString()
    });
  } catch (err) {
    return json_({ error: String(err && err.message || err) });
  }
}

function json_(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}

/**
 * 讀取分頁內容。第 1 列若是標題列（開頭為 headerKey）就跳過；
 * 沒有標題列（直接從第 1 列開始填內容）也能正常讀取。
 */
function rows_(name, headerKey) {
  const sh = SpreadsheetApp.openById(SHEET_ID).getSheetByName(name);
  if (!sh) return [];
  const lastRow = sh.getLastRow();
  if (lastRow < 1) return [];
  const lastCol = Math.max(sh.getLastColumn(), 1);
  const all = sh.getRange(1, 1, lastRow, lastCol).getValues();
  const first = String(all[0][0]).trim();
  const hasHeader = headerKey && first.indexOf(headerKey) === 0;
  return hasHeader ? all.slice(1) : all;
}

function on_(v) {                       // 「啟用」欄：空白 = 是；N / 否 / FALSE / 0 = 停用
  const s = String(v).trim().toUpperCase();
  return !(s === 'N' || s === '否' || s === 'FALSE' || s === '0' || s === 'NO');
}

function expired_(v) {                  // 到期日欄：空白 = 不過期；到期日當天仍顯示
  if (!v) return false;
  const d = (v instanceof Date) ? new Date(v.getTime()) : new Date(v);
  if (isNaN(d.getTime())) return false;
  d.setHours(23, 59, 59, 999);
  return d.getTime() < Date.now();
}

function readSlogans_() {               // 標語 | 署名(可空) | 啟用
  return rows_('標語', '標語').filter(function (r) { return r[0] && on_(r[2]); })
    .map(function (r) { return { text: String(r[0]), by: String(r[1] || '') }; });
}

function readTips_() {                  // 類別 | 標題 | 內文 | 來源 | 啟用 | 到期日
  return rows_('新知', '類別').filter(function (r) { return r[1] && on_(r[4]) && !expired_(r[5]); })
    .map(function (r) { return { tag: String(r[0] || ''), title: String(r[1]), text: String(r[2] || ''), src: String(r[3] || '') }; });
}

function readNotices_() {               // 公告內容 | 啟用 | 到期日
  return rows_('公告', '公告內容').filter(function (r) { return r[0] && on_(r[1]) && !expired_(r[2]); })
    .map(function (r) { return String(r[0]); });
}

function readEnglish_() {              // 英文 | 中文 | 情境(可空) | 啟用 | 到期日
  return rows_('英語生活用語', '英文').filter(function (r) { return r[0] && on_(r[3]) && !expired_(r[4]); })
    .map(function (r) { return { en: String(r[0]), zh: String(r[1] || ''), ctx: String(r[2] || '') }; });
}

function initSheets() {
  const ss = SpreadsheetApp.openById(SHEET_ID);
  const defs = {
    '標語': { head: ['標語（可用 Alt+Enter 換行）', '署名', '啟用(空白=是，N=否)'], rows: [['扶藝相承，代傳同樂', '', ''], ['有禮貌　愛閱讀\n會思考　勇表達', '', '']] },
    '新知': { head: ['類別', '標題', '內文', '來源', '啟用(空白=是，N=否)', '到期日(可空)'], rows: [['學習小知識', '每天閱讀 15 分鐘，專注力更好', '固定的閱讀時間比一次讀很久更容易養成習慣。', '範例', '', '']] },
    '英語生活用語': { head: ['英文', '中文', '情境', '啟用(空白=是，N=否)', '到期日(可空)'], rows: [['Good morning!', '早安！', '早上見面打招呼', '', '']] },
    '公告': { head: ['公告內容', '啟用(空白=是，N=否)', '到期日(可空)'], rows: [['本週五下午第三節全校大掃除，請同學準備抹布。', '', '']] }
  };
  Object.keys(defs).forEach(function (n) {
    let sh = ss.getSheetByName(n);
    if (!sh) sh = ss.insertSheet(n);
    if (sh.getLastRow() === 0) {
      sh.getRange(1, 1, 1, defs[n].head.length).setValues([defs[n].head]).setFontWeight('bold');
      sh.getRange(2, 1, defs[n].rows.length, defs[n].head.length).setValues(defs[n].rows);
      sh.setFrozenRows(1);
    }
  });
}

