# Windows 一键迁移准备工具箱

> 面向 Windows 10 / 11 的通用脚本合集：**精简优化 + 安装最新 PowerShell 7 + 新电脑 AI Agent 环境准备 + 恢复系统自动更新**。  
> 全部为中文交互菜单、可逐项执行、每项带作用解释；不含任何个人路径、用户名或机器信息，可直接迁移到任意电脑。

[![Platform](https://img.shields.io/badge/Platform-Windows%2010%20%7C%2011-0078D6)](#)
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207-5391FE)](#)
[![License](https://img.shields.io/badge/License-MIT-green)](#许可)

---

## 包含的脚本

| 脚本 | 双击启动 | 用途 |
|---|---|---|
| `Windows_Optimize.ps1` | `Windows_Optimize.cmd` | **Windows 精简优化**：14 项常规 + 7 项进阶（可选），执行前自动备份、按 `U` 可一键撤销 |
| `NewPC_Prepare.ps1` | `NewPC_Prepare.cmd` | **新电脑 AI Agent 环境准备**：14 项可选菜单（装软件、系统开关、电源、adb、OpenSSH、WSL、浏览器自动化、Git、工作目录、迁移清单等） |
| `Install_Latest_PowerShell.ps1` | `Install_Latest_PowerShell.cmd` | **一键安装/更新最新版 PowerShell 7**（winget 优先，官方 MSI / MSIX / ZIP 自动回退） |
| `Windows_EnableAutoUpdate.ps1` | `Windows_EnableAutoUpdate.cmd` | **恢复 Windows 自动更新**：撤销优化脚本里对更新的关闭与版本锁定（可选 `-KeepVersionLock` 只恢复更新不解除版本锁定） |

> 所有 `.cmd` 只是启动器，会自动请求管理员权限；Windows 自带的 PowerShell 5.1 与 PowerShell 7 可共存。

---

## 快速开始

1. 下载本仓库（`Code → Download ZIP` 或 `git clone`），解压到一个固定目录。
2. 双击对应 `.cmd`，在用户账户控制弹窗点“是”。
3. 在菜单里选择：
   - `A`：执行全部项目（进阶项在 `Windows_Optimize` 里默认不随 `A` 执行，按 `E` 或编号执行）
   - 输入编号（如 `1,3,5-8`）：只执行这些项
   - `I`：查看每一项的详细中文作用解释
   - `U`（仅优化脚本）：用最近一次备份一键撤销
   - `Q`：退出

**新电脑推荐顺序**

```
1. 装好 Windows 驱动与系统更新
2. 运行 NewPC_Prepare.cmd  → 选需要的项（如 2,3,4,5,6,10,11）
3. 运行 Windows_Optimize.cmd → 先 A（常规项），需要更彻底再按 E（进阶项）
4. 运行 Install_Latest_PowerShell.cmd（若第 2 步没装 PowerShell 7）
```

---

## 1. Windows_Optimize.ps1 —— 精简优化

### 用法

```powershell
# 双击 Windows_Optimize.cmd 即可；也可命令行：
powershell -NoProfile -ExecutionPolicy Bypass -File .\Windows_Optimize.ps1

# 只查看清单与每项作用（只读、无需管理员）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Windows_Optimize.ps1 -List

# 直接执行指定编号（跳过菜单和确认）
powershell -NoProfile -ExecutionPolicy Bypass -File .\Windows_Optimize.ps1 -Select "1,2,8,9"

# 用最近一次备份撤销
powershell -NoProfile -ExecutionPolicy Bypass -File .\Windows_Optimize.ps1 -Undo
```

### 常规项（1–14，按 `A` 执行）

| # | 分类 | 项目 | 作用 / 代价 |
|---|---|---|---|
| 1 | 应用 | 卸载预装商店应用并移除系统预置包 | 按系统自动选清单（Win10 16 个 / Win11 28 个）；释放磁盘、减少后台 UWP 与推荐弹窗；保留 Store、照片、画图、记事本、计算器、终端、截图、相机、时钟、录音机、安全中心；可从 Store 重装 |
| 2 | 推广 | 关闭系统推荐、建议与自动安装推广应用 | 关内容分发管理器建议应用、开始菜单推荐、静默装应用；Win11 另关“为你推荐”与账户通知 |
| 3 | 推广 | 关闭 Win11 小组件新闻资讯、任务栏小组件与聊天图标（仅 Win11） | 减少小组件联网和内存占用；Win10 自动跳过 |
| 4 | 隐私 | 关闭 Win11 Copilot 与 Recall（仅 Win11） | 关闭 Copilot 与 AI 截图记忆；Win10 自动跳过 |
| 5 | 服务 | 禁用后台常驻服务 | SysMain、WSearch（搜索索引会变慢）、DiagTrack、TrkWks；Win11 另含 dmwappushservice；uhssvc、UevAgentService、AppVClient、RemoteRegistry、RemoteAccess、ssh-agent（用 SSH 密钥的请跳过）、GoogleUpdater*（存在才禁用） |
| 6 | 任务 | 禁用遥测/兼容性/更新提醒/诊断/安装唤醒等计划任务 | 减少后台定时唤醒与诊断收集，不存在自动跳过 |
| 7 | 任务 | 禁用企业/冷门功能计划任务 | 域加入、脱机文件、自动部署、存储分层、AD RMS、.NET NGEN 等，不存在自动跳过 |
| 8 | Edge | 关闭 Edge 自启动、更新器自启，禁用 Edge 自动更新与后台助手任务 | 开机不再自弹 Edge；Edge 改为手动在“关于 Microsoft Edge”里更新 |
| 9 | 更新 | 锁定功能更新大版本 | Win10 固定 22H2（防推 Win11）；Win11 固定当前大版本（如 24H2）；Defender 病毒库不受影响 |
| 10 | 更新 | 关闭自动检测/安装更新并锁定更新设置界面 | 写入 NoAutoUpdate、SetDisableUXWUAccess 等策略；**不停用 Windows Update 服务本身**；Win11 部分旧策略可能被忽略，防大版本靠第 9 项 |
| 11 | 隐私 | 遥测限制最低档 + 关闭传递优化 P2P | 减少遥测上报，更新不再 P2P 上传带宽 |
| 12 | 搜索 | 关闭搜索云内容、搜索历史、Bing 网页搜索、联想、Cortana、后台应用常驻 | 任务栏搜索只查本地；代价是搜不到网页结果 |
| 13 | 性能 | 关闭 GameDVR 录屏与自动游戏模式 | 减少后台录制开销 |
| 14 | 隐私 | 关闭广告 ID、资源管理器推广通知、个性化体验与反馈邀请 | 少广告、少隐私上报 |

### 进阶项（15–21，默认不随 `A` 执行；按 `E` 或输入编号）

| # | 分类 | 项目 | 作用 / 代价 |
|---|---|---|---|
| 15 | 进阶·还原 | 关闭系统还原并禁用卷影复制服务（VSS） | 省还原点空间与后台快照写入；已有还原点不自动删；代价：不能再用系统还原回滚 |
| 16 | 进阶·磁盘 | 关闭休眠，删除 hiberfil.sys | 释放约物理内存 40%–80% 的磁盘（16GB 约 6GB）；失去休眠与快速启动 |
| 17 | 进阶·游戏 | 禁用 Xbox 系列后台服务 | XblAuthManager、XblGameSave、XboxGipSvc、XboxNetApiSvc；不玩 Xbox/Game Pass 时可选 |
| 18 | 进阶·应用 | 卸载 OneDrive | 结束进程并调用官方卸载程序；不删个人文件；撤销需到官网重装 |
| 19 | 进阶·界面 | 关闭“资讯和兴趣”任务栏源、锁屏与通知中心 | 少新闻流和弹窗；看不到通知汇总；注销/重启资源管理器后生效 |
| 20 | 进阶·性能 | 视觉效果设为“最佳性能” | 关闭窗口动画、阴影、透明；观感朴素；注销/重启资源管理器后生效 |
| 21 | 进阶·应用 | 卸载品牌预装推广应用（HP/Lenovo/Dell/华硕） | 按 Appx 包名白名单匹配，匹配到才卸载；Win32 热键/驱动程序与 McAfee 等桌面软件不动 |

### 安全与撤销机制

- **不停止/禁用** Windows Update 服务、Defender、防火墙、驱动或任何安全软件。
- 执行前自动把改动前的注册表原值、服务启动类型、计划任务状态、卸载记录备份到脚本同目录 `备份_日期时间\backup.json`，日志写入 `日志_日期时间.txt`。
- 菜单按 `U` 或 `-Undo` 可精确恢复；卸载的预装应用可从 Microsoft Store 重新安装；OneDrive 需官网重装。
- 未包含的高风险/不可逆操作（需自行处理）：`DISM /StartComponentCleanup /ResetBase`、禁用更新服务、关闭 Defender/防火墙、删页面文件、卸载 Edge/WebView2、删 VCLibs/WindowsAppRuntime 等。
- Win10 22H2 已结束官方支持，锁定 22H2 后不会收到新的月度安全补丁（Defender 病毒库仍可更新）；Win11 锁定当前大版本后仍可收到当前版本内的安全更新。

---

## 2. NewPC_Prepare.ps1 —— 新电脑 AI Agent 环境准备

### 用法

```powershell
# 双击 NewPC_Prepare.cmd；或：
powershell -NoProfile -ExecutionPolicy Bypass -File .\NewPC_Prepare.ps1

# 只读预览清单与说明
powershell -NoProfile -ExecutionPolicy Bypass -File .\NewPC_Prepare.ps1 -List

# 命令行逐项执行
powershell -NoProfile -ExecutionPolicy Bypass -File .\NewPC_Prepare.ps1 -Select "2,3,4,5,10,11" -GitName "Your Name" -GitEmail "you@example.com"
```

参数：`-Select` 指定编号；`-GitName` / `-GitEmail` 第 10 项 Git 配置；`-WorkDir` 第 11 项工作目录；`-List` 只读预览。

### 项目清单（14 项）

| # | 分类 | 项目 | 说明 |
|---|---|---|---|
| 1 | 环境 | 安装/更新 PowerShell 7 最新版 | 调用同目录 `Install_Latest_PowerShell.ps1` |
| 2 | 环境 | winget 批量装常用软件 | Git、7-Zip、Windows Terminal、VS Code、Python 3.12、Node.js LTS、FFmpeg、jq、GitHub CLI（已装自动跳过） |
| 3 | 环境 | 系统开关 | PowerShell 执行策略 RemoteSigned、长路径、开发者模式、显示文件扩展名 |
| 4 | 电源 | 插电时永不睡眠、不休眠、不关硬盘 | 屏幕 10 分钟关闭；只改接通电源方案 |
| 5 | 系统 | 时区设为 UTC+8（吉隆坡/新加坡）+ 同步时间 | `Singapore Standard Time` |
| 6 | 手机 | 安装 adb / fastboot + scrcpy，关闭 USB 选择性挂起 | platform-tools 解压至 `C:\Android` 并加系统 PATH |
| 7 | 远程 | 启用 OpenSSH Server | sshd 开机自启，防火墙 22 端口仅局域网 `LocalSubnet` |
| 8 | Linux | 安装 WSL2 + Ubuntu | 需重启并设置 Linux 用户名密码 |
| 9 | 浏览器 | 安装 Google Chrome + Playwright | 优先 Python 版，否则 Node 版，安装 Chromium |
| 10 | 开发 | Git 基础配置 + 检查 SSH key | `init.defaultBranch=main`、`core.longpaths=true`；不会自动生成密钥 |
| 11 | 目录 | 创建 Agent 工作目录并写环境变量 `AGENT_WORK` | 有 D 盘用 `D:\AgentWork`，否则 `C:\AgentWork` |
| 12 | 迁移 | 导出 winget 软件清单 `winget-apps.json` | 重装/换机后配合第 13 项一键还原 |
| 13 | 迁移 | 从 `winget-apps.json` 导入安装 | 无文件时自动跳过 |
| 14 | 安全 | 创建系统还原点 | 仅当系统还原已开启时有效 |

> 新电脑迁移建议：先在旧电脑执行第 12 项导出 `winget-apps.json`，把本仓库与 json 一起拷到新电脑，再执行 `A` 或按需选号。

---

## 3. Install_Latest_PowerShell.ps1 —— 安装/更新最新 PowerShell 7

- 自动检测本机 `pwsh` 与 GitHub 最新正式版；已最新直接退出。
- 优先 `winget install/upgrade Microsoft.PowerShell`（官方源，静默）。
- winget 不可用或失败时自动回退 GitHub 官方包：**MSI（旧版发布）→ MSIXBUNDLE（7.7+ 主推）→ win-x64 ZIP（解压到 `Program Files\PowerShell\7` 并写入系统 PATH）**。
- 安装后自动校验版本；不改动系统自带的 Windows PowerShell 5.1。

```powershell
# 只检测不安装
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install_Latest_PowerShell.ps1 -Check
# 跳过 winget 直接走官方包
powershell -NoProfile -ExecutionPolicy Bypass -File .\Install_Latest_PowerShell.ps1 -SkipWinget
```

---

## 4. Windows_EnableAutoUpdate.ps1 —— 恢复 Windows 系统自动更新

配合 `Windows_Optimize.ps1` 使用：把关闭的更新策略和版本锁定恢复为系统默认。

- 删除更新阻断策略（`NoAutoUpdate`、`SetDisableUXWUAccess`、`TargetGroupEnabled`、`AU\NoAutoUpdate` 等）与版本锁定（`TargetReleaseVersion*`、`ProductVersion`）。
- 恢复更新相关服务启动类型与计划任务，并触发一次更新扫描。
- 默认解除大版本锁定（Win10 可能重新收到升级 Win11 的推荐）；只想留在当前大版本请加 `-KeepVersionLock`。

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Windows_EnableAutoUpdate.ps1 -KeepVersionLock
powershell -NoProfile -ExecutionPolicy Bypass -File .\Windows_EnableAutoUpdate.ps1 -List   # 只预览
```

---

## 兼容性与注意事项

- 支持 Windows 10（19041+）与 Windows 11；脚本用 PowerShell 5.1 语法编写，系统自带环境即可直接运行。
- 所有 `.ps1` 为 **UTF-8 with BOM**，避免中文在 Windows PowerShell 5.1 下乱码。
- 需要管理员权限的脚本会自动弹 UAC 提权；`-List` / `-Check` 为只读操作，不需要管理员。
- 部分项目（第 2、9 项等安装类）需要联网，并以 winget 源为准；winget 不可用时请先在 Microsoft Store 更新“应用安装程序 (App Installer)”。
- 执行精简脚本后若 `Windows 更新` 设置页变灰，属预期（策略锁定）；需要恢复时运行 `Windows_EnableAutoUpdate` 或在优化脚本里按 `U` 撤销。
- 脚本按“现状”提供，使用前请阅读每项的 `I` 说明，自行判断是否适合当前电脑；建议重要数据先备份。

## 仓库结构（建议只提交以下文件）

```
.
├── README.md
├── .gitignore
├── Windows_Optimize.ps1
├── Windows_Optimize.cmd
├── NewPC_Prepare.ps1
├── NewPC_Prepare.cmd
├── Install_Latest_PowerShell.ps1
├── Install_Latest_PowerShell.cmd
├── Windows_EnableAutoUpdate.ps1
├── Windows_EnableAutoUpdate.cmd
└── LICENSE
```

`.gitignore` 已忽略运行时产物：`备份_*/`、`日志_*.txt`、`winget-apps.json`、`*.log`；个人旧机日志/含本机路径的历史脚本不要提交。

## 许可

本项目基于 [MIT License](./LICENSE) 开源。