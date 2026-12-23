---
name: c-drive-folder-mover
description: 把 Windows C 盘上占空间的大体积文件夹（Edge/Chrome/微信/WPS/QQ/开发工具缓存等）安全搬到用户指定的其他盘目录，按「robocopy 复制 → 原名改 _bak → mklink 目录链接」三步执行，逐个 APP 验证通过后才清理备份。适用于 C 盘空间告急需要腾地方、需要把某个 APP 的数据目录整体挪到 D/E 盘、或需要回滚一次已完成的迁移等场景；首次运行会先确认落点并写入 config.md。
agent_created: true
---

# C 盘大体积文件夹迁移

## 一、这个 SKILL 解决什么

C 盘满，大头通常在 `%LOCALAPPDATA%`、`%APPDATA%`、`C:\ProgramData` 这些「数据目录」，而不是程序本体。做法不是整体搬 AppData（会炸），而是**逐个 APP 搬数据目录**，每搬一个就验证一个：

```
robocopy 复制到目标盘  →  原目录改名 <原名>_bak  →  在原位置建目录链接指向目标盘
        ↑ 校验文件数/字节数              ↑ 回退点                ↑ APP 仍以为数据在原位
```

不起作用的三件事先说清楚：

- **不用剪切/移动**：跨盘 move 是「复制+删除」，中途失败会丢数据，且没有回退点。
- **不整体迁 AppData**：`Local`、`Roaming` 根目录被系统与大量软件共用，整体迁移必挂。
- **不靠重装软件搬家**：重装丢配置，成本更高。

链接固定用 Junction：`mklink /J` 免提权、本机磁盘可用，绝大多数 APP 感知不到差别。不用 `mklink /D`（符号链接，需要管理员权限且易被 APP 拒绝）。

## 二、铁律

1. **落点先确认**：`config.md` 不存在时，先走第三节的首次运行流程。没经用户点头，不许开始复制。
2. **一次只迁一个目录**：上一个没通过验证（第 4 步），不许开下一个。
3. **只迁数据目录**：系统目录、程序本体、用户主目录一律不迁（清单见第七节）。
4. **校验不过绝不改名**：源与目标文件数或字节数不一致时，停在原地，不要重命名原目录。
5. **`_bak` 只能由用户明确确认后删**：不许自动删、不许「顺手清理」、不许批量删多个 `_bak`。
6. **`/COPYALL` 需要提权**：非管理员执行 robocopy 会直接退 16 且一个文件都不复制。用 `-Elevate`，UAC 弹窗时必须选「同一个账号」而不是「其他用户」。
7. **动手前把计划摊开**：把源路径、目标路径、容量、目标盘剩余空间、将执行的命令原样贴给用户。
8. **目录链接不能用资源管理器删**：在 Explorer 里删除 Junction 会把**目标盘的真实数据一起删掉**。移除链接只能用 `[System.IO.Directory]::Delete($link)`。

## 三、首次运行：确认落点，生成 config.md

配置文件固定在**本 SKILL 目录**下，与 `SKILL.md` 同级：`<SKILL_DIR>/config.md`。

1. 读 `<SKILL_DIR>/config.md`。
2. 存在 → 把「落点 + 已迁移清单」摆给用户，问一句是否沿用，然后进入第五节。
3. 不存在 → 读 `config.example.md`，**只用一个问题确认落点**，不要自己猜：**统一放到哪个盘的哪个目录**（先跑一次磁盘剩余空间，把非 C 盘、空间足够的盘作为候选，默认建议 `<盘符>:\C_AppData`）。
4. 其余三项是固定值，**直接按模板写死，不询问、不提供选项**：
   - 目录命名风格：`扁平前缀`（如 `local_microsoft_edge`）
   - 默认链接类型：`Junction`
   - `_bak` 保留策略：`验证通过即删`
5. 按模板写入 `config.md`，回读「落点一句话」给用户确认，再开始第一次迁移。
6. 落点在 OneDrive / 坚果云等同步目录下时要劝阻：同步客户端会反复扫盘、锁文件。

`config.md` 除落点外，还承载**全部状态类信息**，共四块：落点配置、APP 迁移状态表、迁移记录台账、备注与偏好。**`SKILL.md` 不再记录任何状态**：迁完一个就在状态表里改状态、在迁移记录里追加一行；回滚同样登记，不要改历史记录。APP 的当前状态（`未迁移` / `已迁移 → <目标路径>` / `不适用`）一律以 `config.md` 为准。

## 四、APP 目录清单（持续维护）

路径统一写成环境变量宏，避免把用户名写死。**关联进程**填 exe 名（不带 `.exe`），供 `check-locks.ps1` 的 `-ProcessName` 直接使用。

本表只存「APP 与路径」的静态信息，**不记录状态**；每个 APP 当前是 `未迁移` / `已迁移 → <目标路径>` / `不适用`，记录在 `config.md` 第 2 节「APP 迁移状态」表。

| APP | C 盘路径 | 关联进程 | 说明 |
| --- | --- | --- | --- |
| Edge | `%LOCALAPPDATA%\Microsoft\Edge` | `msedge`, `msedgewebview2` | 含 User Data、缓存；本体在 Program Files，不用迁 |
| Chrome | `%LOCALAPPDATA%\Google\Chrome` | `chrome` | 同上 |
| Chrome 更新包 | `%LOCALAPPDATA%\Google\Update` | `GoogleUpdate` | 几百 MB 级别，可最后再管 |
| 微信 4.x | `%USERPROFILE%\Documents\xwechat_files` | `Weixin` | 优先用「设置 → 文件管理」改路径，比链接安全 |
| 微信 3.x | `%LOCALAPPDATA%\WeChat`、`%APPDATA%\Tencent\WeChat` | `WeChat` | 以实际存在为准，只迁存在且大的那个 |
| 企业微信 | `%APPDATA%\Tencent\WXWork` | `WXWork` | 大头是 `Cache`、`Emotion` 子目录 |
| QQ（NT） | `%APPDATA%\Tencent\QQ` | `QQ` | 收发文件也可能在 `%USERPROFILE%\Documents\Tencent Files` |
| 钉钉 | `%APPDATA%\DingTalk` | `DingTalk` | 含本地缓存与日志 |
| 飞书 | `%LOCALAPPDATA%\Feishu` | `Feishu` | |
| WPS | `%APPDATA%\kingsoft` | `wps`, `ksolaunch`, `wpscloudsvr` | 含备份中心与云缓存 |
| VS Code | `%APPDATA%\Code`、`%USERPROFILE%\.vscode\extensions` | `Code` | 扩展目录可用 `--extensions-dir` 启动参数指定，优先改参数 |
| JetBrains 全家桶 | `%LOCALAPPDATA%\JetBrains` | `idea64`, `pycharm64`, `webstorm64` | 索引与缓存，可整体迁 |
| npm 缓存 | `%LOCALAPPDATA%\npm-cache` | `node` | 更推荐 `npm config set cache` |
| pip 缓存 | `%LOCALAPPDATA%\pip\Cache` | — | 更推荐设置 `PIP_CACHE_DIR` |
| Android SDK | `%LOCALAPPDATA%\Android\Sdk` | `studio64`, `adb` | |
| AVD 镜像 | `%USERPROFILE%\.android\avd` | `qemu-system-x86_64` | 也可用 `ANDROID_AVD_HOME` |
| NVIDIA 着色器缓存 | `%LOCALAPPDATA%\NVIDIA\DXCache`、`GLCache` | `nvcontainer` | 直接删即可，游戏时自动重建 |
| Adobe 媒体缓存 | `%LOCALAPPDATA%\Adobe\Common\Media Cache Files` | `Adobe Premiere Pro` | 软件首选项里能直接改位置 |
| 剪映 | `%LOCALAPPDATA%\JianyingPro` | `JianyingPro` | 草稿工程也在里面，迁前确认没在导出 |
| 豆包 | `%LOCALAPPDATA%\Doubao` | `Doubao` | 含 User Data 缓存与更新包（update.exe）；本体装在 `E:\software\Doubao` |
| 网易云音乐 | `%LOCALAPPDATA%\Netease\CloudMusic` | `cloudmusic` | 缓存可在设置里清 |
| Telegram | `%APPDATA%\Telegram Desktop\tdata` | `Telegram` | |
| 临时目录 | `%LOCALAPPDATA%\Temp` | — | 可直接清空；反复涨大再考虑链接 |
| Docker Desktop | `%LOCALAPPDATA%\Docker\wsl` | `Docker Desktop`, `com.docker.backend` | vhdx 数据盘，用 Settings → Resources 改位置 |
| Teams（新版） | `%LOCALAPPDATA%\Packages\MSTeams_*` | `ms-teams` | UWP 容器目录，链接会出问题 |
| Steam 库 | `C:\Program Files (x86)\Steam\steamapps` | `steam` | 用 Steam「添加库文件夹」 |
| 用户下载/文档 | `%USERPROFILE%\Downloads`、`Documents` | — | 用「属性 → 位置」改，不要用链接 |
| Windows Installer | `C:\Windows\Installer` | `msiexec` | 用 PatchCleaner 之类工具，别手删别链接 |
| 组件存储 WinSxS | `C:\Windows\WinSxS` | — | `DISM /Online /Cleanup-Image /StartComponentCleanup /ResetBase` |
| 更新缓存 | `C:\Windows\SoftwareDistribution\Download` | `wuauserv` | 停服务后清空 |
| 休眠文件 | `C:\hiberfil.sys` | — | `powercfg /h off` |
| 页面文件 | `C:\pagefile.sys` | — | 系统属性 → 高级 → 性能 → 虚拟内存 |
| WSL 发行版 | `%LOCALAPPDATA%\Packages\<发行版>\LocalState\ext4.vhdx` | `wslservice` | `wsl --export` / `wsl --import` 迁移 |

维护规则：

- 本表只增不改语义字段，**不含状态列**：状态一律写 `config.md` 的「APP 迁移状态」表。
- 用户报了新的 C 盘大目录，或用 `scan-large-folders.ps1` 扫出新的大户，**在本表追加一行**，同时在 `config.md` 状态表补一行 `未迁移`，不要覆盖已有行。
- 迁完只需把 `config.md` 状态表对应行改成 `已迁移 → <目标路径>`；回滚后改回 `未迁移` 并注明原因。本表不动。
- 状态列只认这三种：`未迁移`、`已迁移 → <目标路径>`、`不适用`（附说明）。
- 本表与 `config.md` 状态表的 APP 应一一对应：清单有而状态表没有的，补一行 `未迁移`；状态表有而清单没有的，把路径与进程补进本表。

## 五、迁移单个目录（标准流程）

记 `<SKILL_DIR>` 为本技能目录的绝对路径（Skill 加载时给出的 base directory），所有脚本都在其 `scripts/` 下。

### 第 1 步：确认关掉 APP 和相关进程

```powershell
& "<SKILL_DIR>\scripts\check-locks.ps1" -Path "$env:LOCALAPPDATA\Microsoft\Edge" -ProcessName msedge,msedgewebview2
```

`verdict` 为 `busy` 时，把列出的进程名交给用户，请其**从托盘也彻底退出**，然后重跑本步，直到 `likely-clear`。不要替用户 `Stop-Process -Force`：APP 可能有未保存内容，强杀会导致数据损坏或配置丢失。

查不到占用但改名仍然失败，说明有隐藏句柄，让用户重启电脑后重试。

### 第 2 步：出计划给用户确认

```powershell
& "<SKILL_DIR>\scripts\move-folder.ps1" -Source "$env:LOCALAPPDATA\Microsoft\Edge" -TargetRoot "E:\C_AppData" -DryRun
```

把返回 JSON 里的 `source`、`target`、`bakPath`、`sourceSizeGB`、`freeGB` 以及将执行的三条命令摊给用户，等明确的「开始」。容量大于 5 GB 时补一句预计耗时。

> 下文示例里的 `E:\C_AppData` 只是一处占位，实际必须换成 `config.md` 里记录的落点。

### 第 3 步：执行复制 + 改名 + 建链接

```powershell
& "<SKILL_DIR>\scripts\move-folder.ps1" -Source "$env:LOCALAPPDATA\Microsoft\Edge" -TargetRoot "E:\C_AppData" -Elevate
```

- 会弹 UAC，请用户点「是」（同一账号）。
- 脚本按 `robocopy /E /COPYALL /R:3 /W:5 /MT:8` 复制 → 比对文件数与字节数 → 原目录改名 `Edge_bak` → 建 Junction → 通过链接再数一遍文件，最后返回一行 JSON。
- `stage=done` 且 `ok=true` 才算成功；`stage=verify` 说明没复制全，原目录**还没**改名，可直接重跑 `-Resume` 续传。
- 其他 `stage` 按第八节处理，不要继续往下走。

### 第 4 步：打开 APP，让用户确认

请用户自己打开 APP，按类型给检查点：

| APP 类型 | 要确认的事 |
| --- | --- |
| 浏览器 | 还是登录状态、书签/扩展在、历史记录在、能正常上网 |
| 微信/QQ/企微 | 聊天记录在、能收发消息、图片能打开 |
| 办公软件（WPS/Office） | 最近文档列表在、能打开本地文件、云同步正常 |
| 开发工具 | 能启动、插件在、项目能打开、不报缓存损坏 |
| 游戏/剪辑 | 能进主界面、素材/工程能打开 |

同时确认这几件事没有发生：APP 报错要求重新登录/重新初始化、数据变空、启动变慢到不可用。

**用户没明确说「正常」，就不要进入第 5 步。** 用户说有问题，走第六节回滚。

### 第 5 步：用户确认后再删 `_bak`

先试运行看容量，再删：

```powershell
& "<SKILL_DIR>\scripts\remove-bak.ps1" -Source "$env:LOCALAPPDATA\Microsoft\Edge" -Confirm "C:\Users\<用户名>\AppData\Local\Microsoft\Edge_bak" -DryRun
& "<SKILL_DIR>\scripts\remove-bak.ps1" -Source "$env:LOCALAPPDATA\Microsoft\Edge" -Confirm "C:\Users\<用户名>\AppData\Local\Microsoft\Edge_bak"
```

`-Confirm` 必须原样传 `_bak` 的完整路径（这是防误删的手动闸门，不要用变量拼。脚本另外还会校验：源路径现在必须是链接、`_bak` 必须真实存在且本身不是链接）。

`_bak` 策略固定为「验证通过即删」，不再询问用户是否保留天数；但删除前仍必须拿到用户明确的「删」字确认（铁律 5），不要主动反复催。

### 第 6 步：记账（只写 `config.md`）

状态与台账全部落到 `config.md`，`SKILL.md` 里的清单不改状态：

1. `config.md` 第 2 节「APP 迁移状态」表里该 APP 的状态改成 `已迁移 → <目标路径>`。
2. `config.md` 第 3 节「迁移记录」追加一行。
3. 该 APP 若在第四节清单里还没有，先在清单补一行（路径 + 关联进程），再在状态表补对应行。

## 六、回滚

适用：APP 打开异常、数据没认出、需要恢复到迁移前。

```powershell
# 1. 先彻底关掉 APP（回到第 1 步的 check-locks）

# 2. 删链接：只删链接，目标盘数据不受影响
[System.IO.Directory]::Delete("C:\Users\<用户名>\AppData\Local\Microsoft\Edge")

# 3. 改回原名
Rename-Item "C:\Users\<用户名>\AppData\Local\Microsoft\Edge_bak" "Edge"

# 4. 目标盘那份留着观察，确认稳定后再删
```

两点注意：

- 如果 APP 在目标盘已经写了新数据（比如迁移后用了两天），目标盘那份可能比 `_bak` 新。回滚前比对修改时间，必要时先把目标盘的新数据覆盖回 `_bak` 再改名。
- **绝对不要**在资源管理器里删除那个带箭头/快捷方式图标的目录，会连目标盘数据一起删。

回滚完成后同样记账，只写 `config.md`：第 2 节状态表改回 `未迁移` 并注明原因，第 3 节迁移记录追加一行回滚记录。

## 七、不该用本方法迁移的目录

| 对象 | 原因 | 正确做法 |
| --- | --- | --- |
| `C:\Windows`、`WinSxS`、`System32` | 系统组件，链接会导致更新/启动失败 | DISM 组件清理 |
| `C:\Program Files` 下的程序本体 | 升级程序会重建目录、校验签名失败 | 卸载重装到其他盘 |
| `%USERPROFILE%`、`AppData`、`AppData\Local`、`Roaming` 根目录 | 被系统与全部软件共用 | 只迁其下的具体子目录 |
| `Desktop`、`Documents`、`Downloads` 等已知文件夹 | 系统有专门机制 | 「属性 → 位置」改盘符 |
| `AppData\Local\Packages\*`（UWP/商店应用） | 容器有虚拟化与 ACL，链接易失效 | 应用自身的存储设置 |
| 正在运行的数据库、虚拟机磁盘 | 句柄独占，复制出来是脏数据 | 停服务/关机后复制，或用软件自带迁移 |
| 目标盘是网络盘/移动硬盘 | 链接指向会随盘符变化失效 | 只能放本机固定磁盘 |

## 八、排错

robocopy 退出码：`0` 无变化、`1` 已复制、`2` 有额外文件、`3` = 1+2 …… `≤7` 都算成功；`≥8` 是失败（`8` 有文件没复制成功、`16` 严重错误/权限不足）。脚本已按此判定。

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| `stage=privilege`，`error` 提到 UAC declined | 用户点了「否」，或点了「其他用户」 | 重新跑 `-Elevate`；先解释清楚为什么要提权 |
| `stage=verify`，源与目标数量不一致 | 复制期间有文件变动，或有文件被锁 | 关干净进程后加 `-Resume` 重跑；原目录还没改名，安全 |
| robocopy 退 16，日志写 `Manage Auditing user right` | 没提权，`/COPYALL` 复制不了审计信息，直接中止 | 加 `-Elevate` 重跑，UAC 选同一账号 |
| 改名失败 / 拒绝访问 | 进程仍占用该目录 | 关进程（含托盘）、必要时重启后重跑 |
| APP 打开后数据是空的 | 链接没建成，APP 在 C 盘新建了空目录 | `(Get-Item $path).LinkTarget` 查指向；必要时回滚 |
| 迁移后 APP 又自动新建了原目录 | 软件升级/重装重建了目录 | 在软件设置里改路径，或接受本次迁移失效 |
| 复制速度只有几 MB/s | 杀软实时扫描 | 临时排除源与目标目录 |
| 目标盘空间在迁移中告急 | 估算漏了硬链接/稀疏文件 | 立即停止，删目标盘半成品，换盘重来 |

## 九、脚本清单

| 脚本 | 作用 | 是否只读 |
| --- | --- | --- |
| `scripts/scan-large-folders.ps1` | 扫 C 盘各大目录的体积，补充第四节表格 | 只读 |
| `scripts/check-locks.ps1` | 列出跑在该目录内、或占用其中文件的进程 | 只读 |
| `scripts/move-folder.ps1` | 复制 → 校验 → 改名 `_bak` → 建链接 → 复验；**不删任何东西** | 写 |
| `scripts/remove-bak.ps1` | 带三重守卫删除 `<原名>_bak` | 写（不可逆） |

脚本输出统一为一行 JSON，字段 `ok` / `stage` / `error` 是判断依据；正文里的中文解释由你转述给用户，不要把原始 JSON 直接甩给用户看。

## 十、典型对话示例

用户：「C 盘又红了，帮我清一下。」

正确节奏：先用 `scan-large-folders.ps1` 扫出前几名 → 挑 1 个最大的、且有明确 APP 归属的目录 → 报「Chrome 占 6.3 GB，可以搬到 E:\C_AppData，需要先关掉 Chrome，约 2 分钟」→ 等确认 → 走第五节 → 迁完请用户开 Chrome 试 → 用户说正常 → 问是否现在删 `_bak`。

错误节奏：一次列 10 个目录问「要迁哪些」然后批量执行；未经确认就删 `_bak`；跳过 dry run 直接跑。
