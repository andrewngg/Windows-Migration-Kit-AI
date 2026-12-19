<#
  Windows 10 / 11 恢复 Windows 自动更新（通用版） v1.0
  ------------------------------------------------------------
  作用：把“一键精简优化”脚本里关闭的更新相关设置恢复为系统默认，重新开启自动更新。
  用法：
    1) 双击 Windows_EnableAutoUpdate.cmd（推荐，自动请求管理员权限）
    2) 或在管理员 PowerShell 中运行：
         powershell -NoProfile -ExecutionPolicy Bypass -File .\Windows_EnableAutoUpdate.ps1
  可选参数：
    -KeepVersionLock  只恢复更新服务、不删除“锁定大版本”策略（Win10 仍留在 22H2，Win11 仍留在当前大版本，只收当前版本内更新）
    -NoScan           改完不立即触发扫描（默认会触发一次更新检测）
    -List             只显示将要做的事，不做任何修改（无需管理员）
  注意：默认会解除大版本锁定，Win10 22H2 之后可能再次收到升级 Windows 11 的推荐/推送。
#>
param(
    [switch]$KeepVersionLock,
    [switch]$NoScan,
    [switch]$List
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = 'Continue'

# 识别当前系统
$osInfo = Get-CimInstance Win32_OperatingSystem
$osBuild = [int]$osInfo.BuildNumber
if ($osBuild -ge 22000) { $OSKind = 'Win11' } else { $OSKind = 'Win10' }

function Test-Admin {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if ($List) {
    Write-Host ''
    Write-Host '========== Windows 自动更新恢复（通用版）—— 将执行的操作预览 ==========' -ForegroundColor Cyan
    Write-Host ("  当前系统: " + $osInfo.Caption + " | Build " + $osBuild + " | 识别为: " + $OSKind)
    Write-Host '  1. 删除更新阻断策略：NoAutoUpdate、SetDisableUXWUAccess、AU\NoAutoUpdate、DetectionFrequencyEnabled、RescheduleWaitTimeEnabled、TargetGroupEnabled'
    if ($KeepVersionLock) {
        Write-Host '  2. 保留大版本锁定策略（TargetReleaseVersion* 不删除）：只恢复当前版本内的更新'
    } else {
        Write-Host '  2. 删除大版本锁定策略：TargetReleaseVersion、TargetReleaseVersionInfo、ProductVersion（解除锁定，重新接收大版本更新）'
    }
    Write-Host '  3. 恢复传递优化策略：删除 DeliveryOptimization\DODownloadMode（恢复系统默认）'
    Write-Host '  4. 恢复更新相关服务启动类型：wuauserv=手动、BITS=手动、UsoSvc=自动(延迟)、WaaSMedicSvc=手动、DoSvc=自动(延迟)、TrustedInstaller=手动，并尝试启动 wuauserv / UsoSvc'
    Write-Host '  5. 重新启用被禁用的更新相关计划任务：UpdateOrchestrator、WindowsUpdate、InstallService、WaaSMedic、UNP 下的任务'
    if (-not $NoScan) { Write-Host '  6. 触发一次 Windows Update 检测扫描' }
    Write-Host '  说明：不改动 Defender、防火墙，也不安装驱动或软件。'
    Write-Host ''
    exit 0
}

# 自动提权
if (-not (Test-Admin)) {
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
    if ($KeepVersionLock) { $argLine += ' -KeepVersionLock' }
    if ($NoScan) { $argLine += ' -NoScan' }
    try { Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argLine | Out-Null; exit 0 }
    catch { Write-Host '未获得管理员权限，已取消。' -ForegroundColor Red; Read-Host '按回车退出' | Out-Null; exit 1 }
}

function Say { param([string]$m, [string]$c = 'Gray') Write-Host $m -ForegroundColor $c }
function Remove-RegValue {
    param([string]$Path, [string]$Name)
    if (Test-Path -Path $Path) {
        $k = Get-Item -Path $Path
        if (@($k.GetValueNames()) -contains $Name) {
            Remove-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue
            Say ("  已删除注册表值: " + $Name) 'Green'
        } else { Say ("  本就不存在: " + $Name) 'DarkGray' }
    } else { Say ("  注册表项不存在: " + $Path) 'DarkGray' }
}

Say ''
Say ("========== 恢复 Windows 自动更新（" + $OSKind + " / Build " + $osBuild + "） ==========") 'Cyan'

# 1) 删除阻断自动更新的策略
Say '[1/5] 清理更新阻断策略' 'Cyan'
$wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
foreach ($n in @('NoAutoUpdate','SetDisableUXWUAccess','TargetGroupEnabled')) { Remove-RegValue -Path $wu -Name $n }
$au = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
foreach ($n in @('NoAutoUpdate','DetectionFrequencyEnabled','RescheduleWaitTimeEnabled')) { Remove-RegValue -Path $au -Name $n }
if (Test-Path -Path $au) {
    $k = Get-Item -Path $au
    if (@($k.GetValueNames()).Count -eq 0 -and @(Get-ChildItem -Path $au -ErrorAction SilentlyContinue).Count -eq 0) {
        Remove-Item -Path $au -Force -ErrorAction SilentlyContinue
        Say '  AU 子项已空，已删除' 'Green'
    }
}

# 2) 大版本锁定
Say '[2/5] 大版本锁定策略' 'Cyan'
if ($KeepVersionLock) {
    Say '  已指定 -KeepVersionLock：保留 TargetReleaseVersion 相关值，只恢复当前大版本内的更新' 'Yellow'
} else {
    foreach ($n in @('TargetReleaseVersion','TargetReleaseVersionInfo','ProductVersion')) { Remove-RegValue -Path $wu -Name $n }
}

# 3) 传递优化策略恢复默认
Say '[3/5] 传递优化策略' 'Cyan'
Remove-RegValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' -Name 'DODownloadMode'

# 4) 恢复更新相关服务启动类型
Say '[4/5] 恢复更新相关服务' 'Cyan'
$svcs = @(
    @{ Name = 'wuauserv';       Start = 3; Delayed = 0; Note = 'Windows Update（手动）' },
    @{ Name = 'BITS';           Start = 3; Delayed = 0; Note = '后台智能传输（手动）' },
    @{ Name = 'UsoSvc';         Start = 2; Delayed = 1; Note = '更新协调服务（自动·延迟）' },
    @{ Name = 'WaaSMedicSvc';   Start = 3; Delayed = 0; Note = '更新医生服务（手动）' },
    @{ Name = 'DoSvc';          Start = 2; Delayed = 1; Note = '传递优化（自动·延迟）' },
    @{ Name = 'TrustedInstaller'; Start = 3; Delayed = 0; Note = 'Windows 模块安装程序（手动）' }
)
foreach ($s in $svcs) {
    $p = "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Name)"
    if (-not (Test-Path -Path $p)) { Say ("  跳过(服务不存在): " + $s.Name) 'DarkGray'; continue }
    try {
        Set-ItemProperty -Path $p -Name 'Start' -Value ([int]$s.Start) -Force -ErrorAction Stop
        if ($null -ne (Get-ItemProperty -Path $p -Name 'DelayedAutoStart' -ErrorAction SilentlyContinue)) {
            Set-ItemProperty -Path $p -Name 'DelayedAutoStart' -Value ([int]$s.Delayed) -Force -ErrorAction SilentlyContinue
        }
        Say ("  {0}: Start={1} {2}" -f $s.Name, $s.Start, $s.Note) 'Green'
    } catch { Say ("  设置服务失败: " + $s.Name + " - " + $_.Exception.Message) 'Red' }
}
foreach ($n in @('wuauserv','UsoSvc')) {
    try { Start-Service -Name $n -ErrorAction Stop; Say ("  已启动服务: " + $n) 'Green' }
    catch { Say ("  启动服务未成功(稍后随系统自动启动): " + $n + " - " + $_.Exception.Message) 'Yellow' }
}

# 5) 重新启用更新相关计划任务
Say '[5/5] 重新启用更新相关计划任务' 'Cyan'
$paths = @(
    '\Microsoft\Windows\UpdateOrchestrator\',
    '\Microsoft\Windows\WindowsUpdate\',
    '\Microsoft\Windows\InstallService\',
    '\Microsoft\Windows\WaaSMedic\',
    '\Microsoft\Windows\UNP\'
)
$enabled = 0; $failed = 0
foreach ($tp in $paths) {
    $tasks = @(Get-ScheduledTask -TaskPath $tp -ErrorAction SilentlyContinue | Where-Object { $_.State -eq 'Disabled' })
    foreach ($t in $tasks) {
        try { Enable-ScheduledTask -TaskPath $t.TaskPath -TaskName $t.TaskName -ErrorAction Stop | Out-Null; $enabled++; Say ("  已启用任务: " + $t.TaskName) 'Green' }
        catch { $failed++; Say ("  启用任务失败: " + $t.TaskName + " - " + $_.Exception.Message) 'Red' }
    }
}
if ($enabled -eq 0 -and $failed -eq 0) { Say '  这些目录下的更新任务本来就是启用状态' 'DarkGray' }

# 触发一次更新检测
if (-not $NoScan) {
    Say ''
    Say '触发一次 Windows Update 检测...' 'Cyan'
    try { $auCom = New-Object -ComObject Microsoft.Update.AutoUpdate; $auCom.DetectNow() } catch { Say ("  COM 检测接口调用未成功: " + $_.Exception.Message) 'Yellow' }
    $uso = Join-Path $env:SystemRoot 'System32\UsoClient.exe'
    if (Test-Path -LiteralPath $uso) {
        try { Start-Process -FilePath $uso -ArgumentList 'StartScan' -WindowStyle Hidden -ErrorAction Stop; Say '  已发送扫描指令 (UsoClient StartScan)' 'Green' }
        catch { Say ("  UsoClient 调用未成功: " + $_.Exception.Message) 'Yellow' }
    }
}

Say ''
Say '完成。Windows 更新已恢复为系统默认的自动模式。' 'Green'
Say '你可以在「设置 → 更新和安全 → Windows 更新」里点“检查更新”查看状态；更新会在后台自动下载并在合适时间安装。' 'Gray'
Say '提示：Win10 22H2 恢复后可能重新收到升级 Windows 11 的推荐；如只想留在当前大版本，请改运行：' 'Yellow'
Say '  .\Windows_EnableAutoUpdate.ps1 -KeepVersionLock' 'Yellow'
if ($Host.Name -eq 'ConsoleHost') { Read-Host '按回车退出' | Out-Null }