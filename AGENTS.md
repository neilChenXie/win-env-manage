# AGENTS.md

## Claude/WorkBuddy 插件

本项目以 Claude/WorkBuddy 插件形态分发；完整流程与字段说明见技能 `claude-plugin-creator` 的 `SKILL.md`。

### 当前取值

| 项 | 取值 |
|---|---|
| 插件名 | `win-env-manage`（与市场登记名一致；仓库无 `package.json`） |
| 当前版本 | `1.0.0` |
| 作者 | `Chen Xie` |
| 卡片文案 | `配置 Windows 开发环境并安全迁移 C 盘大体积文件夹。技能：c-drive-folder-mover、win-dev-env-setup。`（与市场侧登记同一口径） |
| 技能清单 | `c-drive-folder-mover`、`win-dev-env-setup` |
| 图标 | 沿用 `claude-plugin-creator` 模板 `icon.svg`（大熊猫图形，256×256，SVG 无外链、无脚本） |

### 如何更新

1. **判定模式**：`.claude-plugin/plugin.json` 存在且可解析 → 更新；否则按新建补齐清单。
2. **只改涉及的字段**：技能正文 / 新增技能 / 删除或重命名技能 / 插件名 / 作者 / 卡片简介 / 图标；`description` 的技能清单与 `skills/` 第一层一致，市场侧文案同步。
3. **升版本**（精确 SemVer）：改正文、附件或文案 → 修订号；新增技能 → 次版本号；删技能、改插件名或作者 → 主版本号。
4. **自检**（仓库根执行）：

   ```powershell
   python -c "import json;d=json.load(open('.claude-plugin/plugin.json',encoding='utf-8'));assert all(k in d for k in ('name','version','description','author')),d;assert 'license' not in d,'不要声明 license';assert d['version'].replace('.','').isdigit(),d['version'];print('plugin.json OK',d['name'],d['version'])"
   ```

   要求：输出 `plugin.json OK win-env-manage 1.0.0`；`description` 含技能清单且与 `skills/` 一致；占位值 0 命中。

5. **交付**：报告模式、插件名、版本（改前 → 改后）、作者、技能清单、自检结果；`git add` / `git commit` 由用户执行，不代跑 `git push`；推送后在 Claude/WorkBuddy 刷新索引并重装插件。

### 按场景改字段

| 场景 | 要改的字段 | 版本位 |
|---|---|---|
| 只改技能正文 / 附件 | 无（技能正文不改清单） | 修订号 |
| 新增技能 | `description` 的技能清单补上 `skills/` 新目录名 | 次版本号 |
| 删除或重命名技能 | `description` 的技能清单同步增删 | 主版本号 |
| 改插件名 | `name`（须与市场登记名、仓库名一致，先与用户确认） | 主版本号 |
| 改作者 | `author` | 主版本号 |
| 改卡片文案 | `description`（与市场侧登记文案同步） | 修订号 |
| 换图标 | 仓库根 `icon.svg`（单位标志不得冒用，SVG 无外链、无脚本） | 修订号 |

### 版本策略

`version` 必须是精确 SemVer（`1.0.0`，不带 `^` `~` `*`）；市场靠它判断「有新版本」，同一版本不能重复发布。

### 禁止事项

不改 `skills/` 正文；不声明 `license`；不生成或修改 `marketplace.json`；不臆造 `author`；不代跑 `git push`。

## DSH 组合包

本项目以 DSH 组合包（Cordis bundle）形态分发；完整流程与字段说明见技能 `dsh-plugin-creator` 的 `SKILL.md`。

### 当前取值

| 项 | 取值 |
|---|---|
| 包名 / patch `id` / 插件 `name` | `win-env-manage`（三处一致） |
| 提供方名 | `win-env-manage`（唯一真相在 `lib/index.js` 的 `DEFAULT_PROVIDER_NAME`） |
| 当前版本 | `1.0.0` |
| 卡片文案 | 中文「配置 Windows 开发环境并安全迁移 C 盘大体积文件夹。技能：c-drive-folder-mover、win-dev-env-setup。」/ 英文「Set up a Windows development environment and safely migrate large C-drive folders. Skills: c-drive-folder-mover, win-dev-env-setup.」 |
| 技能清单 | `c-drive-folder-mover`、`win-dev-env-setup` |
| 图标 | 沿用 `claude-plugin-creator` 模板 `icon.svg`（大熊猫图形，256×256，SVG 无外链、无脚本，与 `dsh-plugin-creator` 骨架模板 `icon.svg` 一致） |

### 如何更新

1. **判定模式**：`package.json` 含 `dsh.bundle.patch`，且 `cordis.patch.yml`、`lib/index.js` 都在 → 更新；否则按新建补齐骨架。
2. **只改涉及的字段**：技能正文 / 新增技能 / 删除或重命名技能 / 包名 / 提供方名 / 卡片文案 / 图标；包名三处同步，`description` 与 `locale` 的 `meta.description` 逐字相同，`files` 覆盖 `lib/`、`skills/`、`locale/`、`cordis.patch.yml`、`icon.svg`。
3. **升版本**（精确 SemVer）：改正文、附件或文案 → 修订号；新增技能 → 次版本号；删技能、改包名或提供方名 → 主版本号。
4. **自检**（仓库根执行）：

   ```powershell
   node -e "JSON.parse(require('fs').readFileSync('package.json','utf8'));console.log('package.json ok')"
   node -e "JSON.parse(require('fs').readFileSync('locale/zh.json','utf8'));JSON.parse(require('fs').readFileSync('locale/en.json','utf8'));console.log('locale ok')"
   node -e "import('./lib/index.js').then(m=>console.log('plugin:',m.name,'inject:',m.inject))"
   node -e "const fs=require('fs'),r=f=>JSON.parse(fs.readFileSync(f,'utf8'));const d=r('package.json').description;console.log('description 与 locale 一致:',['zh','en'].filter(l=>r('locale/'+l+'.json').meta.description===d).join('/')||'否')"
   npm pack --dry-run
   ```

   要求：第 3 条输出 `plugin: win-env-manage inject: [ 'skills' ]`；第 4 条输出 `zh` 或 `en`；`npm pack` 列表含 `skills/`、`lib/index.js`、`locale/*.json`、`cordis.patch.yml`、`icon.svg`；占位值 0 命中。

5. **交付**：报告模式、包名、版本（改前 → 改后）、提供方名、技能清单、自检结果；`git add` / `git commit` 由用户执行，不代跑 `git push`；推送后在 DSH 刷新索引并重装组合包。

### 禁止事项

不改 `skills/` 正文；不加第三方依赖；不生成 `marketplace.json`；不把版本写成 `^` / `~` / `*`。