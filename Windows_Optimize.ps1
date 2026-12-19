<#
  Windows 10 / 11 一键精简优化（通用版） v2.1
  ------------------------------------------------------------
  用法：
    1) 双击 Windows_Optimize.cmd（推荐，会自动请求管理员权限）
    2) 或在管理员 PowerShell 中运行：
         powershell -NoProfile -ExecutionPolicy Bypass -File .\Windows_Optimize.ps1
  菜单说明：
    A        = 执行常规项（1–14：Win10/Win11 通用项 + 当前系统专属项）
    E        = 执行进阶项（15–21：更激进但可撤销的选项，默认不随 A 执行）
    1,3,5-8  = 只执行指定编号（进阶项也可按编号单独执行）
    I        = 查看每一项的详细作用解释
    U        = 用最近一次备份一键撤销
    Q        = 退出
  原则：
    - 不停止/禁用 Windows Update 服务、Defender、防火墙、驱动或任何安全软件；
    - 所有改动（注册表原值 / 服务启动类型 / 计划任务状态）在执行前自动备份到
      脚本目录 备份_日期时间\backup.json，可在菜单按 U 精确恢复；
    - 脚本不依赖任何个人路径、账号或机器信息，支持任意 Windows 10 / 11。
#>
param(
    [string]$Select = '',
    [switch]$List,
    [switch]$Undo,
    [switch]$NoElevate
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Continue'

$ScriptDir = $PSScriptRoot
$Script:LogFile = $null
$Script:BackupDir = $null
$Script:RegBackup = @{}
$Script:SvcBackup = @{}
$Script:TaskBackup = @{}
$Script:RemovedApps = New-Object System.Collections.ArrayList
$Script:CreatedKeys = New-Object System.Collections.ArrayList
$Script:ExtraBackup = New-Object System.Collections.ArrayList
$Script:SkipConfirm = $false
$Script:Quiet = $false

# 识别当前系统
$osInfo = Get-CimInstance Win32_OperatingSystem
$osBuild = [int]$osInfo.BuildNumber
if ($osBuild -ge 22000) { $OSKind = 'Win11' } else { $OSKind = 'Win10' }

$DisplayVersion = ''
try {
    $nt = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
    if ($nt -and $nt.DisplayVersion) { $DisplayVersion = [string]$nt.DisplayVersion }
} catch { }
if (-not ($DisplayVersion -match '^\d{2}H[12]$')) { $DisplayVersion = '24H2' }

# “锁定大版本”目标：Win10 固定为最终版 22H2；Win11 固定为当前所在大版本
if ($OSKind -eq 'Win11') { $PinVersion = $DisplayVersion; $PinProduct = 'Windows 11' }
else { $PinVersion = '22H2'; $PinProduct = 'Windows 10' }

# ============================ 基础辅助函数 ============================

function Write-Log {
    param([string]$msg, [string]$color = 'Gray')
    if (-not $Script:Quiet) { Write-Host $msg -ForegroundColor $color }
    if ($Script:LogFile) { Add-Content -LiteralPath $Script:LogFile -Value ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg) -Encoding UTF8 }
}

function Test-Admin {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# 写入一个注册表值，并在第一次接触时把“改动前状态”记录下来供撤销使用
function Set-RegVal {
    param([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord')
    $sig = "$Path|$Name"
    if (-not $Script:RegBackup.ContainsKey($sig)) {
        $keyExisted = Test-Path -Path $Path
        if (-not $keyExisted) { New-Item -Path $Path -Force | Out-Null; [void]$Script:CreatedKeys.Add($Path) }
        $existed = $false; $ov = $null; $ok = $null
        if ($keyExisted) {
            $k = Get-Item -Path $Path
            if (@($k.GetValueNames()) -contains $Name) {
                $existed = $true
                $ov = $k.GetValue($Name, $null, 'DoNotExpandEnvironmentNames')
                $ok = $k.GetValueKind($Name).ToString()
            }
        }
        $Script:RegBackup[$sig] = [PSCustomObject]@{ Path = $Path; Name = $Name; Existed = $existed; Value = $ov; Kind = $ok }
    }
    switch ($Type) {
        'DWord'  { New-ItemProperty -Path $Path -Name $Name -Value ([int]$Value) -PropertyType DWord -Force | Out-Null }
        'QWord'  { New-ItemProperty -Path $Path -Name $Name -Value ([int64]$Value) -PropertyType QWord -Force | Out-Null }
        'String' { New-ItemProperty -Path $Path -Name $Name -Value ([string]$Value) -PropertyType String -Force | Out-Null }
        'Binary' { New-ItemProperty -Path $Path -Name $Name -Value ([byte[]]$Value) -PropertyType Binary -Force | Out-Null }
    }
}

# 禁用服务：先记录原始 Start / DelayedAutoStart / 是否运行，再停止并设为禁用
function Disable-Services {
    param([string[]]$Names)
    foreach ($n in $Names) {
        $s = Get-Service -Name $n -ErrorAction SilentlyContinue
        if (-not $s) { Write-Log ("跳过(服务不存在): " + $n) 'DarkGray'; continue }
        if (-not $Script:SvcBackup.ContainsKey($n)) {
            $reg = Get-ItemProperty ("HKLM:\SYSTEM\CurrentControlSet\Services\$n") -ErrorAction SilentlyContinue
            $Script:SvcBackup[$n] = [PSCustomObject]@{ Name = $n; Start = $reg.Start; Delayed = $reg.DelayedAutoStart; WasRunning = ($s.Status -eq 'Running') }
        }
        if ($s.StartType -eq 'Disabled' -and $s.Status -eq 'Stopped') { Write-Log ("已是禁用状态: " + $n) 'DarkGray'; continue }
        if ($s.Status -ne 'Stopped') {
            try { Stop-Service -Name $n -Force -ErrorAction Stop -WarningAction SilentlyContinue } catch { Write-Log ("停止服务失败(将随重启生效): " + $n + " - " + $_.Exception.Message) 'Yellow' }
        }
        try { Set-Service -Name $n -StartupType Disabled -ErrorAction Stop } catch { Write-Log ("设置禁用失败: " + $n + " - " + $_.Exception.Message) 'Red' }
        $now = Get-Service -Name $n -ErrorAction SilentlyContinue
        if ($now) { Write-Log ("服务 {0}: 启动类型={1} 状态={2}" -f $n, $now.StartType, $now.Status) 'Green' }
    }
}

function Disable-TaskSafe {
    param([string]$TaskPath, [string]$TaskName)
    $task = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
    if (-not $task) { Write-Log ("跳过(任务不存在): " + $TaskName) 'DarkGray'; return }
    $sig = "$TaskPath$TaskName"
    if (-not $Script:TaskBackup.ContainsKey($sig)) {
        $Script:TaskBackup[$sig] = [PSCustomObject]@{ Path = $TaskPath; Name = $TaskName; State = $task.State.ToString() }
    }
    if ($task.State -eq 'Disabled') { Write-Log ("已是禁用状态: " + $TaskName) 'DarkGray'; return }
    try { Disable-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction Stop | Out-Null; Write-Log ("已禁用任务: " + $TaskName) 'Green' }
    catch { Write-Log ("禁用任务失败: " + $TaskName + " - " + $_.Exception.Message) 'Red' }
}

# $List 的每一项是 @(任务目录(带结尾反斜杠), 任务名)
function Disable-Tasks {
    param([object[]]$List)
    foreach ($t in $List) { Disable-TaskSafe -TaskPath $t[0] -TaskName $t[1] }
}

# 卸载当前用户的预装 Appx 应用，并移除系统预置包（防止更新/新账户再装回）
function Remove-PreinstalledApps {
    param([string[]]$Names)
    foreach ($n in $Names) {
        $pkgs = @(Get-AppxPackage -Name $n -ErrorAction SilentlyContinue)
        if ($pkgs.Count -eq 0) { Write-Log ("跳过(未安装或已卸载): " + $n) 'DarkGray'; continue }
        foreach ($p in $pkgs) {
            try {
                Remove-AppxPackage -Package $p.PackageFullName -ErrorAction Stop
                [void]$Script:RemovedApps.Add($n)
                Write-Log ("已卸载: " + $n) 'Green'
            } catch { Write-Log ("卸载失败: " + $n + " - " + $_.Exception.Message) 'Red' }
        }
    }
    try {
        $prov = Get-AppxProvisionedPackage -Online -ErrorAction Stop
        $hit = 0
        foreach ($p in $prov) {
            if ($Names -contains $p.DisplayName) {
                try {
                    Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -ErrorAction Stop | Out-Null
                    $hit++
                    Write-Log ("已移除系统预置包: " + $p.DisplayName) 'Green'
                } catch { Write-Log ("移除预置包失败: " + $p.DisplayName + " - " + $_.Exception.Message) 'Red' }
            }
        }
        if ($hit -eq 0) { Write-Log '没有需要移除的系统预置包' 'DarkGray' }
    } catch { Write-Log ("读取系统预置包失败: " + $_.Exception.Message) 'Yellow' }
}

# 把执行前记录到的原始状态保存成 JSON，供撤销使用
function Save-Backup {
    if (-not $Script:BackupDir) { return }
    $data = [PSCustomObject]@{
        Time         = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        OS           = (Get-CimInstance Win32_OperatingSystem).Caption
        Registry     = @($Script:RegBackup.Values)
        CreatedKeys  = @($Script:CreatedKeys)
        Services     = @($Script:SvcBackup.Values)
        Tasks        = @($Script:TaskBackup.Values)
        RemovedApps  = @($Script:RemovedApps)
        Extras       = @($Script:ExtraBackup)
    }
    $bj = Join-Path $Script:BackupDir 'backup.json'
    ($data | ConvertTo-Json -Depth 8) | Set-Content -LiteralPath $bj -Encoding UTF8
    Write-Log ("改动前状态已备份: " + $bj) 'Cyan'
}

# ============================ 清单定义（Win10 / Win11 通用） ============================

$Items = @(
    [PSCustomObject]@{
        Id = 1; Cat = '应用'; Name = '卸载预装商店应用并移除系统预置包（按系统自动选清单）'; OS = 'All'
        Lines = @(
            'Win10 卸载(16 个)：3D 查看器、纸牌、人脉、手机连接、地图、媒体播放器、电影和电视、获取帮助、新版 Outlook、OneNote、便笺、Dev Home、Bing 搜索、3 个 Xbox 叠加层。',
            'Win11 卸载(28 个)：Cortana、Clipchamp、资讯、天气、Bing 搜索、获取帮助、入门、3D 查看器、Office Hub、纸牌、便笺、混合现实门户、OneNote、Outlook、人脉、Power Automate、待办、Dev Home、地图、反馈中心、手机连接、媒体播放器、电影和电视、3 个 Xbox 叠加层、Teams 个人版、Copilot 应用。',
            '保留：Microsoft Store、照片、画图、记事本、计算器、终端、截图工具、相机、时钟、录音机、安全中心等常用组件。',
            '作用：释放磁盘空间，减少后台 UWP 进程和推荐弹窗；同时移除系统预置包，防止系统更新或新建账户时重新装回。',
            '可逆：可在 Microsoft Store 搜索应用名重新安装；若常用 Teams/Copilot，执行时跳过本项或把对应名字从清单里删掉。'
        )
        Run = {
            if ($OSKind -eq 'Win11') {
                $apps = @('Microsoft.549981C3F5F10','Clipchamp.Clipchamp','Microsoft.BingNews','Microsoft.BingWeather','Microsoft.BingSearch','Microsoft.GetHelp','Microsoft.Getstarted','Microsoft.Microsoft3DViewer','Microsoft.MicrosoftOfficeHub','Microsoft.MicrosoftSolitaireCollection','Microsoft.MicrosoftStickyNotes','Microsoft.MixedReality.Portal','Microsoft.Office.OneNote','Microsoft.OutlookForWindows','Microsoft.People','Microsoft.PowerAutomateDesktop','Microsoft.Todos','Microsoft.Windows.DevHome','Microsoft.WindowsMaps','Microsoft.WindowsFeedbackHub','Microsoft.YourPhone','Microsoft.ZuneMusic','Microsoft.ZuneVideo','Microsoft.XboxGameOverlay','Microsoft.XboxGamingOverlay','Microsoft.XboxSpeechToTextOverlay','MicrosoftTeams','Microsoft.Copilot')
            } else {
                $apps = @('Microsoft.Microsoft3DViewer','Microsoft.MicrosoftSolitaireCollection','Microsoft.People','Microsoft.YourPhone','Microsoft.WindowsMaps','Microsoft.ZuneMusic','Microsoft.ZuneVideo','Microsoft.GetHelp','Microsoft.OutlookForWindows','Microsoft.Office.OneNote','Microsoft.MicrosoftStickyNotes','Microsoft.Windows.DevHome','Microsoft.BingSearch','Microsoft.XboxGameOverlay','Microsoft.XboxGamingOverlay','Microsoft.XboxSpeechToTextOverlay')
            }
            Remove-PreinstalledApps -Names $apps
        }
    },
    [PSCustomObject]@{
        Id = 2; Cat = '推广'; Name = '关闭系统推荐、建议与自动安装推广应用'; OS = 'All'
        Lines = @(
            '关闭内容分发管理器的建议应用、锁屏/Windows 提示、开始菜单推荐内容，以及系统自动静默安装推荐应用；',
            '写入 CloudContent 策略（DisableWindowsConsumerFeatures 等），阻止系统自动装回推荐应用；Win11 另外关闭开始菜单“为你推荐”与账户通知。',
            '作用：少广告、少后台静默下载；不影响已固定的应用、通知和正常使用。'
        )
        Run = {
            $cdm = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
            foreach ($n in @('ContentDeliveryAllowed','OemPreInstalledAppsEnabled','PreInstalledAppsEnabled','SilentInstalledAppsEnabled','SystemPaneSuggestionsEnabled','SubscribedContent-338388Enabled','SubscribedContent-338389Enabled','SubscribedContent-338393Enabled','SubscribedContent-353694Enabled','SubscribedContent-353696Enabled')) {
                Set-RegVal -Path $cdm -Name $n -Value 0 -Type DWord
            }
            $cc = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'
            Set-RegVal -Path $cc -Name 'DisableWindowsConsumerFeatures' -Value 1 -Type DWord
            Set-RegVal -Path $cc -Name 'DisableCloudOptimizedContent' -Value 1 -Type DWord
            Set-RegVal -Path $cc -Name 'DisableConsumerAccountStateContent' -Value 1 -Type DWord
            Set-RegVal -Path $cc -Name 'DisableSoftLanding' -Value 1 -Type DWord
            if ($OSKind -eq 'Win11') {
                $adv = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
                Set-RegVal -Path $adv -Name 'Start_IrisRecommendations' -Value 0 -Type DWord
                Set-RegVal -Path $adv -Name 'Start_AccountNotifications' -Value 0 -Type DWord
            }
            Write-Log '已关闭系统推荐/建议/自动装应用相关开关' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 3; Cat = '推广'; Name = '关闭 Win11 小组件新闻资讯、任务栏小组件与聊天图标（仅 Win11）'; OS = 'Win11'
        Lines = @(
            'HKLM\SOFTWARE\Policies\Microsoft\Dsh：AllowNewsAndInterests=0，禁用任务栏“小组件”及其新闻资讯流；',
            '资源管理器高级设置：TaskbarDa=0（隐藏组小组件按钮）、TaskbarMn=0（隐藏聊天/Teams 按钮）；',
            '作用：减少小组件后台联网与内存占用。Win10 系统会自动跳过本项。'
        )
        Run = {
            Set-RegVal -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' -Name 'AllowNewsAndInterests' -Value 0 -Type DWord
            $adv = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
            Set-RegVal -Path $adv -Name 'TaskbarDa' -Value 0 -Type DWord
            Set-RegVal -Path $adv -Name 'TaskbarMn' -Value 0 -Type DWord
            Write-Log '已关闭小组件新闻资讯与任务栏小组件/聊天按钮' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 4; Cat = '隐私'; Name = '关闭 Win11 Copilot 与 Recall（AI 截图记忆）（仅 Win11）'; OS = 'Win11'
        Lines = @(
            'WindowsCopilot：TurnOffWindowsCopilot=1（关闭任务栏/侧边栏 Copilot 助手）；',
            'WindowsAI：DisableAIDataAnalysis=1（关闭 Recall 定期截图并建立可搜索记忆，仅 Copilot+ PC 有效，普通电脑写入也无害）；',
            '作用：减少后台 AI 进程与隐私采集。Win10 系统会自动跳过本项。'
        )
        Run = {
            Set-RegVal -Path 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -Value 1 -Type DWord
            Set-RegVal -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -Value 1 -Type DWord
            Set-RegVal -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsAI' -Name 'DisableAIDataAnalysis' -Value 1 -Type DWord
            Write-Log '已关闭 Copilot 与 Recall' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 5; Cat = '服务'; Name = '禁用后台常驻服务（SysMain、WSearch、DiagTrack、TrkWks 及冷门服务）'; OS = 'All'
        Lines = @(
            'SysMain（超级预读）：SSD 上收益很小，反而占用磁盘与内存；',
            'WSearch（Windows Search 后台文件索引）：代价是开始菜单/资源管理器/Outlook 搜文件变慢或搜不全；',
            'DiagTrack（连接用户体验和遥测）、TrkWks（NTFS 文件链接跟踪）；Win11 另禁 dmwappushservice（设备管理推送）；',
            'uhssvc（Microsoft Update Health Service）、UevAgentService（企业用户体验虚拟化）、AppVClient（旧虚拟应用组件）、',
            'RemoteRegistry（远程注册表）、RemoteAccess（路由和远程访问/拨号 VPN）、ssh-agent（用 git/ssh 密钥并依赖它的请跳过本项）、',
            'GoogleUpdater*（Google 系软件的后台更新服务，存在才禁用）。',
            '说明：服务不存在会自动跳过；不会动 Windows Update 和 Defender。'
        )
        Run = {
            $svcs = @('SysMain','WSearch','DiagTrack','TrkWks','uhssvc','UevAgentService','AppVClient','RemoteRegistry','RemoteAccess','ssh-agent')
            if ($OSKind -eq 'Win11') { $svcs += 'dmwappushservice' }
            Disable-Services -Names $svcs
            $gs = @(Get-Service -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'GoogleUpdater*' })
            if ($gs.Count -gt 0) { Disable-Services -Names @($gs | ForEach-Object { $_.Name }) }
        }
    },
    [PSCustomObject]@{
        Id = 6; Cat = '任务'; Name = '禁用遥测/兼容性/更新提醒/诊断/安装唤醒等计划任务'; OS = 'All'
        Lines = @(
            'Microsoft Compatibility Appraiser、ProgramDataUpdater、Consolidator：新版本升级兼容性评估与遥测汇总；',
            'RunUpdateNotificationMgr：系统更新升级提醒弹窗；',
            'DiskDiagnosticDataCollector / Resolver、RunFullMemoryDiagnostic：磁盘/内存诊断收集与计划自检；',
            'WakeUpAndContinueUpdates / WakeUpAndScanForUpdates：定时唤醒电脑扫描或继续安装更新；',
            'HybridDriveCachePrepopulate / Rebalance（混合硬盘缓存预热）、Pre-staged app cleanup（预装应用清理）、',
            'LicenseAcquisition（订阅内容许可获取）、MapsUpdateTask（离线地图更新）。',
            '作用：减少后台被唤醒与磁盘读写；不存在的任务自动跳过，对日常使用基本无感。'
        )
        Run = {
            Disable-Tasks -List @(
                @('\Microsoft\Windows\Application Experience\','Microsoft Compatibility Appraiser'),
                @('\Microsoft\Windows\Application Experience\','ProgramDataUpdater'),
                @('\Microsoft\Windows\Customer Experience Improvement Program\','Consolidator'),
                @('\Microsoft\Windows\UNP\','RunUpdateNotificationMgr'),
                @('\Microsoft\Windows\DiskDiagnostic\','Microsoft-Windows-DiskDiagnosticDataCollector'),
                @('\Microsoft\Windows\DiskDiagnostic\','Microsoft-Windows-DiskDiagnosticResolver'),
                @('\Microsoft\Windows\MemoryDiagnostic\','RunFullMemoryDiagnostic'),
                @('\Microsoft\Windows\InstallService\','WakeUpAndContinueUpdates'),
                @('\Microsoft\Windows\InstallService\','WakeUpAndScanForUpdates'),
                @('\Microsoft\Windows\Sysmain\','HybridDriveCachePrepopulate'),
                @('\Microsoft\Windows\Sysmain\','HybridDriveCacheRebalance'),
                @('\Microsoft\Windows\AppxDeploymentClient\','Pre-staged app cleanup'),
                @('\Microsoft\Windows\Subscription\','LicenseAcquisition'),
                @('\Microsoft\Windows\Maps\','MapsUpdateTask')
            )
        }
    },
    [PSCustomObject]@{
        Id = 7; Cat = '任务'; Name = '禁用企业/冷门功能计划任务（域加入、脱机文件、自动部署、存储分层等）'; OS = 'All'
        Lines = @(
            'Offline Files（脱机文件同步）、Workplace Join（工作场所加入，企业域用）；',
            'Management\Autopilot 与 Management\Provisioning（企业自动部署）、SharedPC 账户清理；',
            'Storage Tiers Optimization（存储分层）、File Classification Infrastructure、AD RMS 权限模板；',
            'AppID PolicyConverter / VerifiedPublisherCertStoreCheck、SoftwareProtectionPlatform SvcRestartTaskLogon、',
            'RecoveryEnvironment VerifyWinRE、.NET Framework NGEN Critical 维护任务。',
            '作用：家用机器基本用不到，禁用后减少随机后台唤醒；不存在的任务自动跳过。'
        )
        Run = {
            Disable-Tasks -List @(
                @('\Microsoft\Windows\Offline Files\','Background Synchronization'),
                @('\Microsoft\Windows\Offline Files\','Logon Synchronization'),
                @('\Microsoft\Windows\Workplace Join\','Automatic-Device-Join'),
                @('\Microsoft\Windows\Workplace Join\','Device-Sync'),
                @('\Microsoft\Windows\Workplace Join\','Recovery-Check'),
                @('\Microsoft\Windows\Management\Autopilot\','DetectHardwareChange'),
                @('\Microsoft\Windows\Management\Autopilot\','RemediateHardwareChange'),
                @('\Microsoft\Windows\Management\Provisioning\','Retry'),
                @('\Microsoft\Windows\Management\Provisioning\','RunOnReboot'),
                @('\Microsoft\Windows\SharedPC\','Account Cleanup'),
                @('\Microsoft\Windows\Storage Tiers Management\','Storage Tiers Optimization'),
                @('\Microsoft\Windows\File Classification Infrastructure\','Property Definition Sync'),
                @('\Microsoft\Windows\Active Directory Rights Management Services Client\','AD RMS Rights Policy Template Management (Automated)'),
                @('\Microsoft\Windows\AppID\','PolicyConverter'),
                @('\Microsoft\Windows\AppID\','VerifiedPublisherCertStoreCheck'),
                @('\Microsoft\Windows\SoftwareProtectionPlatform\','SvcRestartTaskLogon'),
                @('\Microsoft\Windows\RecoveryEnvironment\','VerifyWinRE'),
                @('\Microsoft\Windows\.NET Framework\','.NET Framework NGEN v4.0.30319 64 Critical'),
                @('\Microsoft\Windows\.NET Framework\','.NET Framework NGEN v4.0.30319 Critical')
            )
        }
    },
    [PSCustomObject]@{
        Id = 8; Cat = 'Edge'; Name = '关闭 Edge 自启动、更新器自启，禁用 Edge 自动更新与后台助手任务'; OS = 'All'
        Lines = @(
            '在任务管理器“启动项”里禁用 Edge 登录自启（MicrosoftEdgeAutoLaunch_*）和 Microsoft Edge Update（更新器自启）；',
            '禁用计划任务：MicrosoftEdgeUpdateTaskUser*/Machine*（Edge 自动更新）与 PlatformExperiencesHelper_*（Edge 统计/推广后台助手）；',
            '作用：开机不再自己弹出额外 Edge 窗口，少几个后台唤醒任务；',
            '注意：Edge 以后不会自动更新，需要时在 Edge 设置→关于 Microsoft Edge 里手动更新。'
        )
        Run = {
            $sa = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
            $runKey = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
            $names = @()
            if (Test-Path $runKey) { $names = @((Get-Item $runKey).GetValueNames() | Where-Object { $_ -like 'MicrosoftEdgeAutoLaunch_*' -or $_ -eq 'Microsoft Edge Update' }) }
            if ($names.Count -eq 0) { Write-Log '跳过：未找到 Edge 自启动/更新器启动项' 'DarkGray' }
            foreach ($n in $names) { Set-RegVal -Path $sa -Name $n -Value ([byte[]](3,0,0,0,0,0,0,0,0,0,0,0)) -Type Binary }
            if ($names.Count -gt 0) { Write-Log ('已禁用启动项: ' + ($names -join ' | ')) 'Green' }
            $tasks = @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like 'MicrosoftEdgeUpdateTaskUser*' -or $_.TaskName -like 'MicrosoftEdgeUpdateTaskMachine*' -or $_.TaskName -like 'PlatformExperiencesHelper*' })
            foreach ($t in $tasks) { Disable-TaskSafe -TaskPath $t.TaskPath -TaskName $t.TaskName }
        }
    },
    [PSCustomObject]@{
        Id = 9; Cat = '更新'; Name = '锁定功能更新大版本（Win10→22H2；Win11→当前大版本），防被推送下一个大版本'; OS = 'All'
        Lines = @(
            ('写入组策略：TargetReleaseVersion=1、TargetReleaseVersionInfo=' + $PinVersion + '、ProductVersion=' + $PinProduct + '。当前系统识别为 ' + $OSKind + '，目标版本 ' + $PinVersion + '。'),
            '作用：Windows Update 只把系统当作该大版本对待，不再推荐/推送下一个大版本（Win10 不再推 Win11；Win11 不再推下一版如 25H2/26H2）；Defender 病毒库不受影响。',
            '提醒：Win10 22H2 已停止官方支持，锁定后不再收到月度安全补丁（除非加入 ESU）；Win11 锁定当前大版本后仍可收到当前版本内的安全更新。',
            '可逆：按 U 撤销即可立即解除锁定。'
        )
        Run = {
            $wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
            Set-RegVal -Path $wu -Name 'TargetReleaseVersion' -Value 1 -Type DWord
            Set-RegVal -Path $wu -Name 'TargetReleaseVersionInfo' -Value $PinVersion -Type String
            Set-RegVal -Path $wu -Name 'ProductVersion' -Value $PinProduct -Type String
            $chk = Get-ItemProperty -Path $wu
            Write-Log ("已锁定: TargetReleaseVersion={0} / {1} / {2}" -f $chk.TargetReleaseVersion, $chk.TargetReleaseVersionInfo, $chk.ProductVersion) 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 10; Cat = '更新'; Name = '关闭自动检测/安装更新并锁定更新设置界面（注册表策略）'; OS = 'All'
        Lines = @(
            'WindowsUpdate：NoAutoUpdate=1（不自动检测/安装更新）、SetDisableUXWUAccess=1（禁止访问更新设置界面）、TargetGroupEnabled=0；',
            'WindowsUpdate\AU：NoAutoUpdate=1、DetectionFrequencyEnabled=0、RescheduleWaitTimeEnabled=0；',
            '作用：系统不自动下载安装更新，更新设置页面变灰；不停用 Windows Update 服务本身，系统组件与 Defender 病毒库仍可更新；',
            '说明：Win11 上部分旧策略可能被系统忽略，真正防大版本推送的是第 9 项。'
        )
        Run = {
            $wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
            Set-RegVal -Path $wu -Name 'NoAutoUpdate' -Value 1 -Type DWord
            Set-RegVal -Path $wu -Name 'SetDisableUXWUAccess' -Value 1 -Type DWord
            Set-RegVal -Path $wu -Name 'TargetGroupEnabled' -Value 0 -Type DWord
            $au = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
            Set-RegVal -Path $au -Name 'NoAutoUpdate' -Value 1 -Type DWord
            Set-RegVal -Path $au -Name 'DetectionFrequencyEnabled' -Value 0 -Type DWord
            Set-RegVal -Path $au -Name 'RescheduleWaitTimeEnabled' -Value 0 -Type DWord
            Write-Log '已写入 Windows 更新策略' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 11; Cat = '隐私'; Name = '遥测限制为最低档（Basic）并关闭传递优化 P2P'; OS = 'All'
        Lines = @(
            '写入 AllowTelemetry=1（Basic）与 MaxTelemetryAllowed=1：减少诊断遥测上报；',
            'DeliveryOptimization：DODownloadMode=0，Windows 更新只用 HTTP 直连，不与其他设备 P2P 共享/上传带宽；',
            '作用：少隐私上报、少后台上传带宽占用；不影响系统更新和 Defender。'
        )
        Run = {
            Set-RegVal -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection' -Name 'AllowTelemetry' -Value 1 -Type DWord
            $dc = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection'
            Set-RegVal -Path $dc -Name 'AllowTelemetry' -Value 1 -Type DWord
            Set-RegVal -Path $dc -Name 'MaxTelemetryAllowed' -Value 1 -Type DWord
            Set-RegVal -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization' -Name 'DODownloadMode' -Value 0 -Type DWord
            Write-Log '已将遥测限为最低档并关闭传递优化 P2P' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 12; Cat = '搜索'; Name = '关闭搜索云内容、搜索历史、Bing 网页搜索、联想、Cortana 与后台应用常驻'; OS = 'All'
        Lines = @(
            'SearchSettings：关闭微软账户/AAD 云搜索、设备搜索历史、动态搜索框（任务栏搜索不再联网推内容）；',
            'Search：关闭 Bing 网页搜索、Cortana、后台应用默认常驻（BackgroundAppGlobalToggle=0）；',
            '组策略：DisableWebSearch=1、ConnectedSearchUseWeb=0、AllowCortana=0、DisableSearchBoxSuggestions=1（搜索框不再出广告联想）；',
            '作用：搜索只查本机，界面更干净也更快；代价是搜不到网页结果（直接用浏览器搜索即可）。'
        )
        Run = {
            $ss = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\SearchSettings'
            Set-RegVal -Path $ss -Name 'IsAADCloudSearchEnabled' -Value 0 -Type DWord
            Set-RegVal -Path $ss -Name 'IsDeviceSearchHistoryEnabled' -Value 0 -Type DWord
            Set-RegVal -Path $ss -Name 'IsDynamicSearchBoxEnabled' -Value 0 -Type DWord
            Set-RegVal -Path $ss -Name 'IsMSACloudSearchEnabled' -Value 0 -Type DWord
            $s = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Search'
            Set-RegVal -Path $s -Name 'BackgroundAppGlobalToggle' -Value 0 -Type DWord
            Set-RegVal -Path $s -Name 'BingSearchEnabled' -Value 0 -Type DWord
            Set-RegVal -Path $s -Name 'CortanaConsent' -Value 0 -Type DWord
            $ws = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search'
            Set-RegVal -Path $ws -Name 'DisableWebSearch' -Value 1 -Type DWord
            Set-RegVal -Path $ws -Name 'ConnectedSearchUseWeb' -Value 0 -Type DWord
            Set-RegVal -Path $ws -Name 'AllowCortana' -Value 0 -Type DWord
            Set-RegVal -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'DisableSearchBoxSuggestions' -Value 1 -Type DWord
            Write-Log '已关闭搜索联网/历史/Bing/联想/Cortana' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 13; Cat = '性能'; Name = '关闭 GameDVR 录屏与自动游戏模式'; OS = 'All'
        Lines = @(
            '关闭后台游戏录制（GameDVR）和 Xbox Game Bar 自动游戏模式，并写组策略 AllowGameDVR=0；',
            '作用：不玩游戏时减少后台录制开销，玩游戏时也避免录制抢占性能。'
        )
        Run = {
            $gc = 'HKCU:\System\GameConfigStore'
            Set-RegVal -Path $gc -Name 'GameDVR_Enabled' -Value 0 -Type DWord
            Set-RegVal -Path $gc -Name 'GameDVR_FSEBehaviorMode' -Value 2 -Type DWord
            $gb = 'HKCU:\SOFTWARE\Microsoft\GameBar'
            Set-RegVal -Path $gb -Name 'AutoGameModeEnabled' -Value 0 -Type DWord
            Set-RegVal -Path $gb -Name 'UseNexusForGameBarEnabled' -Value 0 -Type DWord
            Set-RegVal -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' -Name 'AllowGameDVR' -Value 0 -Type DWord
            Write-Log '已关闭 GameDVR 与自动游戏模式' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 14; Cat = '隐私'; Name = '关闭广告 ID、资源管理器推广通知、个性化体验与反馈邀请'; OS = 'All'
        Lines = @(
            '关闭广告 ID（AdvertisingInfo Enabled=0）、文件资源管理器里的 OneDrive/云同步推广通知（ShowSyncProviderNotifications=0）；',
            '关闭个性化体验数据（TailoredExperiencesWithDiagnosticDataEnabled=0）与微软反馈频率邀请（NumberOfSIUFInPeriod=0）；',
            '作用：少广告、少隐私上报。'
        )
        Run = {
            Set-RegVal -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\AdvertisingInfo' -Name 'Enabled' -Value 0 -Type DWord
            Set-RegVal -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'ShowSyncProviderNotifications' -Value 0 -Type DWord
            Set-RegVal -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Privacy' -Name 'TailoredExperiencesWithDiagnosticDataEnabled' -Value 0 -Type DWord
            Set-RegVal -Path 'HKCU:\SOFTWARE\Microsoft\Siuf\Rules' -Name 'NumberOfSIUFInPeriod' -Value 0 -Type DWord
            Write-Log '已关闭广告 ID/推广通知/个性化体验/反馈邀请' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 15; Cat = '进阶·还原'; IsAdv = $true; Name = '关闭系统还原，并禁用卷影复制服务（VSS）'; OS = 'All'
        Lines = @(
            '注册表 DisableSR=1 关闭系统保护（不再自动创建还原点），并禁用卷影复制服务 VSS 与系统还原计划任务；',
            '作用：省掉还原点占用的磁盘空间和后台快照写入；已经存在的还原点不会自动删除（可在“系统属性→系统保护→配置→删除”里手动清）。',
            '代价：以后驱动或更新装坏了不能再用系统还原回滚；建议装完驱动后再执行。可撤销（撤销后需重启生效）。'
        )
        Run = {
            Set-RegVal -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore' -Name 'DisableSR' -Value 1 -Type DWord
            Disable-Services -Names @('VSS')
            Disable-TaskSafe -TaskPath '\Microsoft\Windows\SystemRestore\' -TaskName 'SR'
            Write-Log '已关闭系统还原并禁用卷影复制服务' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 16; Cat = '进阶·磁盘'; IsAdv = $true; Name = '关闭休眠，删除 hiberfil.sys 释放磁盘空间'; OS = 'All'
        Lines = @(
            '执行 powercfg /hibernate off：关闭休眠、删除系统盘根目录的 hiberfil.sys（大小约等于物理内存的 40%–80%）；',
            '作用：16GB 内存的电脑通常可释放 6GB 左右磁盘；',
            '代价：失去“休眠”和依赖它的“快速启动”（SSD 上开机速度基本不受影响）。可撤销（撤销会重新创建 hiberfil.sys）。'
        )
        Run = {
            $hi = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name 'HibernateEnabled' -ErrorAction SilentlyContinue
            $wasOn = ($hi -and ([int]$hi.HibernateEnabled -eq 1))
            if (-not $wasOn) { Write-Log '休眠当前已是关闭状态，跳过' 'DarkGray'; return }
            & powercfg.exe /hibernate off | Out-Null
            Start-Sleep -Milliseconds 800
            $after = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name 'HibernateEnabled' -ErrorAction SilentlyContinue
            if ($after -and ([int]$after.HibernateEnabled -eq 1)) { Write-Log '关闭休眠失败（请确认以管理员身份运行）' 'Red'; return }
            [void]$Script:ExtraBackup.Add('hibernate_was_on')
            Write-Log '已关闭休眠，hiberfil.sys 已删除' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 17; Cat = '进阶·游戏'; IsAdv = $true; Name = '禁用 Xbox 系列后台服务（不玩 Xbox/Game Pass 时可选）'; OS = 'All'
        Lines = @(
            '禁用 XblAuthManager（Xbox Live 身份验证）、XblGameSave（Xbox 云存档）、XboxGipSvc（Xbox 配件管理）、XboxNetApiSvc（Xbox 网络）；',
            '作用：不玩游戏或不用微软商店游戏时，少几个常驻/按需启动服务；',
            '代价：Xbox 应用登录、手柄/微软商店游戏联机、Game Pass 可能异常；不存在的服务自动跳过。可撤销。'
        )
        Run = {
            Disable-Services -Names @('XblAuthManager','XblGameSave','XboxGipSvc','XboxNetApiSvc')
        }
    },
    [PSCustomObject]@{
        Id = 18; Cat = '进阶·应用'; IsAdv = $true; Name = '卸载 OneDrive 并结束其后台进程'; OS = 'All'
        Lines = @(
            '结束正在运行的 OneDrive 进程，并调用系统自带的 OneDriveSetup.exe /uninstall 卸载 OneDrive 客户端；',
            '作用：少一个常驻同步进程，文件资源管理器侧边栏更干净；',
            '注意：不会删除“文档”下已有的 OneDrive 文件夹里的个人文件；若开启了“备份/同步”，卸载后个人文件不再自动同步到云端；',
            '可撤销：卸载无法自动恢复，需要到微软官网重新下载安装 OneDrive（如本就未安装会自动跳过）。'
        )
        Run = {
            $proc = Get-Process -Name 'OneDrive' -ErrorAction SilentlyContinue
            if ($proc) { $proc | Stop-Process -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 500 }
            $cands = @(
                (Join-Path $env:SystemRoot 'SysWOW64\OneDriveSetup.exe'),
                (Join-Path $env:SystemRoot 'System32\OneDriveSetup.exe')
            )
            $setup = $cands | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
            $exe = Join-Path $env:LOCALAPPDATA 'Microsoft\OneDrive\OneDrive.exe'
            if (-not (Test-Path -LiteralPath $exe) -and -not $proc) { Write-Log '未发现已安装的 OneDrive，跳过' 'DarkGray'; return }
            if ($setup) {
                Start-Process -FilePath $setup -ArgumentList '/uninstall' -Wait -WindowStyle Hidden
                [void]$Script:ExtraBackup.Add('onedrive_was_installed')
                Write-Log '已卸载 OneDrive（个人文件未被删除）' 'Green'
            } else {
                Write-Log '找到 OneDrive 进程/文件但未找到卸载程序 OneDriveSetup.exe，请在“应用和功能”里手动卸载' 'Yellow'
            }
        }
    },
    [PSCustomObject]@{
        Id = 19; Cat = '进阶·界面'; IsAdv = $true; Name = '关闭任务栏“资讯和兴趣”、锁屏与通知中心（操作中心）'; OS = 'All'
        Lines = @(
            '任务栏“资讯和兴趣”源关闭（ShellFeedsTaskbarViewMode=2、ShellFeedsTaskbarContentUpdateMode=0）；',
            '组策略 NoLockScreen=1 关闭锁屏界面（直接进登录/桌面），DisableNotificationCenter=1 关闭右侧通知中心与操作中心弹窗；',
            '作用：少任务栏新闻流和弹窗打扰，少一点后台联网；',
            '代价：看不到右下角通知汇总（开始菜单磁贴/应用提示仍可正常用）；资源管理器重启或注销后完全生效。可撤销。'
        )
        Run = {
            $f = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Feeds'
            Set-RegVal -Path $f -Name 'ShellFeedsTaskbarViewMode' -Value 2 -Type DWord
            Set-RegVal -Path $f -Name 'ShellFeedsTaskbarContentUpdateMode' -Value 0 -Type DWord
            Set-RegVal -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Personalization' -Name 'NoLockScreen' -Value 1 -Type DWord
            Set-RegVal -Path 'HKCU:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name 'DisableNotificationCenter' -Value 1 -Type DWord
            Write-Log '已关闭资讯和兴趣源、锁屏与通知中心（注销/重启资源管理器后完全生效）' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 20; Cat = '进阶·性能'; IsAdv = $true; Name = '视觉效果设为“最佳性能”（关闭窗口动画、阴影、透明效果）'; OS = 'All'
        Lines = @(
            '写入 VisualFXSetting=2（调整为最佳性能）与对应的 UserPreferencesMask，并关闭窗口最小化/最大化动画（MinAnimate=0）；',
            '作用：减少窗口动画、阴影、淡入淡出等 DWM 渲染开销，界面点击响应更直接；',
            '代价：界面观感变朴素（方框、无动画）；需要注销或重启资源管理器后完全生效。可撤销（在 系统属性→性能选项 里也能改回）。'
        )
        Run = {
            Set-RegVal -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' -Name 'VisualFXSetting' -Value 2 -Type DWord
            Set-RegVal -Path 'HKCU:\Control Panel\Desktop' -Name 'UserPreferencesMask' -Value ([byte[]](0x90,0x12,0x03,0x80,0x10,0x00,0x00,0x00)) -Type Binary
            Set-RegVal -Path 'HKCU:\Control Panel\Desktop\WindowMetrics' -Name 'MinAnimate' -Value '0' -Type String
            Write-Log '已设置视觉效果为最佳性能（注销后完全生效）' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 21; Cat = '进阶·应用'; IsAdv = $true; Name = '卸载品牌预装推广应用（HP / Lenovo / Dell / 华硕，匹配到才卸载）'; OS = 'All'
        Lines = @(
            '按应用包名白名单匹配并卸载：HP Support Assistant / HP PC 硬件诊断 / HP Privacy Settings / HP Enhanced Lighting / HP Notifications / myHP / HP JumpStarts / HP Audio Center；',
            'Lenovo Companion / Lenovo Vantage / Lenovo PC Manager；Dell SupportAssist / Dell Customer Connect / Dell Digital Delivery；MyASUS / Armoury Crate（含 SE）；',
            '作用：清掉品牌预装的推广/助手类 Appx，少后台常驻与弹窗；没有匹配到的品牌会自动跳过；',
            '保留：品牌热键/驱动控制中心类 Win32 程序不动；McAfee 等桌面软件请在“应用和功能”里手动卸载。卸载的应用可在 Microsoft Store 重装。'
        )
        Run = {
            $rx = '^(AD2F1837\.(HPSupportAssistant|HPPCHardwareDiagnosticsWindows|HPPrivacySettings|HPEnhancedLighting|HPNotifications|myHP|HPJumpStarts|HPAudioCenter)|E046963F\.(LenovoCompanion|LenovoVantage|LenovoPCManager)|DellInc\.(DellSupportAssistforPCs|DellCustomerConnect|DellDigitalDelivery)|B9ECED6F\.(MyASUS|ArmouryCrate|ArmouryCrateSE))$'
            $names = @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $rx } | Select-Object -ExpandProperty Name -Unique)
            if ($names.Count -eq 0) { Write-Log '未发现匹配的品牌预装应用，跳过' 'DarkGray'; return }
            Remove-PreinstalledApps -Names $names
        }
    }
)

# ============================ 界面与执行流程 ============================

function Show-Items {
    Write-Host ''
    Write-Host ('==================== Windows 10/11 一键精简优化（通用版） ====================') -ForegroundColor Cyan
    Write-Host ('  当前系统: ' + $osInfo.Caption + ' | Build ' + $osBuild + ' | 识别为: ' + $OSKind + ' | 锁定目标: ' + $PinVersion) -ForegroundColor DarkCyan
    Write-Host '  编号  分类          项目'
    foreach ($it in @($Items | Where-Object { -not $_.IsAdv })) { Write-Host ('  {0,-4} [{1}] {2}' -f $it.Id, $it.Cat, $it.Name) }
    Write-Host '  --------------- 进阶项（更激进但可撤销；默认不随 A 执行，输入编号或 E 执行） ---------------' -ForegroundColor DarkYellow
    foreach ($it in @($Items | Where-Object { $_.IsAdv })) { Write-Host ('  {0,-4} [{1}] {2}' -f $it.Id, $it.Cat, $it.Name) -ForegroundColor DarkYellow }
    Write-Host '------------------------------------------------------------------------------'
    Write-Host '  标“(仅 Win11)”的项目在 Win10 上会自动跳过。'
    Write-Host '  A=执行常规项(1-14)   E=执行进阶项(15-21)   1,3,5-8=只执行这些   I=详细作用   U=撤销上次   Q=退出'
    Write-Host ''
}

function Show-Details {
    Write-Host ''
    Write-Host '========================= 每项详细作用 =========================' -ForegroundColor Cyan
    foreach ($it in $Items) {
        Write-Host ''
        Write-Host ('【{0}】[{1}] {2}' -f $it.Id, $it.Cat, $it.Name) -ForegroundColor Cyan
        foreach ($l in $it.Lines) { Write-Host ('   - ' + $l) }
    }
    Write-Host ''
}

function ConvertTo-Ids {
    param([string]$Text)
    $r = New-Object System.Collections.ArrayList
    foreach ($part in ($Text -split '[,，、\s]+')) {
        if ($part -match '^(\d+)-(\d+)$') {
            $a = [int]$Matches[1]; $b = [int]$Matches[2]
            if ($a -gt $b) { $tmp = $a; $a = $b; $b = $tmp }
            for ($i = $a; $i -le $b; $i++) { if (-not $r.Contains($i)) { [void]$r.Add($i) } }
        } elseif ($part -match '^\d+$') {
            $v = [int]$part
            if (-not $r.Contains($v)) { [void]$r.Add($v) }
        }
    }
    return @($r)
}

function Invoke-Selected {
    param([int[]]$Ids)
    $valid = @()
    foreach ($id in $Ids) {
        $it = $Items | Where-Object { $_.Id -eq $id }
        if ($it) { $valid += $it } else { Write-Host ("忽略不存在的编号: " + $id) -ForegroundColor Yellow }
    }
    if ($valid.Count -eq 0) { Write-Host '没有可执行的项目。' -ForegroundColor Yellow; return }

    $valid = @($valid | Sort-Object Id)
    if (-not $Script:Quiet) {
        Write-Host ''
        Write-Host '即将执行以下项目：' -ForegroundColor Cyan
        foreach ($it in $valid) {
            $skipNote = ''
            if ($it.OS -eq 'Win11' -and $OSKind -ne 'Win11') { $skipNote = '  （当前系统不是 Win11，将自动跳过）' }
            Write-Host ('  【{0}】[{1}] {2}{3}' -f $it.Id, $it.Cat, $it.Name, $skipNote) -ForegroundColor White
            foreach ($l in $it.Lines) { Write-Host ('      · ' + $l) -ForegroundColor DarkGray }
        }
        Write-Host ''
    }
    if (-not $Script:SkipConfirm) {
        $c = Read-Host '确认执行？(Y/N)'
        if ($c -notmatch '^[Yy]') { Write-Host '已取消。' -ForegroundColor Yellow; return }
    }

    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $Script:BackupDir = Join-Path $ScriptDir ("备份_" + $stamp)
    New-Item -ItemType Directory -Path $Script:BackupDir -Force | Out-Null
    $Script:LogFile = Join-Path $ScriptDir ("日志_" + $stamp + ".txt")
    Write-Log ("系统: {0} (Build {1}) | 备份目录: {2}" -f $OSKind, $osBuild, $Script:BackupDir) 'Cyan'

    foreach ($it in $valid) {
        Write-Log ("=== [{0}] {1} {2}" -f $it.Cat, $it.Id, $it.Name) 'Cyan'
        if ($it.OS -eq 'Win11' -and $OSKind -ne 'Win11') { Write-Log '跳过：当前不是 Win11 系统' 'DarkGray'; continue }
        try { & $it.Run } catch { Write-Log ("该项执行出错: " + $_.Exception.Message) 'Red' }
    }

    Save-Backup
    Write-Log ''
    Write-Log ("完成。共处理 {0} 项。日志文件: {1}" -f $valid.Count, $Script:LogFile) 'Green'
    Write-Log '提示：服务和计划任务的禁用会立即生效，个别设置需要注销或重启后完全生效。' 'Yellow'
}

function Invoke-Undo {
    $dirs = @(Get-ChildItem -LiteralPath $ScriptDir -Directory -Filter '备份_*' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
    if ($dirs.Count -eq 0) { Write-Host '没有找到备份目录，无需/无法撤销。' -ForegroundColor Yellow; return }
    $bdir = $dirs[0].FullName
    $bj = Join-Path $bdir 'backup.json'
    if (-not (Test-Path $bj)) { Write-Host '备份文件 backup.json 缺失，无法撤销。' -ForegroundColor Red; return }
    $bk = Get-Content -LiteralPath $bj -Raw -Encoding UTF8 | ConvertFrom-Json
    Write-Host ("使用最近备份恢复: " + $bdir + "（时间 " + $bk.Time + "）") -ForegroundColor Cyan

    $ok = 0; $fail = 0
    foreach ($r in @($bk.Registry)) {
        try {
            if ($r.Existed) {
                $k = [string]$r.Kind; $v = $r.Value
                switch ($k) {
                    'DWord'  { New-ItemProperty -Path $r.Path -Name $r.Name -Value ([int]$v) -PropertyType DWord -Force | Out-Null }
                    'QWord'  { New-ItemProperty -Path $r.Path -Name $r.Name -Value ([int64]$v) -PropertyType QWord -Force | Out-Null }
                    'String' { New-ItemProperty -Path $r.Path -Name $r.Name -Value ([string]$v) -PropertyType String -Force | Out-Null }
                    'ExpandString' { New-ItemProperty -Path $r.Path -Name $r.Name -Value ([string]$v) -PropertyType ExpandString -Force | Out-Null }
                    'MultiString' { New-ItemProperty -Path $r.Path -Name $r.Name -Value ([string[]]@($v)) -PropertyType MultiString -Force | Out-Null }
                    'Binary' {
                        $ba = New-Object byte[] @($v).Count
                        for ($i = 0; $i -lt @($v).Count; $i++) { $ba[$i] = [byte]$v[$i] }
                        New-ItemProperty -Path $r.Path -Name $r.Name -Value $ba -PropertyType Binary -Force | Out-Null
                    }
                    default { New-ItemProperty -Path $r.Path -Name $r.Name -Value $v -Force | Out-Null }
                }
            } else {
                Remove-ItemProperty -Path $r.Path -Name $r.Name -ErrorAction SilentlyContinue
            }
            $ok++
        } catch { $fail++; Write-Host ("恢复注册表失败: " + $r.Path + " | " + $r.Name + " - " + $_.Exception.Message) -ForegroundColor Red }
    }
    foreach ($k in @($bk.CreatedKeys)) {
        if ($k -and (Test-Path -Path $k)) {
            try {
                $ik = Get-Item -Path $k
                if (@($ik.GetValueNames()).Count -eq 0 -and @(Get-ChildItem $k -ErrorAction SilentlyContinue).Count -eq 0) { Remove-Item -Path $k -Force -ErrorAction SilentlyContinue }
            } catch { }
        }
    }
    foreach ($s in @($bk.Services)) {
        $p = "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Name)"
        try {
            if ($null -ne $s.Start) { Set-ItemProperty -Path $p -Name 'Start' -Value ([int]$s.Start) -Force }
            if ($null -ne $s.Delayed) { Set-ItemProperty -Path $p -Name 'DelayedAutoStart' -Value ([int]$s.Delayed) -Force }
            if ($s.WasRunning) { Start-Service -Name $s.Name -ErrorAction SilentlyContinue }
            Write-Host ("已恢复服务: " + $s.Name) -ForegroundColor Green
            $ok++
        } catch { $fail++; Write-Host ("恢复服务失败: " + $s.Name + " - " + $_.Exception.Message) -ForegroundColor Red }
    }
    foreach ($t in @($bk.Tasks)) {
        if ($t.State -ne 'Disabled') {
            try { Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction Stop | Out-Null; Write-Host ("已恢复任务: " + $t.Name) -ForegroundColor Green; $ok++ }
            catch { $fail++; Write-Host ("恢复任务失败: " + $t.Name + " - " + $_.Exception.Message) -ForegroundColor Red }
        }
    }
    if (@($bk.RemovedApps).Count -gt 0) {
        Write-Host ('已卸载的预装应用无法自动恢复，可在 Microsoft Store 搜索名称重新安装: ' + (@($bk.RemovedApps) -join ', ')) -ForegroundColor Yellow
    }
    foreach ($x in @($bk.Extras)) {
        if ($x -eq 'hibernate_was_on') {
            & powercfg.exe /hibernate on | Out-Null
            Write-Host '已重新开启休眠（hiberfil.sys 会重新创建）' -ForegroundColor Green
            $ok++
        } elseif ($x -eq 'onedrive_was_installed') {
            Write-Host 'OneDrive 已卸载无法自动恢复，需要时请到微软官网重新下载安装' -ForegroundColor Yellow
        }
    }
    Write-Host ("撤销完成：成功 {0} 处，失败 {1} 处。服务和计划任务可能需要注销或重启后完全生效。" -f $ok, $fail) -ForegroundColor Cyan
}

# ---------- 快捷参数：-List 只显示清单与说明（无需管理员） ----------
if ($List) {
    Show-Items
    Show-Details
    exit 0
}

# ---------- 管理员权限（自动提权） ----------
if (-not (Test-Admin)) {
    if ($NoElevate) { Write-Host '当前不是管理员，-NoElevate 模式下只允许查看，不执行修改。' -ForegroundColor Yellow; exit 1 }
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
    if ($Select) { $argLine += " -Select `"$Select`"" }
    if ($Undo) { $argLine += ' -Undo' }
    try { Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argLine | Out-Null; exit 0 }
    catch { Write-Host '未获得管理员权限，已取消。' -ForegroundColor Red; Read-Host '按回车退出' | Out-Null; exit 1 }
}

# ---------- 命令行模式：-Undo / -Select ----------
if ($Undo) { Invoke-Undo; exit 0 }

if ($Select -ne '') {
    $Script:Quiet = $true
    $ids = ConvertTo-Ids -Text $Select
    $Script:SkipConfirm = $true
    Invoke-Selected -Ids $ids
    exit 0
}

# ---------- 交互菜单 ----------
while ($true) {
    Show-Items
    $inp = Read-Host '请选择'
    if ($null -eq $inp) { break }
    $inp = $inp.Trim()
    if ($inp -match '^[Qq]$') { break }
    elseif ($inp -match '^[Ii]$') { Show-Details; continue }
    elseif ($inp -match '^[Uu]$') {
        $c = Read-Host '确认用最近一次备份恢复所有改动？(Y/N)'
        if ($c -match '^[Yy]') { Invoke-Undo }
        continue
    }
    elseif ($inp -match '^[Aa]$') {
        $ids = @($Items | Where-Object { -not $_.IsAdv } | ForEach-Object { $_.Id })
        Invoke-Selected -Ids $ids
        Read-Host '按回车返回菜单' | Out-Null
    }
    elseif ($inp -match '^[Ee]$') {
        $ids = @($Items | Where-Object { $_.IsAdv } | ForEach-Object { $_.Id })
        Write-Host '注意：进阶项更激进（关闭系统还原/休眠/Xbox 服务/OneDrive/锁屏与通知中心/视觉效果最佳性能/品牌预装应用），每项说明见上方或按 I 查看。' -ForegroundColor DarkYellow
        Invoke-Selected -Ids $ids
        Read-Host '按回车返回菜单' | Out-Null
    }
    else {
        $ids = ConvertTo-Ids -Text $inp
        if (@($ids).Count -eq 0) { Write-Host '输入无效，请输入 A、E、编号(如 1,3,15-18)、I、U 或 Q。' -ForegroundColor Yellow; continue }
        Invoke-Selected -Ids $ids
        Read-Host '按回车返回菜单' | Out-Null
    }
}