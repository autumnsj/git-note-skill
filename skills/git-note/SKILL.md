---
name: git-note
description: Capture reusable engineering methods, troubleshooting workflows, architecture patterns, and configuration tips into a Git-backed Markdown knowledge base and automatically commit & push. ONLY invoke when the user explicitly asks to save or record notes (e.g., "save to notes", "record in knowledge base", "记到笔记", "沉淀到笔记", "总结归档", "写入知识库"). Do NOT invoke automatically.
---

# Git Note 知识沉淀 Skill

将本次会话中提炼出的通用工程方法、排障套路、架构模式或配置技巧，去重整理后写入你的 Git Markdown 知识库，并自动完成安全检查、Git 提交与推送。

整个流程完全路径无关、目录无关：无论是全局安装还是项目级安装，都会动态解析笔记库路径与仓库自身的目录结构。

## 执行流程

### 1. 定位脚本与解析知识库路径

优先向上查找项目级脚本，不存在时回退到全局各常见 Agent skill 目录：

```bash
SYNC_SCRIPT=""
cur="$(pwd -P)"
while true; do
  if [[ -x "$cur/.agents/skills/git-note/scripts/sync-note.sh" ]]; then
    SYNC_SCRIPT="$cur/.agents/skills/git-note/scripts/sync-note.sh"
    break
  fi
  [[ "$cur" == "/" ]] && break
  cur="$(dirname "$cur")"
done

if [[ -z "$SYNC_SCRIPT" ]]; then
  for candidate in \
    "$HOME/.agents/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.gemini/config/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.claude/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.codex/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.cursor/skills/git-note/scripts/sync-note.sh" \
    "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.pi/agent/skills/git-note/scripts/sync-note.sh" \
    "${HERMES_HOME:-$HOME/.hermes}/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.openclaw/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.codeium/windsurf/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.copilot/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.cline/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.roo/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.kilocode/skills/git-note/scripts/sync-note.sh" \
    "${XDG_CONFIG_HOME:-$HOME/.config}/amp/skills/git-note/scripts/sync-note.sh" \
    "${XDG_CONFIG_HOME:-$HOME/.config}/goose/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.kiro/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.factory/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.augment/skills/git-note/scripts/sync-note.sh" \
    "$HOME/.trae/skills/git-note/scripts/sync-note.sh"; do
    if [[ -x "$candidate" ]]; then
      SYNC_SCRIPT="$candidate"
      break
    fi
  done
fi

if [[ -z "$SYNC_SCRIPT" ]]; then
  echo "Error: sync-note.sh not found in project or global skill directories" >&2
  exit 1
fi

NOTE_DIR="$(bash "$SYNC_SCRIPT" --resolve)"
# 建议先拉取远端最新笔记，避免多端基于旧索引重复建档
bash "$SYNC_SCRIPT" --pull
```

路径解析优先级：`--dir` > `NOTE_REPO_DIR`（兼容 `SJNOTE_DIR`）> 项目 `.git-note.env`（向上查找）> `~/.config/git-note/config`（兼容 `~/.config/sjnote/config`）。若解析失败，引导用户配置其中之一。

### 2. 动态读取目录路由

按以下顺序读取目标仓库自身的约定（禁止凭记忆硬编码目录名）：
1. 优先读取 `$NOTE_DIR/INDEX.md`；
2. 若不存在，则读取 `$NOTE_DIR/AGENTS.md` 或 `$NOTE_DIR/README.md`；
3. 若都不存在，列出 `$NOTE_DIR` 下一级目录，根据现有分类就近归档。

### 3. 价值过滤、验证标注与脱敏

- **只记通用价值**：提炼跨项目可复用的原理、排查思路、配置模板、命令清单；剥离一次性业务需求、临时变量名和项目私有细节。
- **教程级可复现深度（操作类必填）**：所有方法与操作总结**必须详细到每一步**，达到“任何人照着文档一步步操作即可完整复现”的教程标准，严禁只写笼统结论或跳过中间步骤：
  1. **前置条件与环境**：写明操作系统、依赖工具/版本、所需权限、执行目录或环境变量。
  2. **分步操作（Step-by-Step）**：按实际执行顺序编号展开；命令行操作必须给出完整可直接复制执行的命令（含关键参数与工作目录）；修改配置必须写明精确文件路径与完整/上下文片段；界面操作必须写明具体菜单或按钮路径。
  3. **验证方式与预期结果**：给出明确的检查命令或观测点，以及确认成功的预期输出/状态。
  4. **常见报错与排查/回滚**：列出过程中实际遇到或易错的报错、原因、修复方式，以及必要时的回滚步骤。
- **区分实践验证状态（必填）**：严格区分当前会话中**已经实际操作验证通过**的内容，与**仅通过问答/讨论整理但尚未实践验证**的内容，并在笔记中显式标注：
  - **已实践验证（`verified`）**：在本会话中实际执行命令、修改配置或跑通测试并确认生效的方案，标注 `> 状态：已实践验证（YYYY-MM-DD）`。
  - **未实践验证 / 问答整理（`unverified`）**：仅停留在问答讨论、方案推演或理论参考、当下未实际动手验证的内容，标注 `> 状态：未实践验证 / 问答整理（YYYY-MM-DD）`。
- **严格脱敏**：严禁写入明文密码、API Token、Cookie、内网私钥或敏感凭据（必要时用 `<TOKEN>` 等占位符替代）。

### 4. 先搜后写（严格去重，禁止无脑新建）

写入前必须在 `$NOTE_DIR` 中用 `rg` / `grep` / `find` 检索同主题或相关工具/组件的既有笔记：
- **优先追加到已有文档（默认策略）**：只要仓库中已存在同工具、同组件或同主题的笔记，新增的单个报错排查、配置项、命令技巧或问答补充，**一律追加**到原文档对应章节或新增二级章节，沿用原文档排版风格，并在新增段落开头标注验证状态（`> 状态：已实践验证（YYYY-MM-DD）` 或 `> 状态：未实践验证 / 问答整理（YYYY-MM-DD）`），避免制造碎片文件。
- **何时才允许新建文档**：仅满足以下情况之一时，才按路由表在对应域下新建 `<主题>.md`：
  1. 检索确认仓库中**没有任何**相关主题文档，且本次内容构成一个独立、完整的主题；
  2. 原有总览文档已经非常庞大，本次内容是一个独立且篇幅较长的子专题（新建后应在原总览文档补充相对路径链接互引）。
  - 确实拿不准归属时，放入 `inbox/`（若仓库存在该目录）。
- **附件与目录形态规范**（优先遵循目标仓库 `INDEX.md` / `AGENTS.md` / `README.md` 中的约定；未声明时采用以下两档分层）：
  - **常规笔记**（纯文字或仅带图片）：使用平级 `<主题>.md`，本地图片统一放在同级 `./_assets/<主题>/` 下，并使用带 `./` 的标准相对路径 Markdown 链接（如 `![说明](./_assets/<主题>/<文件名>.png)`），避免 Wikilink。
  - **复合笔记**（附带脚本、配置模板、PDF 等非图片文件）：升级为独立同名目录 `<主题>/`，内含 `<主题>.md`、配套文件及 `./_assets/`（存放该笔记图片），保持整包自包含、便于复制与分发。

新建笔记推荐模板（教程级可复现）：

```markdown
---
tags: [<关键词1>, <关键词2>]
status: verified # verified（已实践验证）| unverified（未实践验证/问答整理）
updated: <YYYY-MM-DD>
---

# <主题名称>

> 状态：已实践验证（<YYYY-MM-DD>） <!-- 若未实际动手验证，改为：未实践验证 / 问答整理（<YYYY-MM-DD>） -->

## 场景 / 症状
...

## 前置条件与环境
- 系统 / 工具版本：...
- 依赖 / 权限 / 工作目录：...

## 根因 / 原理
...

## 详细操作步骤

### 步骤 1：<动作说明>
```bash
# 完整可执行命令与关键参数
```
说明每一步的意图、参数含义及关键文件路径。

### 步骤 2：<动作说明>
...

## 验证与预期结果
```bash
# 验证命令
```
预期输出 / 生效标志：...

## 踩坑点与排查
- **报错 / 现象**：... → **原因与处理**：...
```

### 5. 自动提交与推送

写入或更新笔记后，调用脚本完成安全检查、提交与远端同步：

```bash
bash "$SYNC_SCRIPT" -m "docs(<domain>): <简明摘要>"
```

- 若笔记库内有其他未完成的本地草稿，使用 `--file <path>`（可多次指定）仅暂存本次改动的文件。
- 若用户明确要求暂不推送远端，追加 `--no-push` 仅做本地提交；后续无新改动时再次执行同步脚本会自动补推积压的本地提交。
- 脚本会自动跳过无改动的空提交（无积压提交时），并在推送前执行 `git pull --rebase --autostash`；如遇冲突会中止并提示手动处理。
