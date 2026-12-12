<#
.SYNOPSIS
    mobile-agy-kit Windows 电脑端私人大脑启动与配置脚本

.DESCRIPTION
    与 Android Termux 共用同一个私有大脑 Git 仓库（默认 ~/brain）：
      - 启动前 15s 限时 git pull --rebase --autostash
      - 顶部展示 brain-remind 周期提醒小闹表
      - 支持 -RemoteControl 一键开启 Antigravity CLI 远程控制（手机浏览器直连操控电脑）
      - 退出自动 git commit + push 同步回云端
      - 支持 -Capture 快速速记、-Remind 查看提醒、-Install 一键配置 Windows 环境

.EXAMPLE
    .\pc\brain.ps1 -Install
    .\pc\brain.ps1
    .\pc\brain.ps1 -RemoteControl
    .\pc\brain.ps1 -Capture "下午三点前提交报销"
    .\pc\brain.ps1 -SyncOnly
#>

[CmdletBinding(PositionalBinding = $false)]
param(
    [switch]$RemoteControl,
    [string]$BrainDir = $(if ($env:BRAIN_DIR) { $env:BRAIN_DIR } else { Join-Path $HOME "brain" }),
    [switch]$NoSync,
    [switch]$SyncOnly,
    [string]$Capture = "",
    [switch]$Remind,
    [switch]$Install,
    [int]$SyncTimeoutSec = 15,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$AgyArgs = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

try {
    [Console]::InputEncoding  = [System.Text.UTF8Encoding]::new($false)
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    $OutputEncoding = [System.Text.UTF8Encoding]::new($false)
} catch {
    # 非交互宿主机忽略编码设置错误
}

$ScriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$KitRoot    = Split-Path -Parent $ScriptRoot
$LocalBin   = Join-Path $HOME ".local\bin"
$env:BRAIN_DIR = $BrainDir

if ($env:PATH -notlike "*$LocalBin*") {
    $env:PATH = "$LocalBin;$env:PATH"
}

function Find-Python {
    foreach ($cmd in @("python3", "python", "py")) {
        $found = Get-Command $cmd -ErrorAction SilentlyContinue
        if ($found) { return $found.Source }
    }
    return $null
}

function Invoke-GitWithTimeout {
    param(
        [string[]]$GitArgs,
        [int]$TimeoutSec = 15
    )
    $gitExe = Get-Command git -ErrorAction SilentlyContinue
    if (-not $gitExe) { return 127 }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $gitExe.Source
    $psi.WorkingDirectory = $BrainDir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables["GIT_TERMINAL_PROMPT"] = "0"
    if (-not $env:GIT_SSH_COMMAND) {
        $psi.EnvironmentVariables["GIT_SSH_COMMAND"] = "ssh -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new"
    }
    $escaped = $GitArgs | ForEach-Object {
        if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
    }
    $psi.Arguments = ($escaped -join " ")

    $proc = [System.Diagnostics.Process]::Start($psi)
    if (-not $proc.WaitForExit($TimeoutSec * 1000)) {
        try { $proc.Kill() } catch {}
        return 124
    }
    return $proc.ExitCode
}

function Test-GitRemote {
    if (-not (Test-Path (Join-Path $BrainDir ".git"))) { return $false }
    $remotes = & git -C $BrainDir remote 2>$null
    return [bool]($remotes -and ($remotes.Trim().Length -gt 0))
}

function Invoke-BrainPull {
    if ($NoSync) { return }
    if (-not (Test-GitRemote)) { return }

    Write-Host "⟳ 正在同步云端大脑 (限时 ${SyncTimeoutSec}s)..." -ForegroundColor DarkGray
    $rc = Invoke-GitWithTimeout -GitArgs @("pull", "--rebase", "--autostash", "--quiet") -TimeoutSec $SyncTimeoutSec
    if ($rc -eq 0) {
        Write-Host "✓ 云端大脑已同步" -ForegroundColor Green
    } elseif ($rc -eq 124) {
        Write-Host "⚠ 同步超过 ${SyncTimeoutSec}s 已跳过，继续使用本地大脑" -ForegroundColor Yellow
    } else {
        if ((Test-Path (Join-Path $BrainDir ".git\rebase-merge")) -or (Test-Path (Join-Path $BrainDir ".git\rebase-apply"))) {
            & git -C $BrainDir rebase --abort 2>$null | Out-Null
            Write-Host "⚠ 检测到同步冲突已自动回滚 rebase，请手动检查 git status" -ForegroundColor Yellow
        } else {
            Write-Host "⚠ 当前离线或远端不可达，继续使用本地大脑" -ForegroundColor Yellow
        }
    }
}

function Invoke-BrainPush {
    if ($NoSync) { return }
    if (-not (Test-Path (Join-Path $BrainDir ".git"))) { return }

    $dirty = & git -C $BrainDir status --porcelain 2>$null
    if ($dirty) {
        $stamp = Get-Date -Format "yyyy-MM-dd HH:mm"
        $msg = "sync(windows): $stamp"
        & git -C $BrainDir add -A 2>$null | Out-Null
        & git -C $BrainDir commit -m $msg --quiet 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "✓ 已本地提交: $msg" -ForegroundColor Green
        }
    }

    if (-not (Test-GitRemote)) { return }
    $rc = Invoke-GitWithTimeout -GitArgs @("push", "-u", "origin", "HEAD", "--quiet") -TimeoutSec $SyncTimeoutSec
    if ($rc -eq 0) {
        Write-Host "✓ 已推送至云端大脑" -ForegroundColor Green
    } else {
        Write-Host "⚠ 推送未完成（可能离线），本地提交已安全保留" -ForegroundColor Yellow
    }
}

function Show-RemindBanner {
    $py = Find-Python
    $remindScript = Join-Path $LocalBin "brain-remind"
    if (-not (Test-Path $remindScript)) {
        $remindScript = Join-Path $KitRoot "bin\brain-remind"
    }
    if ($py -and (Test-Path $remindScript)) {
        if ($Remind) {
            & $py $remindScript list
        } else {
            & $py $remindScript banner
        }
    }
}

function Invoke-QuickCapture {
    param([string]$Text)
    $today = Get-Date -Format "yyyy-MM-dd"
    $now   = Get-Date -Format "HH:mm"
    $inboxDir = Join-Path $BrainDir "inbox"
    New-Item -ItemType Directory -Force -Path $inboxDir | Out-Null
    $targetFile = Join-Path $inboxDir "$today.md"
    if (-not (Test-Path $targetFile)) {
        [System.IO.File]::WriteAllText($targetFile, "# $today 灵感收件箱`n`n", [System.Text.UTF8Encoding]::new($false))
    }
    [System.IO.File]::AppendAllText($targetFile, "- [$now] $Text`n", [System.Text.UTF8Encoding]::new($false))
    Write-Host "✓ 已速记 → inbox\$today.md [$now]" -ForegroundColor Green
    Invoke-BrainPush
}

function Install-WindowsKit {
    Write-Host "==> 配置 Windows mobile-agy-kit 双端环境" -ForegroundColor Cyan

    New-Item -ItemType Directory -Force -Path $LocalBin | Out-Null

    # 1. 安装 brain-remind 及其 .cmd 包装（确保 .agents/hooks.json 在 Windows cmd /c 下可直接执行）
    $srcRemind = Join-Path $KitRoot "bin\brain-remind"
    $dstRemind = Join-Path $LocalBin "brain-remind"
    if (Test-Path $srcRemind) {
        Copy-Item -Force $srcRemind $dstRemind
        $cmdWrapper = "@echo off`r`nwhere python3 >nul 2>nul && (python3 `"%~dp0brain-remind`" %* & exit /b %errorlevel%)`r`npython `"%~dp0brain-remind`" %*`r`n"
        [System.IO.File]::WriteAllText((Join-Path $LocalBin "brain-remind.cmd"), $cmdWrapper, [System.Text.ASCIIEncoding]::new())
        Write-Host "  [OK] 已安装 brain-remind + brain-remind.cmd → $LocalBin" -ForegroundColor Green
    }

    # 2. 将 ~/.local/bin 加入用户 PATH（幂等）
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if (-not $userPath) { $userPath = "" }
    if ($userPath -notlike "*$LocalBin*") {
        $newPath = if ($userPath) { "$LocalBin;$userPath" } else { $LocalBin }
        [Environment]::SetEnvironmentVariable("Path", $newPath, "User")
        Write-Host "  [OK] 已将 $LocalBin 加入用户 PATH" -ForegroundColor Green
    }

    # 3. 合并 ~/.gemini/antigravity-cli/settings.json（启用 usageIndicators: ["context", "quota"]）
    $agyDir = Join-Path $HOME ".gemini\antigravity-cli"
    $agySettings = Join-Path $agyDir "settings.json"
    New-Item -ItemType Directory -Force -Path $agyDir | Out-Null

    $settingsObj = @{}
    if (Test-Path $agySettings) {
        try {
            $parsed = Get-Content -Raw -Encoding UTF8 $agySettings | ConvertFrom-Json
            foreach ($prop in $parsed.PSObject.Properties) {
                $settingsObj[$prop.Name] = $prop.Value
            }
        } catch {
            Copy-Item -Force $agySettings "$agySettings.bak"
            $settingsObj = @{}
        }
    }
    if (-not $settingsObj.ContainsKey('$schema')) {
        $settingsObj['$schema'] = "https://antigravity.google/schemas/v1/settings.json"
    }
    $indicators = New-Object System.Collections.Generic.List[string]
    if ($settingsObj.ContainsKey("usageIndicators") -and $settingsObj["usageIndicators"]) {
        foreach ($item in $settingsObj["usageIndicators"]) {
            if (-not $indicators.Contains([string]$item)) { $indicators.Add([string]$item) }
        }
    }
    foreach ($req in @("context", "quota")) {
        if (-not $indicators.Contains($req)) { $indicators.Add($req) }
    }
    $settingsObj["usageIndicators"] = @($indicators)
    $jsonText = ($settingsObj | ConvertTo-Json -Depth 10) + "`n"
    [System.IO.File]::WriteAllText($agySettings, $jsonText, [System.Text.UTF8Encoding]::new($false))
    Write-Host "  [OK] 已更新 $agySettings (usageIndicators: context, quota)" -ForegroundColor Green

    # 4. 初始化 ~/brain 模板（不覆盖已有文件）
    foreach ($sub in @("inbox", "notes", "projects", ".agents\skills\personal-brain")) {
        New-Item -ItemType Directory -Force -Path (Join-Path $BrainDir $sub) | Out-Null
    }
    $templatePairs = @(
        @("templates\AGENTS.md", "AGENTS.md"),
        @("templates\reminders.json", "reminders.json"),
        @("templates\.gitignore", ".gitignore"),
        @("templates\.agents\hooks.json", ".agents\hooks.json"),
        @("templates\.agents\skills\personal-brain\SKILL.md", ".agents\skills\personal-brain\SKILL.md")
    )
    foreach ($pair in $templatePairs) {
        $s = Join-Path $KitRoot $pair[0]
        $d = Join-Path $BrainDir $pair[1]
        if ((Test-Path $s) -and (-not (Test-Path $d))) {
            Copy-Item $s $d
        }
    }
    foreach ($sub in @("inbox", "notes", "projects")) {
        $subPath = Join-Path $BrainDir $sub
        if (-not (Get-ChildItem -Force -Path $subPath)) {
            New-Item -ItemType File -Force -Path (Join-Path $subPath ".gitkeep") | Out-Null
        }
    }
    if (-not (Test-Path (Join-Path $BrainDir ".git"))) {
        & git -C $BrainDir init -b main 2>$null | Out-Null
    }
    Write-Host "  [OK] 已就绪私人大脑目录: $BrainDir" -ForegroundColor Green

    # 5. 写入 PowerShell Profile 便捷命令（幂等）
    $profilePath = $PROFILE
    if ($profilePath) {
        $profileDir = Split-Path -Parent $profilePath
        New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
        if (-not (Test-Path $profilePath)) {
            New-Item -ItemType File -Force -Path $profilePath | Out-Null
        }
        $existingProfile = Get-Content -Raw -Encoding UTF8 $profilePath
        $markerStart = "# >>> mobile-agy-kit >>>"
        $markerEnd   = "# <<< mobile-agy-kit <<<"
        $selfScript  = $MyInvocation.MyCommand.Path
        $block = @"
$markerStart
`$env:BRAIN_DIR = "$BrainDir"
function brain    { & "$selfScript" @args }
function ai       { & "$selfScript" @args }
function brain-rc { & "$selfScript" -RemoteControl @args }
function q        { param([Parameter(ValueFromRemainingArguments=`$true)][string[]]`$t) & "$selfScript" -Capture (`$t -join " ") }
$markerEnd
"@
        if ($existingProfile -and $existingProfile.Contains($markerStart) -and $existingProfile.Contains($markerEnd)) {
            $pattern = [regex]::Escape($markerStart) + "[\s\S]*?" + [regex]::Escape($markerEnd)
            $updated = [regex]::Replace($existingProfile, $pattern, $block)
        } else {
            $updated = if ($existingProfile) { $existingProfile.TrimEnd() + "`n`n" + $block + "`n" } else { $block + "`n" }
        }
        [System.IO.File]::WriteAllText($profilePath, $updated, [System.Text.UTF8Encoding]::new($false))
        Write-Host "  [OK] 已写入 PowerShell Profile 快捷命令 (brain / ai / brain-rc / q)" -ForegroundColor Green
    }

    Write-Host ""
    Write-Host "🎉 Windows 端配置完成！重启 PowerShell 后可用：" -ForegroundColor Green
    Write-Host "  brain            # 启动私人大脑（自动同步 + 小闹表）"
    Write-Host "  brain-rc         # 启动并开启 -RemoteControl（手机浏览器访问 antigravity.google.com 远程控制）"
    Write-Host "  q 突然想到的灵感  # 1 秒速记并同步"
}

# ---------- 主流程 ----------
if ($Install) {
    Install-WindowsKit
    exit 0
}

New-Item -ItemType Directory -Force -Path $BrainDir | Out-Null

if ($Capture) {
    Invoke-QuickCapture -Text $Capture
    exit 0
}

if ($Remind) {
    Show-RemindBanner
    exit 0
}

if ($SyncOnly) {
    Invoke-BrainPull
    Invoke-BrainPush
    exit 0
}

$agyCmd = Get-Command agy -ErrorAction SilentlyContinue
if (-not $agyCmd) {
    Write-Host "[ERR] 未找到 Antigravity CLI (agy)。请先安装 Windows 版 agy：" -ForegroundColor Red
    Write-Host "      curl -fsSL https://antigravity.google/cli/install.cmd -o install.cmd && install.cmd" -ForegroundColor Yellow
    exit 127
}

Invoke-BrainPull
Show-RemindBanner

$launchArgs = New-Object System.Collections.Generic.List[string]
if ($RemoteControl) {
    $launchArgs.Add("--remote-control")
    Write-Host "📡 已启用 Remote Control：手机浏览器打开 https://antigravity.google.com 即可远程操控本机大脑" -ForegroundColor Cyan
}
foreach ($a in $AgyArgs) {
    $launchArgs.Add($a)
}

Push-Location $BrainDir
$exitCode = 0
try {
    & $agyCmd.Source @launchArgs
    if ($null -ne $LASTEXITCODE) { $exitCode = $LASTEXITCODE }
} finally {
    Pop-Location
    Invoke-BrainPush
}

exit $exitCode
