# Windows 10 / 11 一键精简优化（通用版 v2.1）

适用于任意 Windows 10 / Windows 11 电脑的通用精简与优化脚本，不包含任何个人路径、用户名、机器名、账号或历史记录。单文件自动识别系统版本，Win11 专属项在 Win10 上自动跳过。含 14 项常规优化 + 7 项进阶优化（默认不随 `A` 执行）。

## 文件

| 文件 | 用途 |
|---|---|
| `Windows_Optimize.cmd` | 双击启动（自动请求管理员权限） |
| `Windows_Optimize.ps1` | 主脚本，所有优化项与撤销逻辑都在这里 |

## 用法

1. 双击 `Windows_Optimize.cmd`，弹出用户账户控制时点“是”。
2. 菜单里可选：
   - `A` 执行常规项（1–14）
   - `E` 执行进阶项（15–21，更激进但可撤销）
   - 输入编号（如 `1,3,5-8`、`15,16`）只执行其中几项
   - `I` 查看每一项的详细中文作用解释
   - `U` 用最近一次备份一键撤销
   - `Q` 退出
3. 执行前会把即将改动的注册表原值、服务启动类型、计划任务状态备份到脚本同目录的 `备份_日期时间\backup.json`，日志写入 `日志_日期时间.txt`。要撤销时在菜单按 `U`，或运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Windows_Optimize.ps1 -Undo
```

4. 只想看清单和说明、不改任何东西：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Windows_Optimize.ps1 -List
```

## 常规项清单（1–14）

| # | 分类 | 项目 | 作用 / 代价 |
|---|---|---|---|
| 1 | 应用 | 卸载预装商店应用并移除系统预置包 | 按系统自动选清单（Win10 16 个 / Win11 28 个）；释放磁盘、减少后台 UWP 与推荐弹窗；移除预置包防更新后重装。保留 Store、照片、画图、记事本、计算器、终端、截图、相机、时钟、录音机、安全中心。可从 Store 重装 |
| 2 | 推广 | 关闭系统推荐、建议与自动安装推广应用 | 关内容分发管理器建议应用、开始菜单推荐、静默装应用；Win11 另关“为你推荐”与账户通知 |
| 3 | 推广 | 关闭 Win11 小组件新闻资讯、任务栏小组件与聊天图标（仅 Win11） | 减少小组件联网和内存占用；Win10 自动跳过 |
| 4 | 隐私 | 关闭 Win11 Copilot 与 Recall（仅 Win11） | 关闭 Copilot 与 AI 截图记忆；Win10 自动跳过 |
| 5 | 服务 | 禁用后台常驻服务 | SysMain、WSearch（搜索索引会变慢）、DiagTrack、TrkWks；Win11 另含 dmwappushservice；以及 uhssvc、UevAgentService、AppVClient、RemoteRegistry、RemoteAccess、ssh-agent（用 SSH 密钥的请跳过本项）、GoogleUpdater*（存在才禁用） |
| 6 | 任务 | 禁用遥测/兼容性/更新提醒/诊断/安装唤醒等计划任务 | 删掉后台定时唤醒与诊断收集类维护任务，不存在自动跳过 |
| 7 | 任务 | 禁用企业/冷门功能计划任务 | 域加入、脱机文件、自动部署、存储分层、AD RMS、.NET NGEN 等，不存在自动跳过 |
| 8 | Edge | 关闭 Edge 自启动、更新器自启，禁用 Edge 自动更新与后台助手任务 | 开机不再自弹 Edge；Edge 改为手动在“关于 Microsoft Edge”里更新 |
| 9 | 更新 | 锁定功能更新大版本 | Win10 固定 22H2（防推 Win11）；Win11 固定当前大版本（如 24H2），防推下一个大版本；Defender 病毒库不受影响 |
| 10 | 更新 | 关闭自动检测/安装更新并锁定更新设置界面 | 写入 NoAutoUpdate 等注册表策略；不停用 Windows Update 服务本身；Win11 上部分旧策略可能被忽略，防大版本靠第 9 项 |
| 11 | 隐私 | 遥测限制最低档 + 关闭传递优化 P2P | 减少遥测上报，更新不再 P2P 上传带宽 |
| 12 | 搜索 | 关闭搜索云内容、搜索历史、Bing 网页搜索、联想、Cortana、后台应用常驻 | 任务栏搜索只查本地；代价是搜不到网页结果 |
| 13 | 性能 | 关闭 GameDVR 录屏与自动游戏模式 | 减少后台录制开销 |
| 14 | 隐私 | 关闭广告 ID、资源管理器推广通知、个性化体验与反馈邀请 | 少广告、少隐私上报 |

## 进阶项清单（15–21，默认不随 A 执行，菜单按 E 或输入编号）

| # | 分类 | 项目 | 作用 / 代价 |
|---|---|---|---|
| 15 | 进阶·还原 | 关闭系统还原并禁用卷影复制服务（VSS） | 省还原点空间与后台快照写入；已有还原点不自动删（可在系统保护里手动删）；代价：不能再用系统还原回滚；撤销需重启 |
| 16 | 进阶·磁盘 | 关闭休眠，删除 hiberfil.sys | 释放约物理内存 40%–80% 的磁盘（16GB 约 6GB）；失去休眠与快速启动（SSD 开机速度基本不受影响）；撤销会重新创建 |
| 17 | 进阶·游戏 | 禁用 Xbox 系列后台服务 | 禁用 XblAuthManager、XblGameSave、XboxGipSvc、XboxNetApiSvc；不玩 Xbox/Game Pass 时可选；代价：Xbox 登录/手柄/微软商店游戏联机可能异常 |
| 18 | 进阶·应用 | 卸载 OneDrive | 结束进程并调用 OneDriveSetup.exe /uninstall；不删个人文件；云同步会停止；撤销需到官网重装 OneDrive |
| 19 | 进阶·界面 | 关闭“资讯和兴趣”任务栏源、锁屏与通知中心 | 少新闻流和弹窗；看不到通知汇总；注销/重启资源管理器后生效 |
| 20 | 进阶·性能 | 视觉效果设为“最佳性能” | 关闭窗口动画、阴影、透明等，界面更直接；观感朴素；注销/重启资源管理器后生效 |
| 21 | 进阶·应用 | 卸载品牌预装推广应用（HP/Lenovo/Dell/华硕） | 按 Appx 包名白名单匹配 HP Support Assistant、myHP、Lenovo Vantage/Companion、Dell SupportAssist、MyASUS/Armoury Crate 等，匹配到才卸载；Win32 热键/驱动程序与 McAfee 等桌面软件不动，需手动卸 |

> 不在“一键”里的高风险/不可逆项：`DISM /StartComponentCleanup /ResetBase`（不可逆，已装更新无法卸载）、禁用 Windows Update 服务、关闭 Defender/防火墙、删页面文件、卸载 Edge/WebView2、删 VCLibs/WindowsAppRuntime 等系统运行库。需要时请单独手动操作。

## 安全边界

- 不停用 Windows Update 服务、Defender、防火墙、驱动或安全软件。
- 所有注册表/服务/计划任务改动均可通过 `U` 撤销；卸载的预装应用可在 Microsoft Store 重新安装。
- Win10 22H2 已结束官方支持，锁定后不会收到新的月度安全补丁（Defender 病毒库定义仍可更新）；Win11 锁定当前大版本后仍可收到当前版本内的安全更新。

## 使用建议

- 迁移或重装系统后，先装好驱动和常用软件，再右键“以管理员身份”运行；执行完建议重启一次。
- 笔记本或需要用文件搜索、SSH 密钥、Teams、Copilot 的机器，请先在清单里跳过对应项（`5` 或 `1`）。
- 跑完后在“设置 → Windows 更新”确认不会自动下载新版本；任务管理器“启动”页可以再检查一遍是否有自己装软件的启动项。