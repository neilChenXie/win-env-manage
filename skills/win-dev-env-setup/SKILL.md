---
name: win-dev-env-setup
description: 配置 Windows 电脑的基本开发环境，适用于新电脑初始化或补齐 Python/Node.js/Git/SSH 及多个 Agent 的 skills 与全局规则配置
---

按以下步骤，配置 Windows 电脑的基本开发环境。

## 第一步：向用户确认全局信息

读取**本 skill 目录**下的 `config.md`，如果 `config.md`不存在，或缺少以下信息，逐个提供输入框给用户，让用户输入必要的信息：
- 英文用户名
- 常用邮箱
- 软件的安装位置
- 缓存文件位置：让用户填写时，给说明“后续运行过程中，产生的缓存文件存放到哪里？避免都默认放到 C 盘，挤满 C 盘空间”

将以上信息存入**本 skill 目录**下的 `config.md`中，用于替换后续命令中的占位符。软件的安装位置和缓存文件位置记录为绝对路径，并统一去掉末尾的 `/` 或 `\`（如果填写的是盘符根目录如 `D:\`，保留根目录斜杠）。`config.md` 按以下字段逐行记录：

```
- 英文用户名：xxx
- 常用邮箱：xxx
- 软件的安装位置：D:\software
- 缓存文件位置：D:\cache
```

## 第二步：安装及配置必要软件

**原则**：
- 先检查电脑是否已经安装相关软件，如果没有安装相关软件，才重新安装。
- 如果已安装的版本太老（即官方已停止支持），跟用户确认是否更新版本后，决定是否安装新版本。
- 如果电脑已有软件，但路径不是 `config.md` 配置的安装位置，跟用户说明已安装位置即可，不再重复安装；后续步骤改用实际检测到的路径，不要继续套用配置的安装位置，必要时把实际路径补记到 `config.md`。
- 安装过程中，尽量使用国内的源，速度快很多（pip 配置 `index-url`，npm 配置 `registry`，安装包优先从国内镜像下载）。

**PATH 配置建议**：只改用户级 PATH。不要用 `setx PATH ...` 拼接 `%PATH%`（有长度截断、用户/系统变量混写等问题）；先用 `[Environment]::GetEnvironmentVariable('Path','User')` 读取已有用户级 PATH，去重追加新目录后，再用 `[Environment]::SetEnvironmentVariable('Path', $newPath, 'User')` 写回。修改后当前终端不会自动生效，需要刷新当前进程的环境变量或重新打开终端再验证。

### Python

选择当前稳定版，按照 `「软件的安装位置」\python` 安装，并配置 PATH 环境变量。

**注意**：Windows Store 的 python 占位程序会造成误判：执行 `where.exe python` 时可能找到 `%LOCALAPPDATA%\Microsoft\WindowsApps\python.exe`，导致误判为“已安装”或验证错误。要先禁用“应用执行别名”，或者检查 `where.exe python` 的实际路径是否指向配置的安装位置。

通过以下命令设置 pip 缓存目录和国内源（也可替换为其他常用国内源），并用 `pip config list` 验证是否生效：

```powershell
pip config set global.cache-dir "「缓存文件位置」\pip-cache"
pip config set global.index-url https://pypi.tuna.tsinghua.edu.cn/simple
```

最后通过 PowerShell 或 cmd 运行 `where.exe python` 和 `python --version`，确认 `where.exe python` 的结果指向配置的安装位置。


### Nodejs

选择目前最新 LTS 版本，按照 `「软件的安装位置」\nodejs` 安装 Node.js，并配置 PATH 环境变量。

（需管理员运行 PowerShell）在 PowerShell 中设置安全策略，并去除下载文件上的“下载”标记

```powershell
# 设置安全策略
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine
# 查看powershell的安全策略
Get-ExecutionPolicy -List
# 去掉下载文件上的"下载"标记
Get-ChildItem '「软件的安装位置」\nodejs' -Recurse -Filter *.ps1 | Unblock-File
```

通过 PowerShell 或 cmd 运行 `where.exe node`、`node -v`、`where.exe npm` 和 `npm -v`，验证成功安装到指定位置。

在 `%USERPROFILE%` 下创建 `.npmrc` 文件，并写入以下信息：

```
prefix=「软件的安装位置」\npm-software
cache=「缓存文件位置」\npm-cache
registry=https://registry.npmmirror.com
```

并通过 `npm config get prefix`、`npm config get cache`、`npm config get registry` 验证是否生效（分别应指向 `npm-software`、`npm-cache` 和 `https://registry.npmmirror.com/`）。

将 `「软件的安装位置」\npm-software` 按上面的 PATH 配置建议加入用户级 PATH 变量中

### Git

选择目前最新且稳定的版本，按照 `「软件的安装位置」\git` 安装 Git，并配置 PATH 环境变量。最后通过 PowerShell 或 cmd 运行 `where.exe git` 和 `git --version`，验证成功安装到指定位置。

必要设置：

```powershell
git config --global init.defaultBranch main
git config --global user.name "「英文用户名」"
git config --global user.email "「常用邮箱」"
```

### SSH

前提是完成安装 Git。利用 Git 自带的 bash 运行以下命令生成 ssh key（可在 PowerShell 中通过 `& "「软件的安装位置」\git\bin\bash.exe" -lc 'ssh-keygen -t ed25519 -C "「常用邮箱」"'` 调用，或直接打开 Git Bash 执行）。

```bash
ssh-keygen -t ed25519 -C "「常用邮箱」"
```

默认保存路径直接回车即可；已有 key 时不要覆盖；生成后的公钥位置为 `%USERPROFILE%\.ssh\id_ed25519.pub`。

## 第三步：安装SKILL

将 skills 都安装到 `%USERPROFILE%\.agents\skills` 下（安装命令中的 `-g` 即表示用户级安装）。后续通过链接将 skills 目录链接到各个 Agent 的配置目录下。命令中的 `-a codex` 表示同时关联 Codex，若本机使用其他 Agent，可按实际 Agent 名称替换，或统一在第四步通过目录链接处理。

### mattpocock skills

通过以下命令安装指定 SKILL（对下面列表中的每个技能分别执行一次，替换 `「skill-name」`）：

```powershell
npx skills@latest add mattpocock/skills --skill="「skill-name」" -g -a codex -y
```

要安装的技能 list：

- ask-matt
- setup-matt-pocock-skills
- grilling
- grill-me
- grill-with-doc
- to-spec
- to-tickets
- implement-spec
- tdd
- code-review
- codebase-design
- handoff
- retro
- writing-for-agents


### superpowers

```powershell
# 1. 先看仓库里有哪些可装技能（只读，不安装）
npx skills@latest add obra/superpowers --list

# 2. 全局安装全部技能（-g 装到用户级，-y 跳过确认）
npx skills@latest add obra/superpowers -g -a codex --skill '*' -y

```

## 第四步：将 SKILL 链接到各个 Agent

扫描`%USERPROFILE%\`下有哪些 Agent 的配置目录，来确认本机安装了哪些Agent:
- trae: `%USERPROFILE%\.trae-cn\`
- codebuddy(IDE或VS Code 插件)：`%USERPROFILE%\.codebuddy\`
- Workbuddy：`%USERPROFILE%\.workbuddy\`
- DeepSeek Harness： `%USERPROFILE%\.dsh\`
- 豆包： `%USERPROFILE%\Doubao\`

将 `%USERPROFILE%\.agents\skills` 通过 PowerShell 的 `New-Item -ItemType Junction` 链接到已安装智能体的配置文件目录下的 `skills`，比如：

```powershell
New-Item -ItemType Junction -Path "$env:USERPROFILE\.codebuddy\skills" -Target "$env:USERPROFILE\.agents\skills"
```

创建链接前先确认 `.agents\skills` 目标目录存在、目标 Agent 目录也已存在；如果其 `skills` 目录已存在，先确认是否需要备份/合并或跳过，不要直接覆盖。创建后可直接进入链接目录确认是否可用（若当前 PowerShell 版本的 `New-Item -ItemType Junction -Target` 不可用，可改用 `cmd /c mklink /J "链接路径" "目标路径"`）。

## 第五步：初始化配置到各个 Agents

写入前如目标文件已存在，先备份原文件或与用户确认是覆盖还是合并。

**追加本机路径信息**：软件的安装位置和缓存文件位置每台电脑都不同，属于变量，因此不写死在 `assets/AGENTS.example.md` 中。向各个 Agent 写入全局设置时，先复制 `assets/AGENTS.example.md` 的内容，再从**本 skill 目录**下的 `config.md` 读取「软件的安装位置」和「缓存文件位置」，在正文末尾追加以下「本机路径配置」段落（将占位符替换为 `config.md` 中记录的实际绝对路径）：

```markdown
## 本机路径配置

- 软件的安装位置：「软件的安装位置」
- 缓存文件位置：「缓存文件位置」
```

### Trae（国内版）

#### 全局规则AGENTS.md

存储位置 `%USERPROFILE%\.trae-cn\user_rules\AGENTS.md`

文件格式：直接存储 markdown 正文，没有 yaml 头

内容：复制本 skill 目录下的 `assets/AGENTS.example.md` 中的内容，并在末尾追加上述从 `config.md` 取值生成的「本机路径配置」段落。

### Codebuddy(IDE 或VS Code 插件)：

#### 全局规则AGENTS.md

存储位置：`%USERPROFILE%\.codebuddy\rules\AGENTS.md`

文件格式：规定了 yaml 头，正文按 markdown 格式存储。注意 `alwaysApply: true` 和 `enabled: true` 才“总是触发”和“启用”。`updatedAt` 运行时动态生成，`description` 写“全局规则”，`provider` 写“「英文用户名」”。

```
---
description: 全局规则
alwaysApply: true
enabled: true
updatedAt: <运行时生成的 ISO 时间>
provider: 「英文用户名」
---
```

内容：yaml 头之后，复制本 skill 目录下的 `assets/AGENTS.example.md` 中的内容，并在末尾追加上述从 `config.md` 取值生成的「本机路径配置」段落。

### Workbuddy

#### 全局规则AGENTS.md

存储位置：`%USERPROFILE%\.workbuddy\app\app-config.json`

注意先备份现有 `app-config.json`（建议先关闭 Workbuddy 再修改），解析现有 JSON 文件，只替换或添加 `customPrompt`，保留其他字段；文件使用 UTF-8（无 BOM）写入，写入后可再解析一次确认 JSON 合法。

内容格式：将 markdown 格式的内容进行JSON 字符串序列化（JSON.stringify）后，加到customPrompt字段的值中。

内容：复制本 skill 目录下的 `assets/AGENTS.example.md` 中的内容，在末尾追加上述从 `config.md` 取值生成的「本机路径配置」段落，将合并后的完整 markdown 内容按上述格式序列化后写入 `customPrompt`。

### DeepSeek Harness

#### AGENTS.md

存储位置： `%USERPROFILE%\.dsh\AGENTS.md`

内容格式：无特殊要求，存储 md 文档内容即可。

内容：复制本 skill 目录下的 `assets/AGENTS.example.md` 中的内容，并在末尾追加上述从 `config.md` 取值生成的「本机路径配置」段落。

### 豆包（工作）

#### 全局规则AGENTS.md

存储位置：没有本地存储，只能走客户端界面：设置 → 工作模式设置 → 个性化 → 工作任务偏好指令。不过，同一个账号设置过，不同设备会同步（即云存储了相关设置）

内容：复制本 skill 目录下的 `assets/AGENTS.example.md` 中的内容，并在末尾追加上述从 `config.md` 取值生成的「本机路径配置」段落，由 Agent 把上述界面路径和待粘贴内容（含追加的本机路径配置）交给用户，等用户确认已完成后结束；该部分无法在本地自动验证。

