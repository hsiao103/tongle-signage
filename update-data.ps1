# 同樂電子看板：資料更新程式
# 1) 掃描內網照片資料夾 → 照片清單
# 2) 從 Google Sheet（Apps Script）抓標語／新知／公告
# 3) 整理成 data.js 給 index.html 讀取；任何一邊暫時失敗，就沿用上次成功的內容
param([switch]$Loop)

$ErrorActionPreference = 'Stop'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

$here      = Split-Path -Parent $MyInvocation.MyCommand.Path
$cfgFile   = Join-Path $here 'settings.json'
$dataFile  = Join-Path $here 'data.js'
$cachePh   = Join-Path $here 'cache-photos.json'
$cacheCt   = Join-Path $here 'cache-content.json'
$logFile   = Join-Path $here 'update.log'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Log($msg) {
    $line = '{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $msg
    try {
        if ((Test-Path $logFile) -and ((Get-Item $logFile).Length -gt 200KB)) { Remove-Item $logFile -Force }
        Add-Content -Path $logFile -Value $line -Encoding UTF8
    } catch {}
}


# ── 資料夾結構：照片根目錄／年度／日期＿活動／照片 ──
# 年度資料夾：2026、115、115學年（含「學年」字樣時，8~12 月屬該年，1~7 月屬隔年）
function Parse-YearFolder([string]$name) {
    if ($name -match '(\d{3,4})') {
        $n = [int]$Matches[1]
        if ($n -lt 1000) { $n += 1911 }                       # 民國年 → 西元
        if ($n -lt 2000 -or $n -gt 2100) { return $null }     # 不像年度（例如 002教導處、1150821活動）就不當年度
        return @{ Year = $n; School = [bool]($name -match '學年') }
    }
    return $null
}

# 活動資料夾：1126_運動會、0926 校外教學、11-26_xxx、20261126_xxx、1151126_xxx
function Parse-ActivityFolder([string]$name, $yi) {
    $sep = '[\s_\-－＿．\.]*'
    $y = 0; $mo = 0; $d = 0; $rest = $name
    if     ($name -match ('^(\d{4})(\d{2})(\d{2})(?!\d)' + $sep + '(.*)$'))   { $y = [int]$Matches[1]; $mo = [int]$Matches[2]; $d = [int]$Matches[3]; $rest = $Matches[4] }
    elseif ($name -match ('^(\d{3})(\d{2})(\d{2})(?!\d)' + $sep + '(.*)$'))   { $y = [int]$Matches[1] + 1911; $mo = [int]$Matches[2]; $d = [int]$Matches[3]; $rest = $Matches[4] }
    elseif ($name -match ('^(\d{2})(\d{2})(?!\d)' + $sep + '(.*)$'))          { $mo = [int]$Matches[1]; $d = [int]$Matches[2]; $rest = $Matches[3] }
    elseif ($name -match ('^(\d{1,2})[\-\._／](\d{1,2})(?!\d)' + $sep + '(.*)$')) { $mo = [int]$Matches[1]; $d = [int]$Matches[2]; $rest = $Matches[3] }
    else { return $null }

    if ($y -eq 0) {                                           # 日期沒寫年份 → 用年度資料夾推算
        if ($yi.School) { if ($mo -ge 8) { $y = $yi.Year } else { $y = $yi.Year + 1 } }
        else            { $y = $yi.Year }
    }
    try { $date = New-Object DateTime $y, $mo, $d } catch { return $null }
    $rest = $rest.Trim()
    if (-not $rest) { $rest = $name }
    return [pscustomobject]@{ Date = $date; Name = $rest }
}

function Build-Data {
    $cfg = Get-Content -LiteralPath $cfgFile -Raw -Encoding UTF8 | ConvertFrom-Json

    # ── 照片（內網資料夾）──
    $photosJson = $null
    try {
        $root = ([string]$cfg.photoPath).Replace('/', '\').TrimEnd('\')
        if (-not (Test-Path -LiteralPath $root)) { throw "找不到照片資料夾：$root" }

        $monthsBack = [int]$cfg.monthsBack; if ($monthsBack -lt 0) { $monthsBack = 2 }
        $today = Get-Date
        $startMonth   = (New-Object DateTime $today.Year, $today.Month, 1).AddMonths(-$monthsBack)   # 前 N 個月的 1 號
        $endExclusive = (New-Object DateTime $today.Year, $today.Month, 1).AddMonths(1)              # 下個月 1 號（不含）
        $lastYear     = $endExclusive.AddDays(-1).Year
        $exts = @('.jpg', '.jpeg', '.png', '.gif', '.webp', '.bmp')
        $max  = [int]$cfg.maxPhotos; if ($max -le 0) { $max = 200 }
        $perAct = 0; if ($cfg.maxPerActivity) { $perAct = [int]$cfg.maxPerActivity }

        $list = @(); $skipped = @(); $folders = 0

        # 組出要檢查的「活動資料夾」清單
        #   layout = year ：photoPath／年度／活動資料夾
        #   其他（預設 flat）：photoPath 底下直接就是活動資料夾（年度從路徑中的「115學年度」判斷）
        $pairs = @()
        if ([string]$cfg.layout -eq 'year') {
            foreach ($yd in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
                $yi = Parse-YearFolder $yd.Name
                if (-not $yi) { continue }
                if ($yi.School) { if ($yi.Year -lt ($startMonth.Year - 1) -or $yi.Year -gt $lastYear) { continue } }
                else            { if ($yi.Year -lt $startMonth.Year       -or $yi.Year -gt $lastYear) { continue } }
                foreach ($ad in @(Get-ChildItem -LiteralPath $yd.FullName -Directory -ErrorAction SilentlyContinue)) {
                    $pairs += [pscustomobject]@{ Dir = $ad; Yi = $yi }
                }
            }
        } else {
            $yi = $null
            $segs = @($root.Split('\') | Where-Object { $_ })
            [array]::Reverse($segs)
            foreach ($sg in $segs) { $t = Parse-YearFolder $sg; if ($t) { $yi = $t; break } }
            if (-not $yi) { $yi = @{ Year = $today.Year; School = $false } }
            foreach ($ad in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
                $pairs += [pscustomobject]@{ Dir = $ad; Yi = $yi }
            }
        }

        foreach ($pr in $pairs) {
            $ad  = $pr.Dir
            $act = Parse-ActivityFolder $ad.Name $pr.Yi
            if (-not $act) { $skipped += $ad.Name; continue }                                   # 名稱開頭不是日期（如「圖書」「健康中心」）
            if ($act.Date -lt $startMonth -or $act.Date -ge $endExclusive) { continue }          # 不在「本月＋前 N 個月」
            $folders++

            $files = @(Get-ChildItem -LiteralPath $ad.FullName -Recurse -File -ErrorAction SilentlyContinue |
                       Where-Object { $exts -contains $_.Extension.ToLower() } |
                       Sort-Object LastWriteTime)
            # 每個活動最多取 maxPerActivity 張（依拍攝時間均勻挑選），讓每個活動都播得到，不會被照片最多的活動佔滿
            if ($perAct -gt 0 -and $files.Count -gt $perAct) {
                $pick = @()
                for ($i = 0; $i -lt $perAct; $i++) { $pick += $files[[int][math]::Floor($i * $files.Count / $perAct)] }
                $files = $pick
            }
            $dayMs = ([DateTimeOffset]$act.Date).ToUnixTimeMilliseconds()
            foreach ($f in $files) {
                $p = $f.FullName
                if ($p.StartsWith('\\')) { $url = 'file:' + $p.Replace('\', '/') }      # \\NAS\share\x → file://NAS/share/x
                else                     { $url = 'file:///' + $p.Replace('\', '/') }   # Z:\x → file:///Z:/x
                $list += [pscustomobject]@{
                    url     = $url
                    caption = $act.Name                                                 # 顯示活動名稱
                    ts      = $dayMs + [int64]$f.LastWriteTime.TimeOfDay.TotalMilliseconds   # 活動日期＋當天拍攝時間（排序用）
                }
            }
        }
        $list = @($list | Sort-Object ts -Descending | Select-Object -First $max)
        if ($skipped.Count -gt 0) { Log ('名稱開頭沒有日期而略過的資料夾 {0} 個（正常，例如：{1}）' -f $skipped.Count, (($skipped | Select-Object -First 3) -join '、')) }
        $photosJson = ConvertTo-Json -InputObject @($list) -Compress -Depth 4
        [IO.File]::WriteAllText($cachePh, $photosJson, $utf8NoBom)
        Log ('照片 {0} 張（{1} 個活動資料夾，每個活動最多 {4} 張，範圍 {2:yyyy/MM} ～ {3:yyyy/MM}）' -f $list.Count, $folders, $startMonth, $endExclusive.AddDays(-1), $perAct)
    } catch {
        Log ('照片掃描失敗，沿用上次清單：' + $_.Exception.Message)
        if (Test-Path $cachePh) { $photosJson = [IO.File]::ReadAllText($cachePh, $utf8NoBom) } else { $photosJson = '[]' }
    }

    # ── 文字內容（Google Sheet）──
    $contentJson = $null
    if ($cfg.sheetApi) {
        try {
            $url = [string]$cfg.sheetApi
            $sep = '?'; if ($url.Contains('?')) { $sep = '&' }
            $r = $null
            for ($try = 1; $try -le 2 -and -not $r; $try++) {                 # Apps Script 偶爾回應慢：最多等 60 秒、失敗再試一次
                try { $r = Invoke-WebRequest -Uri ($url + $sep + 't=' + [guid]::NewGuid().ToString('N')) -UseBasicParsing -TimeoutSec 60 }
                catch { if ($try -ge 2) { throw }; Start-Sleep -Seconds 3 }
            }
            $text = $utf8NoBom.GetString($r.RawContentStream.ToArray())
            $obj = $text | ConvertFrom-Json
            if ($obj.error) { throw [string]$obj.error }
            $contentJson = $text
            [IO.File]::WriteAllText($cacheCt, $contentJson, $utf8NoBom)
            Log 'Google Sheet 內容已更新'
        } catch {
            Log ('Google Sheet 讀取失敗，沿用上次內容：' + $_.Exception.Message)
        }
    }
    if (-not $contentJson) {
        if (Test-Path $cacheCt) { $contentJson = [IO.File]::ReadAllText($cacheCt, $utf8NoBom) }
        else { $contentJson = '{"slogans":[],"tips":[],"notices":[]}' }
    }

    # ── 輸出 data.js ──
    $webCfg = [ordered]@{
        school    = [string]$cfg.school
        sub       = [string]$cfg.sub
        photoSec  = [int]$cfg.photoSec
        sloganSec = [int]$cfg.sloganSec
        tipSec    = [int]$cfg.tipSec
        order     = [string]$cfg.order
    }
    $cfgJson = ConvertTo-Json -InputObject $webCfg -Compress
    $stamp   = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $js = 'window.SIGNAGE={"config":' + $cfgJson + ',"photos":' + $photosJson + ',"content":' + $contentJson + ',"generated":"' + $stamp + '"};'

    $tmp = $dataFile + '.tmp'
    [IO.File]::WriteAllText($tmp, $js, $utf8NoBom)
    Move-Item -LiteralPath $tmp -Destination $dataFile -Force
    return [int]$cfg.refreshMinutes
}

if ($Loop) {
    $mutex = New-Object System.Threading.Mutex($false, 'Global\TongleSignageUpdater')
    if (-not $mutex.WaitOne(0)) { exit }          # 已有一個在背景執行就不重複啟動
}

do {
    $minutes = 5
    try { $minutes = Build-Data } catch { Log ('更新失敗：' + $_.Exception.Message) }
    if (-not $Loop) { break }
    if ($minutes -lt 1) { $minutes = 5 }
    Start-Sleep -Seconds ($minutes * 60)
} while ($true)
