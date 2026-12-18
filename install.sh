#!/usr/bin/env bash
set -euo pipefail

SKILL_NAME="git-note"
DEFAULT_REPO="https://github.com/autumnsj/git-note-skill.git"
DEFAULT_REF="main"

ACTION="install"
SCOPE="global"
PROJECT_DIR="."
NOTE_DIR=""
REPO_URL="$DEFAULT_REPO"
REF="$DEFAULT_REF"
FROM_LOCAL=""

usage() {
  cat <<'EOF'
Usage: install.sh [ACTION] [SCOPE] [OPTIONS]

Install, update, inspect, or uninstall the git-note skill.

Actions:
  --install              Install the skill (default)
  --update               Update an existing installation (preserves your config)
  --uninstall            Remove the skill and its symlinks (preserves your notes & config)
  --status               Show installation status, version, symlinks, and note repo

Scope:
  --global               Install into ~/.agents/skills/git-note (default)
  --project [dir]        Install into <dir>/.agents/skills/git-note (default: .)

Options:
  --note-dir <path>      Configure note repository path
                         (global: ~/.config/git-note/config, project: <dir>/.git-note.env)
  --repo <url>           Git repository URL (default: https://github.com/autumnsj/git-note-skill.git)
  --ref <branch|tag>     Git branch or tag to install/update from (default: main)
  --from-local <dir>     Use a local repo directory instead of cloning --repo
  -h, --help             Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install)
      ACTION="install"
      shift
      ;;
    --update)
      ACTION="update"
      shift
      ;;
    --uninstall)
      ACTION="uninstall"
      shift
      ;;
    --status)
      ACTION="status"
      shift
      ;;
    --global)
      SCOPE="global"
      shift
      ;;
    --project)
      SCOPE="project"
      if [[ $# -ge 2 && "$2" != -* ]]; then
        PROJECT_DIR="$2"
        shift 2
      else
        PROJECT_DIR="."
        shift
      fi
      ;;
    --note-dir)
      if [[ $# -lt 2 ]]; then
        echo "Error: --note-dir requires a path." >&2
        exit 1
      fi
      NOTE_DIR="$2"
      shift 2
      ;;
    --repo)
      if [[ $# -lt 2 ]]; then
        echo "Error: --repo requires a URL." >&2
        exit 1
      fi
      REPO_URL="$2"
      shift 2
      ;;
    --ref)
      if [[ $# -lt 2 ]]; then
        echo "Error: --ref requires a branch or tag." >&2
        exit 1
      fi
      REF="$2"
      shift 2
      ;;
    --from-local)
      if [[ $# -lt 2 ]]; then
        echo "Error: --from-local requires a directory." >&2
        exit 1
      fi
      FROM_LOCAL="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

resolve_scope_paths() {
  if [[ "$SCOPE" == "global" ]]; then
    BASE_DIR="$HOME"
    CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/git-note/config"
  else
    if [[ ! -d "$PROJECT_DIR" ]]; then
      echo "Error: project directory does not exist: $PROJECT_DIR" >&2
      exit 1
    fi
    BASE_DIR="$(cd "$PROJECT_DIR" && pwd -P)"
    CONFIG_FILE="$BASE_DIR/.git-note.env"
  fi
  TARGET_DIR="$BASE_DIR/.agents/skills/$SKILL_NAME"
}

ensure_symlinks() {
  local agent
  for agent in ".claude" ".codex" ".cursor"; do
    local agent_root="$BASE_DIR/$agent"
    if [[ -d "$agent_root" ]]; then
      mkdir -p "$agent_root/skills"
      local link_path="$agent_root/skills/$SKILL_NAME"
      if [[ -d "$link_path" && ! -L "$link_path" ]]; then
        echo "Warning: $link_path is a real directory, skipping symlink." >&2
      else
        ln -sfn "../../.agents/skills/$SKILL_NAME" "$link_path"
        echo "Linked: $link_path -> ../../.agents/skills/$SKILL_NAME"
      fi
    fi
  done
}

remove_symlinks() {
  local agent
  for agent in ".claude" ".codex" ".cursor"; do
    local link_path="$BASE_DIR/$agent/skills/$SKILL_NAME"
    if [[ -L "$link_path" ]]; then
      rm -f "$link_path"
      echo "Removed symlink: $link_path"
    fi
  done
}

write_note_config() {
  [[ -n "$NOTE_DIR" ]] || return 0
  local abs_note="$NOTE_DIR"
  if [[ "$abs_note" == "~/"* ]]; then
    abs_note="$HOME/${abs_note#~/}"
  fi
  if [[ -d "$abs_note" ]]; then
    abs_note="$(cd "$abs_note" && pwd -P)"
  fi
  mkdir -p "$(dirname "$CONFIG_FILE")"
  printf 'NOTE_REPO_DIR="%s"\n' "$abs_note" > "$CONFIG_FILE"
  echo "Configured note repository in $CONFIG_FILE: $abs_note"
}

fetch_source() {
  local tmp_dir="$1"
  if [[ -n "$FROM_LOCAL" ]]; then
    if [[ ! -d "$FROM_LOCAL/skills/$SKILL_NAME" ]]; then
      echo "Error: invalid local source '$FROM_LOCAL' (missing skills/$SKILL_NAME)." >&2
      exit 1
    fi
    cp -R "$FROM_LOCAL/." "$tmp_dir/"
  else
    git clone --depth 1 --branch "$REF" "$REPO_URL" "$tmp_dir" >/dev/null 2>&1
  fi

  if [[ ! -f "$tmp_dir/skills/$SKILL_NAME/SKILL.md" ]]; then
    echo "Error: skills/$SKILL_NAME/SKILL.md not found in source." >&2
    exit 1
  fi

  if git -C "$tmp_dir" rev-parse HEAD >/dev/null 2>&1; then
    SRC_COMMIT="$(git -C "$tmp_dir" rev-parse HEAD)"
  else
    SRC_COMMIT="local"
  fi
}

install_files() {
  local src_dir="$1"
  mkdir -p "$TARGET_DIR/scripts"
  cp "$src_dir/skills/$SKILL_NAME/SKILL.md" "$TARGET_DIR/SKILL.md"
  cp -R "$src_dir/skills/$SKILL_NAME/scripts/." "$TARGET_DIR/scripts/"
  chmod +x "$TARGET_DIR/scripts/"*.sh

  cat > "$TARGET_DIR/.version" <<EOF
COMMIT=$SRC_COMMIT
REF=$REF
REPO=$REPO_URL
UPDATED_AT=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
EOF
}

do_install() {
  local tmp_dir
  tmp_dir="$(mktemp -d)"
  trap "rm -rf '$tmp_dir'" EXIT

  fetch_source "$tmp_dir"
  install_files "$tmp_dir"
  ensure_symlinks
  write_note_config

  echo "Installed $SKILL_NAME ($SCOPE) at $TARGET_DIR [${SRC_COMMIT:0:7}]"
}

do_update() {
  if [[ ! -d "$TARGET_DIR" ]]; then
    echo "Error: $SKILL_NAME is not installed in $SCOPE scope ($TARGET_DIR). Run --install first." >&2
    exit 1
  fi

  local old_commit=""
  if [[ -f "$TARGET_DIR/.version" ]]; then
    old_commit="$(grep -E '^COMMIT=' "$TARGET_DIR/.version" | head -n 1 | cut -d= -f2- || true)"
  fi

  local tmp_dir
  tmp_dir="$(mktemp -d)"
  trap "rm -rf '$tmp_dir'" EXIT

  fetch_source "$tmp_dir"
  if [[ -n "$old_commit" && "$old_commit" == "$SRC_COMMIT" && "$SRC_COMMIT" != "local" ]]; then
    ensure_symlinks
    echo "Already up to date (${SRC_COMMIT:0:7})."
    return 0
  fi

  install_files "$tmp_dir"
  ensure_symlinks
  write_note_config
  echo "Updated $SKILL_NAME ($SCOPE): ${old_commit:0:7} -> ${SRC_COMMIT:0:7} (config preserved)"
}

do_uninstall() {
  remove_symlinks
  if [[ -d "$TARGET_DIR" ]]; then
    rm -rf "$TARGET_DIR"
    echo "Removed skill directory: $TARGET_DIR"
  else
    echo "Skill not installed at $TARGET_DIR."
  fi
  if [[ -f "$CONFIG_FILE" ]]; then
    echo "Note: preserved config at $CONFIG_FILE (and your note repository is untouched)."
  fi
}

do_status() {
  echo "Scope:       $SCOPE ($BASE_DIR)"
  echo "Target path: $TARGET_DIR"
  if [[ -d "$TARGET_DIR" ]]; then
    echo "Installed:   yes"
    if [[ -f "$TARGET_DIR/.version" ]]; then
      sed 's/^/  /' "$TARGET_DIR/.version"
    fi
    local agent
    for agent in ".claude" ".codex" ".cursor"; do
      local lp="$BASE_DIR/$agent/skills/$SKILL_NAME"
      if [[ -L "$lp" ]]; then
        echo "Symlink:     $lp -> $(readlink "$lp")"
      fi
    done
    local sync_sh="$TARGET_DIR/scripts/sync-note.sh"
    if [[ -x "$sync_sh" ]]; then
      local resolved=""
      if resolved="$(cd "$BASE_DIR" && bash "$sync_sh" --resolve 2>/dev/null)"; then
        echo "Note repo:   $resolved"
      else
        echo "Note repo:   <not configured>"
      fi
    fi
  else
    echo "Installed:   no"
  fi
}

resolve_scope_paths

case "$ACTION" in
  install)   do_install ;;
  update)    do_update ;;
  uninstall) do_uninstall ;;
  status)    do_status ;;
esac
