# git-note-skill

Cross-agent skill (**Antigravity / Claude Code / Codex / Cursor**) to capture reusable engineering methods, troubleshooting workflows, and architecture patterns into **any Git-backed Markdown knowledge base** with automatic commit & push.

- **Zero hardcoded paths**: resolves your note repository dynamically via CLI flag, environment variable, project `.git-note.env`, or global `~/.config/git-note/config`.
- **Zero hardcoded directories**: reads your repository's own `INDEX.md`, `AGENTS.md`, `README.md`, or top-level folders before filing.
- **Full lifecycle**: supports global or project-scoped **install**, **update** (preserves your config), **status**, and **uninstall**.
- **Standard layout**: compatible with both zero-dependency `install.sh` and `npx skills`.

---

## Quick Start

### 1. Global Install (Recommended)

Installs to `~/.agents/skills/git-note` and automatically symlinks to `~/.claude/skills/`, `~/.codex/skills/`, and `~/.cursor/skills/` (when present):

```bash
curl -fsSL https://raw.githubusercontent.com/autumnsj/git-note-skill/main/install.sh | bash -s -- --global --note-dir /path/to/your/notes
```

### 2. Project-Scoped Install

Installs only into the current project (`./.agents/skills/git-note`) and writes `./.git-note.env`:

```bash
curl -fsSL https://raw.githubusercontent.com/autumnsj/git-note-skill/main/install.sh | bash -s -- --project --note-dir /path/to/project-notes
```

### 3. Update (Preserves Config)

```bash
# Update global installation
curl -fsSL https://raw.githubusercontent.com/autumnsj/git-note-skill/main/install.sh | bash -s -- --update --global

# Update current project installation
curl -fsSL https://raw.githubusercontent.com/autumnsj/git-note-skill/main/install.sh | bash -s -- --update --project
```

### 4. Status & Uninstall

```bash
# Check installed version, symlinks, and resolved note repo
curl -fsSL https://raw.githubusercontent.com/autumnsj/git-note-skill/main/install.sh | bash -s -- --status --global

# Uninstall (never deletes your config or note repository)
curl -fsSL https://raw.githubusercontent.com/autumnsj/git-note-skill/main/install.sh | bash -s -- --uninstall --global
```

### Alternative: `npx skills`

```bash
npx skills add autumnsj/git-note-skill
```

---

## Path Resolution Priority

`sync-note.sh` resolves the target Markdown Git repository in this order:

1. `--dir <path>` CLI flag
2. `NOTE_REPO_DIR` environment variable (also supports legacy `SJNOTE_DIR`)
3. Project-level `.git-note.env` (searched upward from current working directory)
4. Global `~/.config/git-note/config` (also supports legacy `~/.config/sjnote/config`)

---

## Repository Structure

```text
git-note-skill/
├── LICENSE
├── README.md
├── install.sh                       # Global/project install, update, status & uninstall
└── skills/
    └── git-note/
        ├── SKILL.md                   # Cross-agent skill instructions
        └── scripts/
            └── sync-note.sh           # Dynamic path resolver + secret check + git commit/push
```
