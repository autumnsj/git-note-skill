#!/usr/bin/env bash
set -euo pipefail

GLOBAL_CONFIG_NEW="${XDG_CONFIG_HOME:-$HOME/.config}/git-note/config"
GLOBAL_CONFIG_LEGACY="${XDG_CONFIG_HOME:-$HOME/.config}/sjnote/config"
MSG="docs: update notes"
OVERRIDE_DIR=""
RESOLVE_ONLY=0
NO_PUSH=0
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage: sync-note.sh [OPTIONS]

Resolve a Git-backed Markdown note repository path and optionally commit & push changes.

Options:
  --resolve          Resolve and print the note repository path, then exit
  -m <message>       Git commit message (default: "docs: update notes")
  --dir <path>       Override note repository path
  --no-push          Commit locally without pulling or pushing
  --dry-run          Print resolved path and git status without modifying git
  -h, --help         Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --resolve)
      RESOLVE_ONLY=1
      shift
      ;;
    -m|--message)
      if [[ $# -lt 2 ]]; then
        echo "Error: $1 requires an argument." >&2
        exit 1
      fi
      MSG="$2"
      shift 2
      ;;
    --dir)
      if [[ $# -lt 2 ]]; then
        echo "Error: $1 requires an argument." >&2
        exit 1
      fi
      OVERRIDE_DIR="$2"
      shift 2
      ;;
    --no-push)
      NO_PUSH=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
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

read_config_var() {
  local file="$1"
  [[ -f "$file" ]] || return 1
  local line val=""
  line=$(grep -E '^[[:space:]]*(export[[:space:]]+)?(NOTE_REPO_DIR|SJNOTE_DIR)=' "$file" | tail -n 1 || true)
  if [[ -n "$line" ]]; then
    val="${line#*=}"
    val="${val%\"}"
    val="${val#\"}"
    val="${val%\'}"
    val="${val#\'}"
    printf '%s' "$val"
    return 0
  fi
  return 1
}

find_project_env() {
  local cur
  cur="$(pwd -P)"
  while true; do
    if [[ -f "$cur/.git-note.env" ]]; then
      printf '%s' "$cur/.git-note.env"
      return 0
    fi
    if [[ "$cur" == "/" ]]; then
      return 1
    fi
    cur="$(dirname "$cur")"
  done
}

resolve_dir() {
  local dir=""
  if [[ -n "$OVERRIDE_DIR" ]]; then
    dir="$OVERRIDE_DIR"
  elif [[ -n "${NOTE_REPO_DIR:-}" ]]; then
    dir="$NOTE_REPO_DIR"
  elif [[ -n "${SJNOTE_DIR:-}" ]]; then
    dir="$SJNOTE_DIR"
  else
    local proj_env=""
    if proj_env="$(find_project_env)"; then
      dir="$(read_config_var "$proj_env" || true)"
    fi
    if [[ -z "$dir" ]]; then
      dir="$(read_config_var "$GLOBAL_CONFIG_NEW" || true)"
    fi
    if [[ -z "$dir" ]]; then
      dir="$(read_config_var "$GLOBAL_CONFIG_LEGACY" || true)"
    fi
  fi

  if [[ "$dir" == "~/"* ]]; then
    dir="$HOME/${dir#~/}"
  fi

  if [[ -z "$dir" ]]; then
    echo "Error: note repository path is not configured." >&2
    echo "Set NOTE_REPO_DIR in your environment, create .git-note.env in your project, or configure $GLOBAL_CONFIG_NEW." >&2
    exit 1
  fi

  if [[ ! -d "$dir" ]]; then
    echo "Error: note directory does not exist: $dir" >&2
    exit 1
  fi

  if ! git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "Error: $dir is not a git repository." >&2
    exit 1
  fi

  (cd "$dir" && pwd -P)
}

NOTE_DIR="$(resolve_dir)"

if [[ "$RESOLVE_ONLY" -eq 1 ]]; then
  printf '%s\n' "$NOTE_DIR"
  exit 0
fi

cd "$NOTE_DIR"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "NOTE_DIR=$NOTE_DIR"
  git status --short
  exit 0
fi

if [[ -z "$(git status --porcelain)" ]]; then
  echo "Nothing to commit."
  exit 0
fi

changed_md=$(git status --porcelain | awk '{print substr($0, 4)}' | sed 's/^"//;s/"$//' | grep -E '\.md$' || true)
if [[ -n "$changed_md" ]]; then
  while IFS= read -r f; do
    if [[ -f "$f" ]] && grep -qE '-----BEGIN ([A-Z0-9 ]+ )?PRIVATE KEY-----' "$f"; then
      echo "Error: private key header detected in '$f'. Aborting commit." >&2
      exit 1
    fi
  done <<< "$changed_md"
fi

git add -A
git commit -m "$MSG"

if [[ "$NO_PUSH" -eq 0 ]]; then
  if ! git pull --rebase --autostash; then
    echo "Error: git pull --rebase failed due to conflicts. Resolve manually in $NOTE_DIR." >&2
    exit 1
  fi
  git push
fi
