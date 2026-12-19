<#
  Windows 一键安装/更新最新版 PowerShell 7（通用版） v1.1
  ------------------------------------------------------------
  作用：自动检测并安装最新正式版 PowerShell 7（pwsh，x64），已安装时会升级到最新版；
        Windows 自带的 PowerShell 5.1 保持原样，两者可以共存。
  用法：
    1) 双击 Install_Latest_PowerShell.cmd（推荐，会自动请求管理员权限）
    2) 或在管理员 PowerShell 中运行：
         powershell -NoProfile -ExecutionPolicy Bypass -File .\Install_Latest_PowerShell.ps1
  可选参数：
    -Check        只检测当前已装版本与最新版本，不安装（无需管理员）
    -SkipWinget   跳过 winget，直接走官方安装包（MSI / MSIX / ZIP 自动选择）
  安装方式：
    优先用 winget 安装/升级 Microsoft.PowerShell（官方源）；
    winget 不可用或失败时，自动从 GitHub PowerShell/PowerShell 最新 Release 下载官方安装包：
      优先 MSI（旧版发布有）→ 其次 MSIXBUNDLE（7.7+ 主推）→ 最后 win-x64 ZIP（解压到 Program Files 并加 PATH）。
    所有方式都静默执行，完成后自动校验 pwsh 版本。
#>
param(
    [switch]$Check,
    [switch]$SkipWinget,
    [switch]$NoPause
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Continue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

function Test-Admin {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-InstalledPwsh {
    $cands = @((Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'))
    if (${env:ProgramFiles(x86)}) { $cands += (Join-Path ${env:ProgramFiles(x86)} 'PowerShell\7\pwsh.exe') }
    foreach ($c in $cands) {
        if ($c -and (Test-Path -LiteralPath $c)) {
            try {
                $v = (& $c -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()' 2>$null | Select-Object -First 1)
                if ($v) { return [PSCustomObject]@{ Path = $c; Version = ([string]$v).Trim() } }
            } catch { }
        }
    }
    $cmd = Get-Command 'pwsh.exe' -ErrorAction SilentlyContinue
    if ($cmd) {
        try {
            $v = (& $cmd.Source -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.ToString()' 2>$null | Select-Object -First 1)
            if ($v) { return [PSCustomObject]@{ Path = $cmd.Source; Version = ([string]$v).Trim() } }
        } catch { }
    }
    return $null
}

function Get-LatestRelease {
    $api = 'https://api.github.com/repos/PowerShell/PowerShell/releases/latest'
    $headers = @{ 'User-Agent' = 'Windows-PowerShell-Installer'; 'Accept' = 'application/vnd.github+json' }
    $rel = Invoke-RestMethod -Uri $api -Headers $headers -TimeoutSec 40 -ErrorAction Stop
    $tag = ([string]$rel.tag_name) -replace '^v', ''
    $assets = @($rel.assets)
    $msi  = $assets | Where-Object { $_.name -match ('^PowerShell-' + [regex]::Escape($tag) + '-win-x64\.msi$') } | Select-Object -First 1
    if (-not $msi)  { $msi  = $assets | Where-Object { $_.name -match '^PowerShell-[\d\.]+-win-x64\.msi$' } | Select-Object -First 1 }
    $msix = $assets | Where-Object { $_.name -match ('^PowerShell-' + [regex]::Escape($tag) + '\.msixbundle$') } | Select-Object -First 1
    if (-not $msix) { $msix = $assets | Where-Object { $_.name -match '^PowerShell-[\d\.]+\.msixbundle$' } | Select-Object -First 1 }
    $zip  = $assets | Where-Object { $_.name -match ('^PowerShell-' + [regex]::Escape($tag) + '-win-x64\.zip$') } | Select-Object -First 1
    if (-not $zip)  { $zip  = $assets | Where-Object { $_.name -match '^PowerShell-[\d\.]+-win-x64\.zip$' } | Select-Object -First 1 }
    $pick = $null; $kind = ''
    if ($msi) { $pick = $msi; $kind = 'msi' } elseif ($msix) { $pick = $msix; $kind = 'msix' } elseif ($zip) { $pick = $zip; $kind = 'zip' }
    if (-not $pick) { throw '未在最新 Release 中找到 Windows x64 安装包（msi/msix/zip）' }
    return [PSCustomObject]@{
        Version = $tag; Kind = $kind; Name = [string]$pick.name; Url = [string]$pick.browser_download_url; SizeMB = [math]::Round(($pick.size / 1MB), 1)
        HasMsi = [bool]$msi; Msi = $msi; HasMsix = [bool]$msix; Msix = $msix; HasZip = [bool]$zip; Zip = $zip
    }
}

function Test-Newer {
    param([string]$A, [string]$B)   # A 是否比 B 新
    try { return ([version]($A -replace '-.*$', '') -gt [version]($B -replace '-.*$', '')) } catch { return ($A -ne $B) }
}

# ---------- 只检测 ----------
if ($Check) {
    Write-Host ''
    Write-Host '========== PowerShell 7 版本检测 ==========' -ForegroundColor Cyan
    $cur = Get-InstalledPwsh
    if ($cur) { Write-Host ('  已安装: PowerShell ' + $cur.Version + '  (' + $cur.Path + ')') -ForegroundColor Green }
    else { Write-Host '  已安装: 未检测到 PowerShell 7（pwsh）' -ForegroundColor Yellow }
    Write-Host ('  系统自带 Windows PowerShell: ' + $PSVersionTable.PSVersion.ToString() + '（不受影响，继续保留）') -ForegroundColor Gray
    try {
        $lat = Get-LatestRelease
        Write-Host ('  最新正式版: PowerShell ' + $lat.Version + '  （官方包: ' + $lat.Name + ', ' + $lat.SizeMB + ' MB）') -ForegroundColor Cyan
        Write-Host ('  下载地址: ' + $lat.Url) -ForegroundColor DarkGray
        if ($cur -and -not (Test-Newer -A $lat.Version -B $cur.Version)) { Write-Host '  结论: 已是最新，无需安装。' -ForegroundColor Green }
        else { Write-Host '  结论: 需要安装/升级，运行 Install_Latest_PowerShell.cmd 即可。' -ForegroundColor Yellow }
    } catch { Write-Host ('  查询最新版本失败: ' + $_.Exception.Message) -ForegroundColor Red }
    Write-Host ''
    exit 0
}

# ---------- 自动提权 ----------
if (-not (Test-Admin)) {
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
    if ($SkipWinget) { $argLine += ' -SkipWinget' }
    if ($NoPause) { $argLine += ' -NoPause' }
    try { Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argLine | Out-Null; exit 0 }
    catch { Write-Host '未获得管理员权限，已取消。' -ForegroundColor Red; Read-Host '按回车退出' | Out-Null; exit 1 }
}

function Finish {
    param([int]$code = 0)
    if ($Host.Name -eq 'ConsoleHost' -and -not $NoPause) { Read-Host '按回车退出' | Out-Null }
    exit $code
}

function Download-File {
    param([string]$Url, [string]$OutFile)
    for ($try = 1; $try -le 2; $try++) {
        try {
            Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing -TimeoutSec 900 -ErrorAction Stop
            if ((Test-Path -LiteralPath $OutFile) -and ((Get-Item -LiteralPath $OutFile).Length -gt 1MB)) { return $true }
        } catch { Write-Host ('  第 ' + $try + ' 次下载失败: ' + $_.Exception.Message) -ForegroundColor Yellow }
        $curl = Get-Command 'curl.exe' -ErrorAction SilentlyContinue
        if ($curl) {
            try {
                & $curl.Source -L --fail --retry 2 -o $OutFile $Url
                if ((Test-Path -LiteralPath $OutFile) -and ((Get-Item -LiteralPath $OutFile).Length -gt 1MB)) { return $true }
            } catch { }
        }
    }
    return $false
}

# ---------- 直接走官方安装包 ----------
function Install-FromGitHub {
    param($Rel)
    $tmp = Join-Path $env:TEMP ('pwsh_install_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null

    # 1) MSI（旧版发布有）
    if ($Rel.HasMsi) {
        $a = $Rel.Msi; $msi = Join-Path $tmp $a.name
        Write-Host ('[官方包-MSI] 下载 ' + $a.name + '（约 ' + [math]::Round($a.size / 1MB, 1) + ' MB）...') -ForegroundColor Cyan
        if (Download-File -Url $a.browser_download_url -OutFile $msi) {
            $log = Join-Path $env:TEMP 'PowerShell7_install.log'
            $msiArgs = '/i "' + $msi + '" /qn /norestart ADD_PATH=1 REGISTER_MANIFEST=1 ENABLE_PSREMOTING=0 /l*v "' + $log + '"'
            $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList $msiArgs -Wait -PassThru
            Write-Host ('  msiexec 退出码: ' + $p.ExitCode + '（0 或 3010 为成功）  日志: ' + $log) -ForegroundColor DarkGray
            $now = Get-InstalledPwsh
            if (($p.ExitCode -eq 0 -or $p.ExitCode -eq 3010) -and $now -and -not (Test-Newer -A $Rel.Version -B $now.Version)) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue; return $true }
        } else { Write-Host '  MSI 下载失败' -ForegroundColor Yellow }
    }

    # 2) MSIXBUNDLE（PowerShell 7.7+ 主推的安装包）
    if ($Rel.HasMsix) {
        $a = $Rel.Msix; $msix = Join-Path $tmp $a.name
        Write-Host ('[官方包-MSIX] 下载 ' + $a.name + '（约 ' + [math]::Round($a.size / 1MB, 1) + ' MB）...') -ForegroundColor Cyan
        if (Download-File -Url $a.browser_download_url -OutFile $msix) {
            try {
                Add-AppxPackage -Path $msix -ForceApplicationShutdown -ErrorAction Stop
                Write-Host '  MSIX 已为当前用户安装' -ForegroundColor Green
            } catch { Write-Host ('  Add-AppxPackage 未成功: ' + $_.Exception.Message) -ForegroundColor Yellow }
            try {
                Add-AppxProvisionedPackage -Online -PackagePath $msix -SkipLicense -ErrorAction Stop | Out-Null
                Write-Host '  MSIX 已预置给所有用户' -ForegroundColor Green
            } catch { }
            Start-Sleep -Seconds 2
            $now = Get-InstalledPwsh
            if ($now -and -not (Test-Newer -A $Rel.Version -B $now.Version)) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue; return $true }
            Write-Host '  MSIX 方式未生效，尝试 ZIP 便携安装' -ForegroundColor Yellow
        } else { Write-Host '  MSIX 下载失败' -ForegroundColor Yellow }
    }

    # 3) ZIP 便携版（解压到 Program Files\PowerShell\7 并写入系统 PATH）
    if ($Rel.HasZip) {
        $a = $Rel.Zip; $zip = Join-Path $tmp $a.name
        Write-Host ('[官方包-ZIP] 下载 ' + $a.name + '（约 ' + [math]::Round($a.size / 1MB, 1) + ' MB）...') -ForegroundColor Cyan
        if (Download-File -Url $a.browser_download_url -OutFile $zip) {
            $dst = Join-Path $env:ProgramFiles 'PowerShell\7'
            New-Item -ItemType Directory -Path $dst -Force | Out-Null
            try {
                Expand-Archive -Path $zip -DestinationPath $dst -Force -ErrorAction Stop
                Write-Host ('  ZIP 已解压到: ' + $dst) -ForegroundColor Green
            } catch { Write-Host ('  解压失败: ' + $_.Exception.Message) -ForegroundColor Red }
            $mp = [Environment]::GetEnvironmentVariable('Path', 'Machine')
            if (($mp -split ';') -notcontains $dst) {
                try { [Environment]::SetEnvironmentVariable('Path', ($mp.TrimEnd(';') + ';' + $dst), 'Machine'); Write-Host ('  已把 ' + $dst + ' 写入系统 PATH（新开终端生效）') -ForegroundColor Green } catch { }
            }
            Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
            $now = Get-InstalledPwsh
            if ($now -and -not (Test-Newer -A $Rel.Version -B $now.Version)) { return $true }
        } else { Write-Host '  ZIP 下载失败' -ForegroundColor Yellow }
    }

    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    return $false
}

Write-Host ''
Write-Host '========== 一键安装/更新最新版 PowerShell 7 ==========' -ForegroundColor Cyan
$cur = Get-InstalledPwsh
if ($cur) { Write-Host ('当前已安装: PowerShell ' + $cur.Version) -ForegroundColor Gray }
else { Write-Host '当前未安装 PowerShell 7，将进行全新安装' -ForegroundColor Gray }

$latest = $null
try { $latest = Get-LatestRelease; Write-Host ('检测到最新正式版: PowerShell ' + $latest.Version + '（官方包类型: ' + $latest.Kind + '）') -ForegroundColor Cyan }
catch { Write-Host ('无法从 GitHub 获取最新版本信息: ' + $_.Exception.Message) -ForegroundColor Yellow }

if ($cur -and $latest -and -not (Test-Newer -A $latest.Version -B $cur.Version)) {
    Write-Host ('已是最新版本 PowerShell ' + $cur.Version + '，无需安装。') -ForegroundColor Green
    Finish 0
}

$installed = $false

# ---------- 方式一：winget ----------
if (-not $SkipWinget) {
    $wg = Get-Command 'winget.exe' -ErrorAction SilentlyContinue
    if ($wg) {
        Write-Host ''
        $wgAction = 'install'
        if ($cur) { $wgAction = 'upgrade' }
        Write-Host ('[方式一] 使用 winget ' + $wgAction + ' Microsoft.PowerShell（官方源，静默）...') -ForegroundColor Cyan
        $wgArgs = @($wgAction, '--id', 'Microsoft.PowerShell', '--exact', '--source', 'winget', '--silent', '--disable-interactivity', '--accept-package-agreements', '--accept-source-agreements')
        & $wg.Source @wgArgs 2>&1 | ForEach-Object { Write-Host ('  ' + $_) -ForegroundColor DarkGray }
        Start-Sleep -Seconds 2
        $after = Get-InstalledPwsh
        if ($after) {
            if ((-not $latest) -or (-not (Test-Newer -A $latest.Version -B $after.Version))) {
                Write-Host ('winget 安装完成: PowerShell ' + $after.Version) -ForegroundColor Green
                $installed = $true
            } else {
                Write-Host ('winget 执行后版本为 ' + $after.Version + '，低于最新 ' + $latest.Version + '，改用官方安装包') -ForegroundColor Yellow
            }
        } else {
            Write-Host 'winget 安装未生效，改用官方安装包' -ForegroundColor Yellow
        }
    } else {
        Write-Host 'winget 不可用（可能未安装“应用安装程序”），改用官方安装包' -ForegroundColor Yellow
    }
}

# ---------- 方式二：GitHub 官方安装包 ----------
if (-not $installed) {
    if (-not $latest) {
        try { $latest = Get-LatestRelease } catch { Write-Host ('无法获取官方安装包下载地址: ' + $_.Exception.Message) -ForegroundColor Red; Finish 1 }
    }
    Write-Host ''
    Write-Host '[方式二] 使用 GitHub 官方安装包（MSI / MSIX / ZIP 自动回退）' -ForegroundColor Cyan
    $installed = Install-FromGitHub -Rel $latest
}

# ---------- 验证 ----------
Start-Sleep -Seconds 1
$new = Get-InstalledPwsh
Write-Host ''
if ($new -and ((-not $latest) -or (-not (Test-Newer -A $latest.Version -B $new.Version)))) {
    Write-Host ('安装成功：PowerShell ' + $new.Version) -ForegroundColor Green
    Write-Host ('可执行文件: ' + $new.Path) -ForegroundColor Green
    Write-Host '以后新开一个终端（或 Windows Terminal）输入 pwsh 即可使用新版 PowerShell；系统自带的 powershell（5.1）仍在，不会冲突。' -ForegroundColor Gray
    Write-Host '如果提示找不到 pwsh，请重新打开终端（让新的 PATH 生效）或注销一次。' -ForegroundColor Gray
    Finish 0
} else {
    $v = ''; if ($new) { $v = '，当前检测到版本 ' + $new.Version }
    Write-Host ('安装未达到最新版本' + $v + '。请查看上面的输出，或到 https://github.com/PowerShell/PowerShell/releases 手动下载安装。') -ForegroundColor Red
    Finish 1
}