#!/usr/bin/env bash
set -euo pipefail

GLOBAL_CONFIG_NEW="${XDG_CONFIG_HOME:-$HOME/.config}/git-note/config"
GLOBAL_CONFIG_LEGACY="${XDG_CONFIG_HOME:-$HOME/.config}/sjnote/config"
MSG="docs: update notes"
OVERRIDE_DIR=""
RESOLVE_ONLY=0
PULL_ONLY=0
NO_PUSH=0
DRY_RUN=0
FILES=()

usage() {
  cat <<'EOF'
Usage: sync-note.sh [OPTIONS] [-- <file>...]

Resolve a Git-backed Markdown note repository path and optionally commit & push changes.

Options:
  --resolve          Resolve and print the note repository path, then exit
  --pull             Pull remote changes (rebase --autostash) without committing, then exit
  -m <message>       Git commit message (default: "docs: update notes")
  --dir <path>       Override note repository path
  --file <path>      Stage only the specified file (repeatable; or pass after --)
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
    --pull)
      PULL_ONLY=1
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
    --file)
      if [[ $# -lt 2 ]]; then
        echo "Error: $1 requires an argument." >&2
        exit 1
      fi
      FILES+=("$2")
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
    --)
      shift
      while [[ $# -gt 0 ]]; do
        FILES+=("$1")
        shift
      done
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

trim_ws() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

parse_env_value() {
  local raw="$1"
  raw="${raw%$'\r'}"
  raw="$(trim_ws "$raw")"
  if [[ "$raw" == \"* ]]; then
    raw="${raw#\"}"
    raw="${raw%%\"*}"
    printf '%s' "$raw"
  elif [[ "$raw" == \'* ]]; then
    raw="${raw#\'}"
    raw="${raw%%\'*}"
    printf '%s' "$raw"
  else
    raw="${raw%%#*}"
    trim_ws "$raw"
  fi
}

read_config_var() {
  local file="$1"
  [[ -f "$file" ]] || return 1
  local var line val=""
  for var in NOTE_REPO_DIR SJNOTE_DIR; do
    line=$(tr -d '\r' < "$file" | grep -E "^[[:space:]]*(export[[:space:]]+)?${var}=" | tail -n 1 || true)
    if [[ -n "$line" ]]; then
      val="$(parse_env_value "${line#*=}")"
      if [[ -n "$val" ]]; then
        printf '%s' "$val"
        return 0
      fi
    fi
  done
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

expand_tilde() {
  local p="$1"
  if [[ "$p" == "~" ]]; then
    printf '%s' "$HOME"
  elif [[ "$p" == "~/"* ]]; then
    printf '%s' "$HOME/${p#~/}"
  else
    printf '%s' "$p"
  fi
}

resolve_dir() {
  local dir=""
  local source_base=""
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
      if [[ -n "$dir" ]]; then
        source_base="$(dirname "$proj_env")"
      fi
    fi
    if [[ -z "$dir" ]]; then
      dir="$(read_config_var "$GLOBAL_CONFIG_NEW" || true)"
    fi
    if [[ -z "$dir" ]]; then
      dir="$(read_config_var "$GLOBAL_CONFIG_LEGACY" || true)"
    fi
  fi

  dir="$(expand_tilde "$dir")"

  if [[ -n "$dir" && "$dir" != /* && -n "$source_base" ]]; then
    dir="$source_base/$dir"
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

REPO_ROOT="$(git -C "$NOTE_DIR" rev-parse --show-toplevel)"

# Normalize any --file arguments before changing directory.
RESOLVED_FILES=()
if [[ ${#FILES[@]} -gt 0 ]]; then
  for f in "${FILES[@]}"; do
    if [[ "$f" == /* || -e "$NOTE_DIR/$f" ]]; then
      RESOLVED_FILES+=("$f")
    elif [[ -e "$f" ]]; then
      RESOLVED_FILES+=("$(cd "$(dirname "$f")" && pwd -P)/$(basename "$f")")
    else
      RESOLVED_FILES+=("$f")
    fi
  done
fi

TARGETS=(".")
if [[ ${#RESOLVED_FILES[@]} -gt 0 ]]; then
  TARGETS=("${RESOLVED_FILES[@]}")
fi

has_remote() {
  [[ -n "$(git -C "$NOTE_DIR" remote)" ]]
}

has_upstream() {
  git -C "$NOTE_DIR" rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1
}

ahead_count() {
  if has_upstream; then
    git -C "$NOTE_DIR" rev-list --count '@{u}..HEAD'
  else
    printf '0'
  fi
}

is_rebase_conflict() {
  local rebase_merge rebase_apply
  rebase_merge="$(git -C "$NOTE_DIR" rev-parse --git-path rebase-merge)"
  rebase_apply="$(git -C "$NOTE_DIR" rev-parse --git-path rebase-apply)"
  if [[ -d "$rebase_merge" || -d "$rebase_apply" ]]; then
    return 0
  fi
  if [[ -n "$(git -C "$NOTE_DIR" diff --name-only --diff-filter=U)" ]]; then
    return 0
  fi
  return 1
}

# Returns: 0 on success, 2 when no remote is configured, 1 on error.
pull_rebase() {
  if ! has_remote; then
    echo "Note: no git remote configured; skipping pull/push."
    return 2
  fi
  if ! has_upstream; then
    local branch
    branch="$(git -C "$NOTE_DIR" rev-parse --abbrev-ref HEAD)"
    echo "Error: current branch '$branch' has no upstream tracking branch." >&2
    echo "Run 'git -C \"$NOTE_DIR\" push -u origin $branch' or use --no-push." >&2
    return 1
  fi
  local pull_err=""
  if ! pull_err="$(git -C "$NOTE_DIR" pull --rebase --autostash 2>&1)"; then
    if is_rebase_conflict; then
      echo "Error: git pull --rebase failed due to conflicts. Resolve manually in $NOTE_DIR." >&2
    else
      echo "Error: git pull --rebase failed:" >&2
    fi
    printf '%s\n' "$pull_err" >&2
    return 1
  fi
  return 0
}

check_sensitive_filename() {
  local full_path="$1"
  local base
  base="$(basename "$full_path")"
  case "$base" in
    .env.example|.env.sample|.env.template)
      return 0
      ;;
    .env|.env.*|*.pem|*.key|id_rsa|id_ed25519)
      echo "Error: sensitive file '$full_path' cannot be committed. Aborting." >&2
      return 1
      ;;
  esac
  return 0
}

scan_file_secrets() {
  local full_path="$1"
  check_sensitive_filename "$full_path" || return 1

  # Skip empty or binary files.
  grep -Iq . "$full_path" 2>/dev/null || return 0

  if grep -Eq -e '-----BEGIN ([A-Z0-9 ]+ )?PRIVATE KEY-----' "$full_path"; then
    echo "Error: private key header detected in '$full_path'. Aborting commit." >&2
    return 1
  fi
  if grep -Eq -e '(ghp_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{22,})' "$full_path"; then
    echo "Error: GitHub token pattern detected in '$full_path'. Aborting commit." >&2
    return 1
  fi
  if grep -Eq -e 'AKIA[0-9A-Z]{16}' "$full_path"; then
    echo "Error: AWS access key pattern detected in '$full_path'. Aborting commit." >&2
    return 1
  fi
  if grep -Eq -e 'xox[baprs]-[A-Za-z0-9-]{10,}' "$full_path"; then
    echo "Error: Slack token pattern detected in '$full_path'. Aborting commit." >&2
    return 1
  fi
  if grep -Eq -e '(sk-ant-[A-Za-z0-9_-]{20,}|sk-(proj-)?[A-Za-z0-9_-]{20,})' "$full_path"; then
    echo "Error: API secret key pattern detected in '$full_path'. Aborting commit." >&2
    return 1
  fi
  return 0
}

scan_pending_changes() {
  local entry xy rel_path full_path _orig_path
  while IFS= read -r -d '' entry; do
    [[ -n "$entry" ]] || continue
    xy="${entry:0:2}"
    rel_path="${entry:3}"
    if [[ "${xy:0:1}" == "R" || "${xy:1:1}" == "R" || "${xy:0:1}" == "C" || "${xy:1:1}" == "C" ]]; then
      IFS= read -r -d '' _orig_path || true
    fi
    full_path="$REPO_ROOT/$rel_path"
    [[ -f "$full_path" ]] || continue
    scan_file_secrets "$full_path" || exit 1
  done < <(git -C "$NOTE_DIR" -c core.quotepath=false status --porcelain -uall -z -- "${TARGETS[@]}")
}

cd "$NOTE_DIR"

if [[ "$PULL_ONLY" -eq 1 ]]; then
  set +e
  pull_rebase
  rc=$?
  set -e
  if [[ "$rc" -eq 2 ]]; then
    exit 0
  fi
  exit "$rc"
fi

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "NOTE_DIR=$NOTE_DIR"
  git status --short -- "${TARGETS[@]}"
  exit 0
fi

if [[ -z "$(git status --porcelain -- "${TARGETS[@]}")" ]]; then
  if [[ "$NO_PUSH" -eq 0 ]] && has_upstream; then
    pending="$(ahead_count)"
    if [[ "$pending" -gt 0 ]]; then
      echo "No new changes to commit; pushing $pending unpushed commit(s)..."
      if pull_rebase; then
        git push
      else
        rc=$?
        [[ "$rc" -eq 2 ]] && exit 0
        exit "$rc"
      fi
      exit 0
    fi
  fi
  echo "Nothing to commit."
  exit 0
fi

scan_pending_changes

git add -A -- "${TARGETS[@]}"
git commit -m "$MSG"

if [[ "$NO_PUSH" -eq 0 ]]; then
  set +e
  pull_rebase
  rc=$?
  set -e
  if [[ "$rc" -eq 0 ]]; then
    git push
  elif [[ "$rc" -eq 2 ]]; then
    exit 0
  else
    exit "$rc"
  fi
fi
