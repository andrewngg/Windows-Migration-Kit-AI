<#
  Windows 新电脑一键准备（AI Agent 友好环境） v1.0
  ------------------------------------------------------------
  适合重装/新购电脑后，把“让 AI agent 顺手干活”所需的环境逐项或整组装好。
  用法：
    1) 双击 NewPC_Prepare.cmd（推荐，会自动请求管理员权限）
    2) 或在管理员 PowerShell 中运行：
         powershell -NoProfile -ExecutionPolicy Bypass -File .\NewPC_Prepare.ps1
  菜单说明：
    A        = 执行全部 14 项（第 13 项没有 winget-apps.json 时会自动跳过）
    1,3,5-8  = 只执行指定编号
    I        = 查看每一项的详细中文作用解释
    Q        = 退出
  可选参数：
    -Select "2,4,6"      命令行直接执行指定编号（不弹菜单，不询问确认）
    -List                只查看清单与作用解释
    -GitName "Name"      第 10 项使用的 Git 用户名（不传则交互时询问）
    -GitEmail "a@b.com"  第 10 项使用的 Git 邮箱
    -WorkDir "D:\AgentWork"  第 11 项要创建的 agent 工作目录（默认有 D 盘放 D:\AgentWork，否则 C:\AgentWork）
  说明：
    - 安装类操作可重复执行，已安装的软件 winget 会自动跳过；
    - 不做系统级备份/撤销（安装的软件可在“设置→应用”卸载；系统开关可手动改回，每项说明里会写）。
#>
param(
    [string]$Select = '',
    [switch]$List,
    [string]$GitName = '',
    [string]$GitEmail = '',
    [string]$WorkDir = '',
    [switch]$NoElevate
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Continue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }

$ScriptDir = $PSScriptRoot
$Script:LogFile = $null
$Script:Quiet = $false
$Script:SkipConfirm = $false

function Write-Log {
    param([string]$msg, [string]$color = 'Gray')
    if (-not $Script:Quiet) { Write-Host $msg -ForegroundColor $color }
    if ($Script:LogFile) { Add-Content -LiteralPath $Script:LogFile -Value ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $msg) -Encoding UTF8 }
}

function Test-Admin {
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Refresh-Path {
    try {
        $mp = [Environment]::GetEnvironmentVariable('Path', 'Machine')
        $up = [Environment]::GetEnvironmentVariable('Path', 'User')
        $env:Path = (@($mp, $up) | Where-Object { $_ }) -join ';'
    } catch { }
}

function Get-Winget {
    Refresh-Path
    return (Get-Command 'winget.exe' -ErrorAction SilentlyContinue | Select-Object -First 1)
}

function Install-WingetApps {
    param([object[]]$Apps)   # 每项 @{ Id = 'Git.Git'; Name = 'Git' }
    $wg = Get-Winget
    if (-not $wg) { Write-Log 'winget 不可用：请先在“Microsoft Store”安装或更新“应用安装程序 (App Installer)”' 'Red'; return }
    foreach ($a in $Apps) {
        Write-Log ('  -> 安装 ' + $a.Name + ' (' + $a.Id + ') ...') 'Cyan'
        $wa = @('install', '--id', $a.Id, '--exact', '--source', 'winget', '--silent', '--disable-interactivity', '--accept-package-agreements', '--accept-source-agreements')
        & $wg.Source @wa 2>&1 | ForEach-Object { Write-Log ('     ' + $_) 'DarkGray' }
        if ($LASTEXITCODE -eq 0) { Write-Log ('     完成: ' + $a.Name) 'Green' }
        else { Write-Log ('     未新装或安装返回码 ' + $LASTEXITCODE + '（可能已安装，稍后可用命令验证）: ' + $a.Name) 'Yellow' }
    }
    Refresh-Path
}

# ============================ 清单定义 ============================

$Items = @(
    [PSCustomObject]@{
        Id = 1; Cat = '环境'; Name = '安装/更新 PowerShell 7 最新版'
        Lines = @(
            '调用同目录的 Install_Latest_PowerShell.ps1：自动检测并安装/升级到最新正式版 PowerShell 7（winget → 官方 MSI/MSIX/ZIP 回退）；',
            '若同目录没有该脚本，则退化为用 winget 安装 Microsoft.PowerShell；',
            '作用：新版语法、默认 UTF-8、更好的性能与跨平台脚本兼容；不影响系统自带的 Windows PowerShell 5.1。'
        )
        Run = {
            $sib = Join-Path $ScriptDir 'Install_Latest_PowerShell.ps1'
            if (Test-Path -LiteralPath $sib) {
                & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $sib -NoPause
                if ($LASTEXITCODE -ne 0) { Write-Log 'PowerShell 7 安装脚本返回非 0，可单独运行 Install_Latest_PowerShell.cmd 查看详细输出' 'Yellow' }
            } else {
                Write-Log '未找到同目录 Install_Latest_PowerShell.ps1，改用 winget 安装' 'Yellow'
                Install-WingetApps -Apps @(@{ Id = 'Microsoft.PowerShell'; Name = 'PowerShell 7' })
            }
        }
    },
    [PSCustomObject]@{
        Id = 2; Cat = '环境'; Name = 'winget 批量安装常用软件（Git、7-Zip、终端、VS Code、Python、Node、FFmpeg、jq、gh）'
        Lines = @(
            '通过 winget 官方源静默安装：Git、7-Zip、Windows Terminal、Visual Studio Code、Python 3.12、Node.js LTS、FFmpeg、jq、GitHub CLI；',
            '已安装的会自动跳过；',
            '作用：AI agent 常用的命令行工具、脚本运行时、代码编辑器和音视频/JSON 处理工具一次到位；',
            '需要“应用安装程序 (App Installer)”才能使用 winget，Win10 19H1+ 一般自带或可在 Store 更新。'
        )
        Run = {
            Install-WingetApps -Apps @(
                @{ Id = 'Git.Git'; Name = 'Git' },
                @{ Id = '7zip.7zip'; Name = '7-Zip' },
                @{ Id = 'Microsoft.WindowsTerminal'; Name = 'Windows Terminal' },
                @{ Id = 'Microsoft.VisualStudioCode'; Name = 'Visual Studio Code' },
                @{ Id = 'Python.Python.3.12'; Name = 'Python 3.12' },
                @{ Id = 'OpenJS.NodeJS.LTS'; Name = 'Node.js LTS' },
                @{ Id = 'Gyan.FFmpeg'; Name = 'FFmpeg' },
                @{ Id = 'jqlang.jq'; Name = 'jq' },
                @{ Id = 'GitHub.cli'; Name = 'GitHub CLI' }
            )
        }
    },
    [PSCustomObject]@{
        Id = 3; Cat = '环境'; Name = '系统开关：脚本执行策略、长路径、开发者模式、显示文件扩展名'
        Lines = @(
            '当前用户 PowerShell 执行策略设为 RemoteSigned：本地写的 .ps1 可直接运行，不必每次加 -ExecutionPolicy Bypass；',
            '开启长路径支持（LongPathsEnabled=1）：深层 node_modules / Python 包路径不再报“文件名太长”；',
            '开启开发者模式（AllowDevelopmentWithoutDevLicense=1）：允许创建符号链接、调试等；',
            '资源管理器显示文件扩展名（HideFileExt=0）：agent 读写文件时不容易把 .txt/.bat 搞混；',
            '全部可逆（手动改回即可，注销后生效）。'
        )
        Run = {
            try { Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned -Force -ErrorAction Stop; Write-Log '已设置 PowerShell 执行策略(当前用户): RemoteSigned' 'Green' } catch { Write-Log ('设置执行策略失败: ' + $_.Exception.Message) 'Red' }
            try {
                New-Item -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Force | Out-Null
                New-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'LongPathsEnabled' -Value 1 -PropertyType DWord -Force | Out-Null
                Write-Log '已开启长路径支持: LongPathsEnabled=1' 'Green'
            } catch { Write-Log ('开启长路径失败: ' + $_.Exception.Message) 'Red' }
            try {
                New-Item -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' -Force | Out-Null
                New-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' -Name 'AllowDevelopmentWithoutDevLicense' -Value 1 -PropertyType DWord -Force | Out-Null
                Write-Log '已开启开发者模式' 'Green'
            } catch { Write-Log ('开启开发者模式失败: ' + $_.Exception.Message) 'Red' }
            try {
                New-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name 'HideFileExt' -Value 0 -PropertyType DWord -Force | Out-Null
                Write-Log '已设置资源管理器显示文件扩展名' 'Green'
            } catch { Write-Log ('设置显示扩展名失败: ' + $_.Exception.Message) 'Red' }
        }
    },
    [PSCustomObject]@{
        Id = 4; Cat = '电源'; Name = '插电时永不睡眠、不关闭硬盘（屏幕 10 分钟后关闭）'
        Lines = @(
            'powercfg：接通电源时“睡眠=从不”“休眠超时=从不”“关闭硬盘=从不”，显示器 10 分钟后关闭；',
            '作用：AI agent 跑长任务、下载或远程操作时电脑不会自动睡着；显示器关闭不影响后台程序运行；',
            '只改“接通电源(AC)”方案，用电池时保持原样；可在 设置→电源和睡眠 里改回。'
        )
        Run = {
            & powercfg.exe /change standby-timeout-ac 0
            & powercfg.exe /change hibernate-timeout-ac 0
            & powercfg.exe /change disk-timeout-ac 0
            & powercfg.exe /change monitor-timeout-ac 10
            Write-Log '已设置：插电不睡眠/不休眠/不关硬盘，显示器 10 分钟关闭' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 5; Cat = '系统'; Name = '时区设为 UTC+8（吉隆坡 / 新加坡）并同步时间'
        Lines = @(
            'Set-TimeZone 设为 "Singapore Standard Time"（UTC+8，马来西亚/新加坡/北京同一时区），并尝试 w32tm 立即同步时间；',
            '作用：定时任务、日志时间戳、脚本里获取的当前时间与本地一致。'
        )
        Run = {
            try {
                Set-TimeZone -Id 'Singapore Standard Time' -ErrorAction Stop
                Write-Log '已设置时区: Singapore Standard Time (UTC+8)' 'Green'
            } catch { Write-Log ('设置时区失败: ' + $_.Exception.Message) 'Red' }
            try { Start-Service w32time -ErrorAction SilentlyContinue; & w32tm.exe /resync | Out-Null } catch { }
        }
    },
    [PSCustomObject]@{
        Id = 6; Cat = '手机'; Name = '安装 Android platform-tools（adb / fastboot）+ scrcpy，并关闭 USB 选择性挂起'
        Lines = @(
            '下载 Google 官方 platform-tools 最新 zip 解压到 C:\Android\platform-tools 并加入系统 PATH（已有 adb.exe 则跳过下载）；',
            '用 winget 安装 scrcpy（手机投屏 + 键鼠控制）；',
            '关闭当前电源方案的“USB 选择性挂起（接通电源）”，减少 adb 长时间运行掉线；',
            '作用：手机自动化（TikTok 群控、uiautomator 抓取、装 APK、投屏）的常用工具一次配齐；',
            '手机端还需在 开发者选项 里打开“USB 调试”。'
        )
        Run = {
            $root = 'C:\Android'
            $pt = Join-Path $root 'platform-tools'
            $adb = Join-Path $pt 'adb.exe'
            if (-not (Test-Path -LiteralPath $adb)) {
                $zip = Join-Path $env:TEMP 'platform-tools-latest-windows.zip'
                Write-Log '下载 Android platform-tools (dl.google.com)...' 'Cyan'
                try {
                    Invoke-WebRequest -Uri 'https://dl.google.com/android/repository/platform-tools-latest-windows.zip' -OutFile $zip -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop
                    New-Item -ItemType Directory -Path $root -Force | Out-Null
                    Expand-Archive -LiteralPath $zip -DestinationPath $root -Force -ErrorAction Stop
                    Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
                    if (Test-Path -LiteralPath $adb) { Write-Log ('已解压到: ' + $pt) 'Green' } else { Write-Log '下载解压后未找到 adb.exe' 'Red' }
                } catch { Write-Log ('下载/解压 platform-tools 失败: ' + $_.Exception.Message) 'Red' }
            } else { Write-Log ('已存在: ' + $adb) 'DarkGray' }
            if (Test-Path -LiteralPath $pt) {
                try {
                    $mp = [Environment]::GetEnvironmentVariable('Path', 'Machine')
                    if (($mp -split ';') -notcontains $pt) {
                        [Environment]::SetEnvironmentVariable('Path', ($mp.TrimEnd(';') + ';' + $pt), 'Machine')
                        Write-Log ('已把 ' + $pt + ' 加入系统 PATH（新开终端生效）') 'Green'
                    } else { Write-Log 'PATH 中已包含 platform-tools' 'DarkGray' }
                } catch { Write-Log ('写入 PATH 失败: ' + $_.Exception.Message) 'Yellow' }
            }
            Install-WingetApps -Apps @(@{ Id = 'Genymobile.scrcpy'; Name = 'scrcpy' })
            & powercfg.exe /setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0
            & powercfg.exe /setactive SCHEME_CURRENT
            Write-Log '已关闭（接通电源下的）USB 选择性挂起' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 7; Cat = '远程'; Name = '启用 OpenSSH Server（开机自启，防火墙只允许局域网访问 22 端口）'
        Lines = @(
            '安装 Windows 可选功能 OpenSSH.Server，设 sshd 服务自动启动并立即启动；',
            '防火墙规则 OpenSSH-Server-In-TCP 仅放行本地局域网地址（LocalSubnet），不直接对公网开放；',
            '作用：方便其他设备/agent 通过 ssh 远程执行命令（默认用 Windows 账号密码或已配置的公钥登录）；',
            '如果不需要远程访问可以跳过本项；当前用户名可用 whoami 查看。'
        )
        Run = {
            try {
                $cap = Get-WindowsCapability -Online -Name 'OpenSSH.Server*' -ErrorAction Stop | Select-Object -First 1
                if (-not $cap) { Write-Log '系统镜像中未找到 OpenSSH.Server 可选功能' 'Red'; return }
                if ($cap.State -ne 'Installed') {
                    Write-Log '正在安装 OpenSSH.Server 可选功能（需要联网，可能稍慢）...' 'Cyan'
                    Add-WindowsCapability -Online -Name $cap.Name -ErrorAction Stop | Out-Null
                } else { Write-Log 'OpenSSH.Server 已安装' 'DarkGray' }
                Set-Service -Name sshd -StartupType Automatic -ErrorAction Stop
                Start-Service -Name sshd -ErrorAction Stop
                $rule = Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue
                if (-not $rule) {
                    New-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -DisplayName 'OpenSSH Server (sshd)' -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 -RemoteAddress LocalSubnet -ErrorAction Stop | Out-Null
                } else {
                    Set-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -Enabled True -RemoteAddress LocalSubnet -Action Allow -ErrorAction SilentlyContinue
                }
                Write-Log 'sshd 已启动并设为自动；防火墙仅允许局域网访问 22 端口' 'Green'
            } catch { Write-Log ('启用 OpenSSH Server 失败: ' + $_.Exception.Message) 'Red' }
        }
    },
    [PSCustomObject]@{
        Id = 8; Cat = 'Linux'; Name = '安装 WSL2 + Ubuntu（需要重启后继续设置 Linux 用户名密码）'
        Lines = @(
            '执行 wsl --install -d Ubuntu：自动启用“适用于 Linux 的虚拟机平台”和 WSL 组件并安装 Ubuntu；',
            '作用：给 agent 提供 Linux 命令行环境（bash、grep、sed、Python/Linux 工具、Docker 等）；',
            '注意：首次执行后通常需要重启电脑，重启后 Ubuntu 会弹窗让你设置 Linux 用户名和密码；',
            'Win10 需 2004(19041) 及以上；若命令不可用会尝试用 DISM 开启所需功能。'
        )
        Run = {
            $wsl = Get-Command 'wsl.exe' -ErrorAction SilentlyContinue
            if (-not $wsl) {
                try {
                    & dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart | Out-Null
                    & dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart | Out-Null
                    Write-Log '已开启 WSL 与虚拟机平台功能：请重启电脑后再运行本项一次，然后执行 wsl --install -d Ubuntu' 'Yellow'
                } catch { Write-Log ('开启 WSL 功能失败: ' + $_.Exception.Message) 'Red' }
                return
            }
            Write-Log '执行 wsl --install -d Ubuntu（可能需要下载，耗时较久）...' 'Cyan'
            & wsl.exe --install -d Ubuntu 2>&1 | ForEach-Object { Write-Log ('  ' + $_) 'DarkGray' }
            Write-Log '若提示需要重启，请重启后再打开 Ubuntu 完成首次用户名/密码设置；已安装过会直接提示。' 'Yellow'
        }
    },
    [PSCustomObject]@{
        Id = 9; Cat = '浏览器'; Name = '安装 Google Chrome + Playwright 浏览器自动化环境'
        Lines = @(
            '用 winget 安装 Google Chrome；',
            '如果已装 Python 则执行 pip install playwright 与 python -m playwright install chromium；否则若已装 Node 则执行 npm install -g playwright 与 npx playwright install chromium；',
            '作用：让 agent 可以自动打开网页、抓取/截图/填表/做浏览器自动化；',
            '建议先执行第 2 项装好 Python/Node 再跑本项（新装的 Python/Node 需要重新打开本脚本或新终端才能识别）。'
        )
        Run = {
            Install-WingetApps -Apps @(@{ Id = 'Google.Chrome'; Name = 'Google Chrome' })
            Refresh-Path
            $py = Get-Command 'python.exe' -ErrorAction SilentlyContinue
            $npm = Get-Command 'npm.cmd' -ErrorAction SilentlyContinue
            if ($py) {
                Write-Log '检测到 Python，安装 Playwright（Python 版）...' 'Cyan'
                & $py.Source -m pip install --upgrade playwright 2>&1 | ForEach-Object { Write-Log ('  ' + $_) 'DarkGray' }
                & $py.Source -m playwright install chromium 2>&1 | ForEach-Object { Write-Log ('  ' + $_) 'DarkGray' }
                Write-Log 'Playwright(Python) 安装流程结束' 'Green'
            } elseif ($npm) {
                Write-Log '检测到 Node.js，安装 Playwright（Node 版）...' 'Cyan'
                & npm.cmd install -g playwright 2>&1 | ForEach-Object { Write-Log ('  ' + $_) 'DarkGray' }
                & npm.cmd exec --yes playwright install chromium 2>&1 | ForEach-Object { Write-Log ('  ' + $_) 'DarkGray' }
                Write-Log 'Playwright(Node) 安装流程结束' 'Green'
            } else {
                Write-Log '未检测到 Python 或 Node.js：请先执行第 2 项，或重新打开脚本后再运行本项' 'Yellow'
            }
        }
    },
    [PSCustomObject]@{
        Id = 10; Cat = '开发'; Name = 'Git 基础配置（用户名/邮箱/默认分支 main/长路径兼容）+ 检查 SSH key'
        Lines = @(
            'git config --global：init.defaultBranch=main、core.longpaths=true；',
            '如果系统还没配置过 user.name / user.email：优先用 -GitName / -GitEmail 参数，交互模式下会询问你输入（可留空跳过）；',
            '检查 %USERPROFILE%\.ssh 下是否已有 SSH 公钥，没有则提示用 ssh-keygen -t ed25519 生成（不会自动替你生成密钥）；',
            '作用：clone/commit/push 不乱分支、长路径仓库不报错、远程推送有密钥可用。'
        )
        Run = {
            $git = Get-Command 'git.exe' -ErrorAction SilentlyContinue
            if (-not $git) { Write-Log '未检测到 git：请先执行第 2 项安装 Git，然后重新打开脚本再运行本项' 'Yellow'; return }
            $curName = (& git.exe config --global user.name 2>$null | Select-Object -First 1)
            if (-not $curName) {
                $gname = $GitName
                if (-not $gname -and -not $Script:Quiet -and $Host.Name -eq 'ConsoleHost') { $gname = Read-Host '请输入 Git 用户名（直接回车跳过）' }
                if ($gname) { & git.exe config --global user.name $gname; Write-Log ('已设置 git user.name = ' + $gname) 'Green' } else { Write-Log '未设置 git user.name（稍后可手动设置）' 'Yellow' }
            } else { Write-Log ('git user.name 已存在: ' + $curName) 'DarkGray' }
            $curMail = (& git.exe config --global user.email 2>$null | Select-Object -First 1)
            if (-not $curMail) {
                $gmail = $GitEmail
                if (-not $gmail -and -not $Script:Quiet -and $Host.Name -eq 'ConsoleHost') { $gmail = Read-Host '请输入 Git 邮箱（直接回车跳过）' }
                if ($gmail) { & git.exe config --global user.email $gmail; Write-Log ('已设置 git user.email = ' + $gmail) 'Green' } else { Write-Log '未设置 git user.email（稍后可手动设置）' 'Yellow' }
            } else { Write-Log ('git user.email 已存在: ' + $curMail) 'DarkGray' }
            & git.exe config --global init.defaultBranch main
            & git.exe config --global core.longpaths true
            Write-Log '已设置 git: 默认分支 main、core.longpaths=true' 'Green'
            $keys = @(Get-ChildItem -Path (Join-Path $env:USERPROFILE '.ssh') -Filter '*.pub' -ErrorAction SilentlyContinue)
            if ($keys.Count -gt 0) { Write-Log ('已发现 SSH 公钥: ' + ($keys | ForEach-Object { $_.Name })) 'Green' }
            else { Write-Log '未发现 SSH 公钥；需要推 GitHub 等远程仓库时可运行： ssh-keygen -t ed25519 -C "你的邮箱"' 'Yellow' }
        }
    },
    [PSCustomObject]@{
        Id = 11; Cat = '目录'; Name = '创建统一的 Agent 工作目录并写入环境变量 AGENT_WORK'
        Lines = @(
            '默认路径：有 D 盘用 D:\AgentWork，否则用 C:\AgentWork；也可以用 -WorkDir 参数指定；',
            '创建目录，并把路径写入当前用户环境变量 AGENT_WORK（新开终端后可用 %AGENT_WORK% 或 $env:AGENT_WORK 引用）；',
            '作用：以后让 agent 下载、生成脚本/报告/临时文件都放这里，文件好找、迁移好备份。'
        )
        Run = {
            $dir = $WorkDir
            if (-not $dir) { if (Test-Path -LiteralPath 'D:\') { $dir = 'D:\AgentWork' } else { $dir = 'C:\AgentWork' } }
            try {
                New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null
                [Environment]::SetEnvironmentVariable('AGENT_WORK', $dir, 'User')
                $env:AGENT_WORK = $dir
                Write-Log ('已创建目录: ' + $dir + '，并设置用户环境变量 AGENT_WORK') 'Green'
            } catch { Write-Log ('创建工作目录失败: ' + $_.Exception.Message) 'Red' }
        }
    },
    [PSCustomObject]@{
        Id = 12; Cat = '迁移'; Name = '导出本机 winget 软件清单到 winget-apps.json'
        Lines = @(
            '执行 winget export 把所有可识别的已安装软件导出到脚本同目录的 winget-apps.json；',
            '作用：以后重装/换新电脑时，把该 json 放到脚本旁边，执行第 13 项即可一键还原软件（也可拿到旧电脑上导出再拷过来）。'
        )
        Run = {
            $wg = Get-Winget
            if (-not $wg) { Write-Log 'winget 不可用，无法导出' 'Red'; return }
            $out = Join-Path $ScriptDir 'winget-apps.json'
            & $wg.Source export -o $out --accept-source-agreements 2>&1 | ForEach-Object { Write-Log ('  ' + $_) 'DarkGray' }
            if (Test-Path -LiteralPath $out) { Write-Log ('已导出软件清单: ' + $out) 'Green' } else { Write-Log '导出未生成文件（可能 winget 版本过旧或被策略限制）' 'Yellow' }
        }
    },
    [PSCustomObject]@{
        Id = 13; Cat = '迁移'; Name = '从 winget-apps.json 一键还原软件（winget import）'
        Lines = @(
            '读取脚本同目录的 winget-apps.json（先运行第 12 项在旧电脑导出，再复制到新电脑脚本目录）；',
            '执行 winget import 静默安装清单里的软件，已装的会跳过、源里找不到的会提示；',
            '找不到 winget-apps.json 时自动跳过本项。'
        )
        Run = {
            $file = Join-Path $ScriptDir 'winget-apps.json'
            if (-not (Test-Path -LiteralPath $file)) { Write-Log '未找到 winget-apps.json，跳过（请先导出/复制清单过来）' 'DarkGray'; return }
            $wg = Get-Winget
            if (-not $wg) { Write-Log 'winget 不可用，无法导入' 'Red'; return }
            Write-Log ('开始按清单安装: ' + $file) 'Cyan'
            & $wg.Source import -i $file --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1 | ForEach-Object { Write-Log ('  ' + $_) 'DarkGray' }
            Write-Log 'winget import 流程结束（输出里标 Failed 的软件可手动补装）' 'Green'
        }
    },
    [PSCustomObject]@{
        Id = 14; Cat = '安全'; Name = '创建一个系统还原点（仅当系统还原已开启时有效）'
        Lines = @(
            '调用 Checkpoint-Computer 创建名为 "NewPC-Prepare" 的系统还原点；',
            '作用：装驱动/软件/做精简前留一个回滚点；',
            '如果之前用优化脚本第 15 项关闭了系统还原，本项会失败并提示——需要先在“系统属性→系统保护”里重新开启。'
        )
        Run = {
            try {
                Checkpoint-Computer -Description 'NewPC-Prepare' -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
                Write-Log '已创建系统还原点: NewPC-Prepare' 'Green'
            } catch { Write-Log ('创建还原点失败（可能系统还原未开启或刚创建过）：' + $_.Exception.Message) 'Yellow' }
        }
    }
)

# ============================ 界面与执行 ============================

function Show-Items {
    Write-Host ''
    Write-Host ('==================== Windows 新电脑一键准备（AI Agent 环境） ====================') -ForegroundColor Cyan
    Write-Host ('  当前系统: ' + (Get-CimInstance Win32_OperatingSystem).Caption + ' | Build ' + [int](Get-CimInstance Win32_OperatingSystem).BuildNumber) -ForegroundColor DarkCyan
    Write-Host '  编号  分类    项目'
    foreach ($it in $Items) { Write-Host ('  {0,-4} [{1}] {2}' -f $it.Id, $it.Cat, $it.Name) }
    Write-Host '------------------------------------------------------------------------------'
    Write-Host '  A=执行全部(1-14)   1,3,5-8=只执行这些   I=每项详细作用   Q=退出'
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
            Write-Host ('  【{0}】[{1}] {2}' -f $it.Id, $it.Cat, $it.Name) -ForegroundColor White
            foreach ($l in $it.Lines) { Write-Host ('      · ' + $l) -ForegroundColor DarkGray }
        }
        Write-Host ''
    }
    if (-not $Script:SkipConfirm -and $Host.Name -eq 'ConsoleHost') {
        $c = Read-Host '确认执行？(Y/N)'
        if ($c -notmatch '^[Yy]') { Write-Host '已取消。' -ForegroundColor Yellow; return }
    }

    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $Script:LogFile = Join-Path $ScriptDir ('日志_新机准备_' + $stamp + '.txt')
    Write-Host ('执行日志: ' + $Script:LogFile) -ForegroundColor DarkCyan

    foreach ($it in $valid) {
        Write-Log ''
        Write-Log ('=== [{0}] {1} {2}' -f $it.Cat, $it.Id, $it.Name) 'Cyan'
        try { & $it.Run } catch { Write-Log ('该项执行出错: ' + $_.Exception.Message) 'Red' }
    }
    Write-Log ''
    Write-Log ('完成。共处理 {0} 项。日志文件: {1}' -f $valid.Count, $Script:LogFile) 'Green'
}

# ---------- 只读预览 ----------
if ($List) { Show-Items; Show-Details; exit 0 }

# ---------- 自动提权 ----------
if (-not (Test-Admin)) {
    if ($NoElevate) { Write-Host '当前不是管理员，-NoElevate 模式下只允许查看，不执行修改。' -ForegroundColor Yellow; exit 1 }
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Path)`""
    if ($Select) { $argLine += " -Select `"$Select`"" }
    if ($GitName) { $argLine += " -GitName `"$GitName`"" }
    if ($GitEmail) { $argLine += " -GitEmail `"$GitEmail`"" }
    if ($WorkDir) { $argLine += " -WorkDir `"$WorkDir`"" }
    try { Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argLine | Out-Null; exit 0 }
    catch { Write-Host '未获得管理员权限，已取消。' -ForegroundColor Red; Read-Host '按回车退出' | Out-Null; exit 1 }
}

# ---------- 命令行选择模式 ----------
if ($Select -ne '') {
    $Script:Quiet = $true
    $Script:SkipConfirm = $true
    Invoke-Selected -Ids (ConvertTo-Ids -Text $Select)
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
    elseif ($inp -match '^[Aa]$') {
        Invoke-Selected -Ids @($Items | ForEach-Object { $_.Id })
        Read-Host '按回车返回菜单' | Out-Null
    }
    else {
        $ids = ConvertTo-Ids -Text $inp
        if (@($ids).Count -eq 0) { Write-Host '输入无效，请输入 A、编号(如 1,3,5-8)、I 或 Q。' -ForegroundColor Yellow; continue }
        Invoke-Selected -Ids $ids
        Read-Host '按回车返回菜单' | Out-Null
    }
}