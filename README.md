# git-note-skill

Cross-agent skill (**Antigravity / Claude Code / Codex / Cursor / OpenCode / Pi / Hermes / OpenClaw / Windsurf / GitHub Copilot / Cline / Roo Code / Kilo Code / Amp / Goose / Kiro / Factory Droid / Augment / Trae**) to capture reusable engineering methods, troubleshooting workflows, and architecture patterns into **any Git-backed Markdown knowledge base** with automatic commit & push.

- **Zero hardcoded paths**: resolves your note repository dynamically via CLI flag, environment variable, project `.git-note.env`, or global `~/.config/git-note/config`.
- **Zero hardcoded directories**: reads your repository's own `INDEX.md`, `AGENTS.md`, `README.md`, or top-level folders before filing.
- **Full lifecycle**: supports global or project-scoped **install**, **update** (preserves your config), **status**, and **uninstall**.
- **Standard layout**: compatible with both zero-dependency `install.sh` and `npx skills`.

---

## Quick Start

### 1. Interactive Install (Recommended)

Run via `npx` or `curl` without flags to launch the interactive wizard (choose install/update/status/uninstall, global/project scope, which agents to link, and your note repository path):

```bash
# Via npx
npx git-note-skill

# Or via curl (zero-dependency)
curl -fsSL https://raw.githubusercontent.com/autumnsj/git-note-skill/main/install.sh | bash
```

### 2. Non-Interactive Global Install

Installs to `~/.agents/skills/git-note` and symlinks to selected agents (`auto` links existing `~/.gemini/config/`, `~/.claude/`, `~/.codex/`, `~/.cursor/`; or specify `--agents claude,cursor`, `--agents all`, `--agents none`):

```bash
curl -fsSL https://raw.githubusercontent.com/autumnsj/git-note-skill/main/install.sh | bash -s -- --global --agents auto --note-dir /path/to/your/notes
```

### 3. Project-Scoped Install

Installs only into the current project (`./.agents/skills/git-note`) and writes `./.git-note.env`:

```bash
curl -fsSL https://raw.githubusercontent.com/autumnsj/git-note-skill/main/install.sh | bash -s -- --project --note-dir /path/to/project-notes
```

### 4. Update (Preserves Config)

```bash
# Update global installation
curl -fsSL https://raw.githubusercontent.com/autumnsj/git-note-skill/main/install.sh | bash -s -- --update --global

# Update current project installation
curl -fsSL https://raw.githubusercontent.com/autumnsj/git-note-skill/main/install.sh | bash -s -- --update --project
```

### 5. Status & Uninstall

```bash
# Check installed version, symlinks, and resolved note repo
npx git-note-skill --status --global

# Uninstall specific agent symlinks only (preserves core ~/.agents/skills/git-note)
npx git-note-skill --uninstall --global --agents claude,opencode

# Full uninstall (never deletes your config or note repository)
npx git-note-skill --uninstall --global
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
3. Project-level `.git-note.env` (searched upward from current working directory; relative paths resolve against `.git-note.env`'s directory)
4. Global `~/.config/git-note/config` (also supports legacy `~/.config/sjnote/config`)

### Useful `sync-note.sh` Flags

- `--pull`: pull remote changes (`git pull --rebase --autostash`) before searching or editing notes
- `--file <path>`: stage and commit only the specified file(s) instead of all changes in the note directory
- `--no-push`: commit locally without pushing (subsequent runs will automatically push pending local commits)
- `--dry-run`: print resolved `NOTE_DIR` and `git status` without modifying git

## Testing

```bash
bash tests/run-tests.sh
```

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
