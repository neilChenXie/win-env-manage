/**
 * win-env-manage —— 把包内 `skills/<name>/SKILL.md` 变成 DSH skill。
 *
 * 这是 Cordis 插件，只依赖 Node 内置模块：
 *   1. 挂载时向 `ctx.skills` 注册一个技能提供方（provider）；
 *   2. `list()` 扫描包内 skills/ 目录，把每个技能的 frontmatter 解析成目录条目；
 *   3. `get()` 在被模型/用户真正调用时，才读取并返回该技能的完整正文。
 *
 * 技能目录随包一起分发，所以不需要在 `~/.dsh/skills` 或项目里放任何文件；
 * 卸载组合包时整行插件被撤销，技能也随之从目录里消失。
 *
 * @module win-env-manage
 */
import { readdir, readFile } from 'node:fs/promises'
import { join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

/** 插件名（Cordis 用模块的 `name` 标识插件）。 */
export const name = 'win-env-manage'
/** 依赖技能注册表 `ctx.skills`；注册表不在时本插件等待它。 */
export const inject = ['skills']

/** 默认提供方名称，出现在技能摘要的 `provider` 字段里。 */
const DEFAULT_PROVIDER_NAME = 'win-env-manage'
/** 与随包技能同档的 rank（600）：用户自己放的同名技能优先。 */
const BUNDLED_RANK = 600
/** 与 @deepseek-ai/dsh-skill 相同的技能名语法：kebab-case。 */
const SKILL_NAME = /^[a-z0-9]+(?:-[a-z0-9]+)*$/u
const SOURCE = 'bundled'
/** 包内 skills/ 的绝对路径；用 import.meta.url 解析，因此包被装到哪个目录都对。 */
const DEFAULT_SKILLS_DIR = fileURLToPath(new URL('../skills/', import.meta.url))

/**
 * 挂载技能提供方。
 * @param ctx Cordis 上下文。
 * @param config 可选配置：`providerName`、`skillsDir`（绝对路径）。
 */
export function apply(ctx, config = {}) {
  const providerName = config.providerName ?? DEFAULT_PROVIDER_NAME
  const skillsDir = config.skillsDir === undefined ? DEFAULT_SKILLS_DIR : resolve(config.skillsDir)
  ctx.skills.registerProvider((control) => createProvider(ctx, control, providerName, skillsDir))
}

/**
 * 构造提供方对象。
 * @param ctx Cordis 上下文（只用到 logger）。
 * @param control 注册表给出的控制句柄：`signal` 用于取消，`invalidate()` 用于让缓存失效。
 * @param providerName 提供方名。
 * @param skillsDir 技能根目录。
 */
function createProvider(ctx, control, providerName, skillsDir) {
  return {
    name: providerName,

    /**
     * 扫描技能根目录，返回目录条目（不读正文）。
     * @returns 候选技能数组；根目录不存在时返回空数组而不是报错。
     */
    async list(options) {
      throwIfAborted(options?.signal)
      const entries = await readSkillDirectories(ctx, skillsDir)
      const candidates = []
      for (const entry of entries) {
        throwIfAborted(options?.signal)
        const instructionPath = join(entry.path, 'SKILL.md')
        let text
        try {
          text = await readFile(instructionPath, 'utf8')
        } catch (error) {
          ctx.logger?.warn?.(`skill ${instructionPath} ignored: ${errorMessage(error)}`)
          continue
        }
        const parsed = parseSkillFile(text)
        if (parsed.problem !== undefined) {
          ctx.logger?.warn?.(`skill ${instructionPath} ignored: ${parsed.problem}`)
          continue
        }
        candidates.push({
          name: parsed.name,
          description: parsed.description,
          ...(parsed.whenToUse === undefined ? {} : { whenToUse: parsed.whenToUse }),
          invocation: parsed.invocation,
          provider: providerName,
          source: SOURCE,
          rank: BUNDLED_RANK,
          locator: { path: instructionPath, directory: entry.path },
          resourceBase: { kind: 'directory', path: entry.path },
          path: instructionPath,
        })
      }
      return candidates
    },

    /**
     * 读取某个技能的完整正文；每次调用都重新读盘，因此改文件立刻生效。
     * @param candidate list() 返回并被注册表选中的条目。
     */
    async get(candidate, options) {
      throwIfAborted(options?.signal)
      const locator = candidate.locator
      if (locator === undefined) return undefined
      let text
      try {
        text = await readFile(locator.path, 'utf8')
      } catch {
        return undefined
      }
      const parsed = parseSkillFile(text)
      // 发现与加载之间名字变了：返回 undefined，让注册表刷新目录。
      if (parsed.problem !== undefined || parsed.name !== candidate.name) return undefined
      return {
        name: parsed.name,
        description: parsed.description,
        ...(parsed.whenToUse === undefined ? {} : { whenToUse: parsed.whenToUse }),
        invocation: parsed.invocation,
        source: SOURCE,
        provider: providerName,
        resourceBase: { kind: 'directory', path: locator.directory },
        path: locator.path,
        content: parsed.content,
      }
    },

    /** 注册表要求提供方自己负责失效；本包的技能随包固定，因此无需监视文件。 */
    invalidate: () => control.invalidate(),
  }
}

/**
 * 列出技能根目录下的直接子目录（不递归，与 dsh-skill-filesystem 的深度一致）。
 * @returns `[{ name, path }]`，按名字排序。
 */
async function readSkillDirectories(ctx, skillsDir) {
  let entries
  try {
    entries = await readdir(skillsDir, { withFileTypes: true })
  } catch (error) {
    if (error?.code === 'ENOENT' || error?.code === 'ENOTDIR') {
      ctx.logger?.warn?.(`skill root ${skillsDir} does not exist`)
      return []
    }
    throw error
  }
  return entries
    .filter((entry) => entry.isDirectory() || entry.isSymbolicLink())
    .map((entry) => ({ name: entry.name, path: join(skillsDir, entry.name) }))
    .sort((left, right) => (left.name < right.name ? -1 : left.name > right.name ? 1 : 0))
}

/**
 * 解析 SKILL.md：YAML frontmatter + 正文。
 * 只实现技能需要的子集（平坦 `key: value`、`|`/`>` 块标量），因此零依赖。
 * @param text 文件全文。
 * @returns 解析结果；`problem` 非空表示该技能应被跳过。
 */
function parseSkillFile(text) {
  const normalized = text.replace(/^\uFEFF/u, '')
  const match = /^---\r?\n([\s\S]*?)\r?\n---[ \t]*(?:\r?\n|$)/u.exec(normalized)
  if (match === null) return { problem: 'frontmatter requires name and description' }
  const data = parseFrontmatter(match[1])
  const content = normalized.slice(match[0].length)

  const skillName = data.get('name')
  const description = data.get('description')
  if (skillName === undefined || skillName === '') return { problem: 'frontmatter requires name and description' }
  if (!SKILL_NAME.test(skillName)) return { problem: `invalid skill name "${skillName}"` }
  if (description === undefined || description.trim() === '') {
    return { problem: 'frontmatter requires name and description' }
  }

  const modelInvocable = readBoolean(data.get('disable-model-invocation'), false) === false
  const userInvocable = readBoolean(data.get('user-invocable'), true) !== false
  const whenToUse = data.get('whenToUse') ?? data.get('when-to-use')

  return {
    name: skillName,
    description: description.trim(),
    ...(whenToUse === undefined || whenToUse.trim() === '' ? {} : { whenToUse: whenToUse.trim() }),
    invocation: { modelInvocable, userInvocable },
    content,
  }
}

/**
 * 极简 frontmatter 解析：顶层 `key: value`，值支持引号、`|`、`>` 块标量。
 * 其余缩进行（嵌套对象、列表）直接忽略——技能 frontmatter 用不到它们。
 * @param block frontmatter 内部文本。
 */
function parseFrontmatter(block) {
  const data = new Map()
  const lines = block.split(/\r?\n/u)
  for (let index = 0; index < lines.length; index += 1) {
    const line = lines[index]
    if (line.trim() === '' || line.trimStart().startsWith('#')) continue
    const pair = /^([A-Za-z0-9_.-]+)\s*:\s*(.*)$/u.exec(line)
    if (pair === null) continue
    const key = pair[1]
    let value = pair[2].trim()
    if (value === '|' || value === '>' || value === '|-' || value === '>-') {
      const folded = value.startsWith('>')
      const parts = []
      while (index + 1 < lines.length && (lines[index + 1].trim() === '' || /^\s/u.test(lines[index + 1]))) {
        index += 1
        parts.push(lines[index].trim())
      }
      data.set(key, folded ? parts.join(' ').trim() : parts.join('\n').trim())
      continue
    }
    data.set(key, unquote(value))
  }
  return data
}

/** 去掉成对的单/双引号。 */
function unquote(value) {
  if (value.length >= 2) {
    const first = value[0]
    const last = value[value.length - 1]
    if ((first === '"' && last === '"') || (first === "'" && last === "'")) return value.slice(1, -1)
  }
  return value
}

/** 按技能约定解析布尔值；缺省值与非法写法分别返回 default 与 default。 */
function readBoolean(value, fallback) {
  if (value === undefined) return fallback
  const text = String(value).trim().toLowerCase()
  if (['true', 'yes', 'on', '1'].includes(text)) return true
  if (['false', 'no', 'off', '0'].includes(text)) return false
  return fallback
}

/** 取消就立刻停止，与注册表的取消语义对齐。 */
function throwIfAborted(signal) {
  if (signal?.aborted === true) throw signal.reason ?? new Error('aborted')
}

/** 把任意异常整理成一行日志。 */
function errorMessage(error) {
  return error instanceof Error ? error.message : String(error)
}