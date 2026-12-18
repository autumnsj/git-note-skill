---
name: git-note
description: Capture reusable engineering methods, troubleshooting workflows, architecture patterns, and configuration tips into a Git-backed Markdown knowledge base and automatically commit & push. Use when the user says "save to notes", "record in knowledge base", "记到笔记", "沉淀到笔记", "总结归档", "写入知识库", or after solving a non-trivial reusable engineering problem.
---

# Git Note 知识沉淀 Skill

将本次会话中提炼出的通用工程方法、排障套路、架构模式或配置技巧，去重整理后写入你的 Git Markdown 知识库，并自动完成安全检查、Git 提交与推送。

整个流程完全路径无关、目录无关：无论是全局安装还是项目级安装，都会动态解析笔记库路径与仓库自身的目录结构。

## 执行流程

### 1. 定位脚本与解析知识库路径

优先使用项目级脚本，不存在时回退到全局脚本：

```bash
SYNC_SCRIPT=""
if [[ -x ".agents/skills/git-note/scripts/sync-note.sh" ]]; then
  SYNC_SCRIPT=".agents/skills/git-note/scripts/sync-note.sh"
elif [[ -x "$HOME/.agents/skills/git-note/scripts/sync-note.sh" ]]; then
  SYNC_SCRIPT="$HOME/.agents/skills/git-note/scripts/sync-note.sh"
else
  echo "Error: sync-note.sh not found in project or ~/.agents/skills/git-note" >&2
  exit 1
fi

NOTE_DIR="$(bash "$SYNC_SCRIPT" --resolve)"
```

路径解析优先级：`--dir` > `NOTE_REPO_DIR`（兼容 `SJNOTE_DIR`）> 项目 `.git-note.env` > `~/.config/git-note/config`（兼容 `~/.config/sjnote/config`）。若解析失败，引导用户配置其中之一。

### 2. 动态读取目录路由

按以下顺序读取目标仓库自身的约定（禁止凭记忆硬编码目录名）：
1. 优先读取 `$NOTE_DIR/INDEX.md`；
2. 若不存在，则读取 `$NOTE_DIR/CLAUDE.md` 或 `$NOTE_DIR/README.md`；
3. 若都不存在，列出 `$NOTE_DIR` 下一级目录，根据现有分类就近归档。

### 3. 价值过滤与脱敏

- **只记通用价值**：提炼跨项目可复用的原理、排查思路、配置模板、命令清单；剥离一次性业务需求、临时变量名和项目私有细节。
- **严格脱敏**：严禁写入明文密码、API Token、Cookie、内网私钥或敏感凭据（必要时用 `<TOKEN>` 等占位符替代）。

### 4. 先搜后写（去重合并）

在 `$NOTE_DIR` 中用 `rg` / `grep` / `find` 检索是否已有同主题笔记：
- **已有相关笔记**：优先追加新章节或补充踩坑点，沿用原文档排版风格，避免制造碎片文件。
- **确无相关笔记**：按路由表在对应域下新建 `<主题>.md`；实在拿不准归属时，放入 `inbox/`（若仓库存在该目录）。
- **附件规范**：如涉及本地图片，统一放在笔记同级的 `./<笔记名>/` 子目录下，并使用相对路径 Markdown 链接。

新建笔记推荐精简模板：

```markdown
---
tags: [<关键词1>, <关键词2>]
updated: <YYYY-MM-DD>
---

# <主题名称>

## 场景 / 症状
...

## 根因 / 原理
...

## 通用方案
...

## 踩坑点
...
```

### 5. 自动提交与推送

写入或更新笔记后，调用脚本完成安全检查、提交与远端同步：

```bash
bash "$SYNC_SCRIPT" -m "docs(<domain>): <简明摘要>"
```

- 若用户明确要求暂不推送远端，追加 `--no-push` 仅做本地提交。
- 脚本会自动跳过无改动的空提交，并在推送前执行 `git pull --rebase --autostash`；如遇冲突会中止并提示手动处理。
