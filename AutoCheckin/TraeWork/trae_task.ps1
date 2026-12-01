# ============================================================
# TRAE daily check-in task wrapper (python edition)
#
# 2026-12-01 改造：checkin.js -> vendor/trae-checkin/trae_checkin.py
#   旧脚本只读 accessToken，14 天到期必断（11-27 断签即此因）；
#   新脚本用 refreshToken 链式续期 + 设备 ECDSA 证明，登录一次后可长期自动。
#
# 前置：vendor/trae-checkin/accounts.json
#   由 trae_get_token.py --accounts 生成（需先在 TRAE 客户端登录一次）
# ============================================================

$ErrorActionPreference = "Continue"
# 本机配置外置于 config.local.json;向上查找并 dot-source
$__d = Split-Path -Parent $MyInvocation.MyCommand.Definition
$__lc = $null
while ($__d) {
  $__cand = Join-Path $__d 'load-config.ps1'
  if (Test-Path $__cand) { $__lc = $__cand; break }
  $__parent = Split-Path -Parent $__d
  if ($__parent -eq $__d) { break }
  $__d = $__parent
}
if (-not $__lc) { Write-Error 'load-config.ps1 not found'; exit 1 }
. $__lc

$PyExe     = $cfg.python
$Root      = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$Script    = Join-Path $Root 'vendor\trae-checkin\trae_checkin.py'
$Accounts  = Join-Path $Root 'vendor\trae-checkin\accounts.json'
$SharedLog = Join-Path $PSScriptRoot '..\checkin.log'
$OwnLog    = Join-Path $PSScriptRoot 'checkin.log'

function Write-Result([string]$Status, [string]$Message) {
  $now = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
  $line = "$now  [TRAE]  [$Status] $Message"
  Add-Content -Path $SharedLog -Value $line -Encoding UTF8
  Add-Content -Path $OwnLog -Value $line -Encoding UTF8
}

# ---- 1) Skip if today's TRAE success is already logged ----
if (Test-Path $SharedLog) {
    $todayDash  = Get-Date -Format 'yyyy-MM-dd'
    $todaySlash = Get-Date -Format 'yyyy/M/d'
    $hit = Get-Content $SharedLog -Encoding UTF8 -ErrorAction SilentlyContinue |
           Where-Object { ($_ -like "*$todayDash*" -or $_ -like "*$todaySlash*") -and
                          ($_ -match '\[TRAE\]') -and ($_ -match '\[OK\]') }
    if ($hit) { exit 0 }
}

# ---- 2) Preflight ----
if (-not (Test-Path $PyExe))    { Write-Result 'FAIL' "python not found: $PyExe"; exit 3 }
if (-not (Test-Path $Script))   { Write-Result 'FAIL' "script not found: $Script"; exit 3 }

# 凭据来源：优先 accounts.json（trae_get_token.py --accounts 导出）；
# 不存在时脚本会自动读客户端 storage.json（已装 cryptography，可自解密）。
$HasAccounts = Test-Path $Accounts
if (-not $HasAccounts) {
    $candidates = @(
        (Join-Path $env:APPDATA 'Trae CN\User\globalStorage\storage.json'),
        (Join-Path $env:APPDATA 'TRAE SOLO CN\User\globalStorage\storage.json')
    )
    if (-not ($candidates | Where-Object { Test-Path $_ })) {
        Write-Result 'FAIL' 'no credential source: accounts.json missing and TRAE client storage.json not found'
        exit 4
    }
}

# ---- 3) Run ----
# 服务端 9074（参与用户太多）是限流，脚本每轮换一个新临时设备号。
# 单次调度只跑一轮很容易撞上，因此这里做多轮重试：清冷却 -> 跑 -> 判定。
# 凭据类硬失败（鉴权/过期）立即中止，不做无意义重试。
$Dir = Split-Path -Parent $Script
if ($HasAccounts) {
    $env:TRAE_ACCOUNTS = (Get-Content $Accounts -Raw -Encoding UTF8).Trim()
} else {
    Remove-Item Env:TRAE_ACCOUNTS -ErrorAction SilentlyContinue
}
$env:PYTHONUTF8    = '1'
$env:PYTHONIOENCODING = 'utf-8'
# PowerShell 5.1 默认按 GBK 解码子进程 stdout，会把 python 的 UTF-8 打成乱码，
# 导致下面所有中文关键字判定失效。子进程结束即随本脚本退出，无需还原。
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$ClearCooldown = "import json,os;p=os.path.join(r'$Dir','.trae_checkin_state.json');d=json.load(open(p,encoding='utf-8')) if os.path.exists(p) else {};d['cooldown']={};json.dump(d,open(p,'w',encoding='utf-8'),ensure_ascii=False)"

$out = ''
for ($i = 1; $i -le 4; $i++) {
    & $PyExe -c $ClearCooldown 2>$null | Out-Null
    $out = (& $PyExe $Script 2>&1 | Out-String)
    Add-Content -Path $OwnLog -Value $out -Encoding UTF8
    if ($out -match '签到成功' -or $out -match '已签到') { break }
    if ($out -match '鉴权失败' -or $out -match '\[凭据\]') { break }
    Start-Sleep -Seconds 2
}

# ---- 4) Judge ----
if ($out -match '签到成功' -or $out -match '已签到') {
    Write-Result 'OK' 'checked_in'
    exit 0
}
$tail = ($out -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 1)
if (-not $tail) { $tail = 'no output' }
Write-Result 'FAIL' $tail
exit 5
