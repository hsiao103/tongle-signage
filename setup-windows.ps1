# 同樂電子看板：Windows 一步一步設定精靈
# 雙擊 setup-windows.bat 執行。每個步驟都會先問你，按 Enter = 同意（Y）。
# 想移除所有排程：setup-windows.bat 以命令列加 -Remove
param([switch]$Remove, [string]$TargetUser)

$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

$here      = Split-Path -Parent $MyInvocation.MyCommand.Path
$taskNames = @('TongleSignage-Start', 'TongleSignage-Watchdog', 'TongleSignage-DailyRestart')

function Say($t, $c = 'White') { Write-Host $t -ForegroundColor $c }
function Step($n, $t) { Write-Host ''; Say ('=== 步驟 {0}：{1} ===' -f $n, $t) 'Cyan' }
function Ok($t)   { Say ('  [完成] ' + $t) 'Green' }
function Warn($t) { Say ('  [注意] ' + $t) 'Yellow' }
function Ask($q)  { $a = Read-Host ($q + ' (Y/n)'); return ($a -eq '' -or $a -match '^[Yy]') }

# ── 需要系統管理員權限（建立「登入時啟動」排程要用）──
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Say '需要系統管理員權限，將跳出「使用者帳戶控制」視窗，請按「是」。' 'Yellow'
    $argList = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -TargetUser "{1}\{2}"' -f $PSCommandPath, $env:USERDOMAIN, $env:USERNAME
    if ($Remove) { $argList += ' -Remove' }
    try { Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs } catch { Say '已取消。' 'Red' }
    exit
}
if (-not $TargetUser) { $TargetUser = '{0}\{1}' -f $env:USERDOMAIN, $env:USERNAME }
$sameUser = ($TargetUser -eq ('{0}\{1}' -f $env:USERDOMAIN, $env:USERNAME))

Say '同樂電子看板 — Windows 設定精靈' 'Cyan'
Say ('看板使用的帳號：' + $TargetUser)

# ── 移除模式 ──
if ($Remove) {
    foreach ($n in $taskNames) { Unregister-ScheduledTask -TaskName $n -Confirm:$false -ErrorAction SilentlyContinue }
    Ok '已移除三個看板排程。'
    Read-Host '按 Enter 結束'; exit
}

# ── 步驟 1：檢查檔案 ──
Step 1 '檢查檔案是否齊全'
foreach ($f in @('index.html', 'update-data.ps1', 'start-signage.bat', 'watchdog.ps1', 'settings.json')) {
    if (Test-Path (Join-Path $here $f)) { Ok ('找到 ' + $f) } else { Warn ('缺少 ' + $f + '（請確認所有檔案都放在同一個資料夾）') }
}
if ($here -match '[^\x00-\x7F]' -or $here -match '\s') { Warn ('目前資料夾路徑含中文或空格：' + $here + '。建議整個資料夾搬到 C:\signage 再重跑本精靈。') }

# ── 步驟 2：檢查照片資料夾與 Google Sheet ──
Step 2 '檢查照片資料夾與 Google Sheet 連線'
$cfg = $null
try { $cfg = Get-Content -LiteralPath (Join-Path $here 'settings.json') -Raw -Encoding UTF8 | ConvertFrom-Json } catch { Warn 'settings.json 讀取失敗，請確認格式。' }
if ($cfg) {
    $root = ([string]$cfg.photoPath).Replace('/', '\')
    if (Test-Path -LiteralPath $root) {
        Ok ('連得到照片資料夾：' + $root)
        $top = @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Select-Object -First 6 | ForEach-Object { $_.Name })
        if ($top.Count -gt 0) { Say ('  最上層資料夾：' + ($top -join '、')) } else { Warn '資料夾裡沒有看到年度資料夾（例如 115年度）。' }
    } else {
        Warn ('連不到照片資料夾：' + $root)
        Warn '請確認 settings.json 的 photoPath，以及這台電腦登入的帳號有讀取權限。'
    }
    if ([string]::IsNullOrWhiteSpace([string]$cfg.sheetApi)) {
        Warn 'settings.json 的 sheetApi 還沒填，標語／新知／公告不會顯示。'
    } else {
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
        try { $null = Invoke-WebRequest -Uri ([string]$cfg.sheetApi) -UseBasicParsing -TimeoutSec 30; Ok 'Google Sheet 網址可以連線' }
        catch { Warn ('Google Sheet 網址連線失敗：' + $_.Exception.Message) }
    }
}

# ── 步驟 3：電源 ──
Step 3 '電源設定：永不睡眠、永不關閉螢幕'
if (Ask '要設定嗎？') {
    foreach ($a in @('monitor-timeout-ac', 'monitor-timeout-dc', 'standby-timeout-ac', 'standby-timeout-dc', 'hibernate-timeout-ac', 'hibernate-timeout-dc')) {
        & powercfg /change $a 0 | Out-Null
    }
    if ($LASTEXITCODE -eq 0) { Ok '已設定為永不睡眠、永不關閉螢幕。' } else { Warn '部分電源設定沒有成功，請到「設定 > 系統 > 電源」手動檢查。' }
}

# ── 步驟 4：螢幕保護 ──
Step 4 '關閉螢幕保護程式與螢幕保護鎖定'
if (Ask '要關閉嗎？') {
    if ($sameUser) {
        try {
            Set-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name 'ScreenSaveActive' -Value '0'
            Set-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name 'ScreenSaverIsSecure' -Value '0'
            Ok '已關閉螢幕保護程式。'
        } catch { Warn ('設定失敗：' + $_.Exception.Message) }
    } else {
        Warn '你是用另一個管理員帳號執行，無法替看板帳號設定。請改用看板帳號登入後重跑，或到「設定 > 個人化 > 鎖定畫面 > 螢幕保護程式」手動選「無」。'
    }
}

# ── 步驟 5：工作排程 ──
Step 5 '建立自動排程（開機登入就啟動、當掉自動拉起、每天定時重啟）'
if (Ask '要建立嗎？') {
    $t = Read-Host '每週一到週五幾點自動重新啟動看板？格式 HH:mm，直接按 Enter = 06:30'
    if ([string]::IsNullOrWhiteSpace($t)) { $t = '06:30' }
    try { $at = [datetime]::ParseExact($t, 'HH:mm', $null) } catch { Warn '時間格式不對，改用 06:30'; $at = [datetime]::ParseExact('06:30', 'HH:mm', $null) }

    foreach ($n in $taskNames) { Unregister-ScheduledTask -TaskName $n -Confirm:$false -ErrorAction SilentlyContinue }

    $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $cmdExe = Join-Path $env:SystemRoot 'System32\cmd.exe'
    $wd  = Join-Path $here 'watchdog.ps1'
    $bat = Join-Path $here 'start-signage.bat'
    $principal = New-ScheduledTaskPrincipal -UserId $TargetUser -LogonType Interactive -RunLevel Limited
    $settings  = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    $wdArg = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $wd + '"'

    try {
        $a1 = New-ScheduledTaskAction -Execute $cmdExe -Argument ('/c "' + $bat + '"') -WorkingDirectory $here
        $t1 = New-ScheduledTaskTrigger -AtLogOn -User $TargetUser
        Register-ScheduledTask -TaskName $taskNames[0] -Action $a1 -Trigger $t1 -Principal $principal -Settings $settings -Description '同樂電子看板：登入後自動啟動' | Out-Null

        $a2 = New-ScheduledTaskAction -Execute $psExe -Argument $wdArg -WorkingDirectory $here
        $t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(2) -RepetitionInterval (New-TimeSpan -Minutes 10) -RepetitionDuration (New-TimeSpan -Days 3650)
        Register-ScheduledTask -TaskName $taskNames[1] -Action $a2 -Trigger $t2 -Principal $principal -Settings $settings -Description '同樂電子看板：每 10 分鐘檢查，看板不見就重新啟動' | Out-Null

        $a3 = New-ScheduledTaskAction -Execute $psExe -Argument ($wdArg + ' -Restart') -WorkingDirectory $here
        $t3 = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Monday, Tuesday, Wednesday, Thursday, Friday -At $at
        Register-ScheduledTask -TaskName $taskNames[2] -Action $a3 -Trigger $t3 -Principal $principal -Settings $settings -Description '同樂電子看板：週一到週五定時重啟' | Out-Null

        foreach ($n in $taskNames) {
            $st = Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
            if ($st) { Ok ('{0}（狀態：{1}）' -f $n, $st.State) } else { Warn ($n + ' 建立失敗') }
        }
        Say ('  每日重啟時間：週一到週五 ' + $at.ToString('HH:mm')) 'Gray'
    } catch {
        Warn ('建立排程失敗：' + $_.Exception.Message)
    }
}

# ── 步驟 6：需要你手動做的 4 件事 ──
Step 6 '以下 4 件事無法由程式代勞，請依手冊逐項完成'
Say '  1. Windows Update：設定「使用時間」，避免上班時間自動重開機。' 'Yellow'
Say '     設定 > Windows Update > 進階選項 > 使用時間 > 手動 > 06:00 到 23:00' 'Gray'
Say '  2. 通知：開啟「勿擾模式」，避免跳出通知蓋住看板。' 'Yellow'
Say '     設定 > 系統 > 通知 > 勿擾模式' 'Gray'
Say '  3. 自動登入：停電重開機後要能自己進到桌面（建議用專用的一般使用者帳號）。' 'Yellow'
Say '     Win+R 輸入 netplwiz > 取消勾選「使用者必須輸入使用者名稱和密碼」' 'Gray'
Say '  4. 來電自動開機：到 BIOS 設定「AC Power Loss = Power On」。' 'Yellow'
Say '     （各品牌進入方式不同，請參考手冊或詢問廠商）' 'Gray'

# ── 步驟 7：試跑 ──
Step 7 '現在試跑看板'
if (Ask '要現在啟動看板嗎？（會全螢幕開啟，按 Alt+F4 可關閉）') {
    Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') -ArgumentList ('/c "' + (Join-Path $here 'start-signage.bat') + '"') -WorkingDirectory $here
    Ok '已啟動。'
}
Write-Host ''
Say '設定精靈結束。要移除排程時，請在命令列執行：setup-windows.bat -Remove' 'Cyan'
Read-Host '按 Enter 關閉視窗'
