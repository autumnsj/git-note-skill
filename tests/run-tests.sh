#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd -P)"
SYNC_SH="$ROOT_DIR/skills/git-note/scripts/sync-note.sh"
INSTALL_SH="$ROOT_DIR/install.sh"

TMP_ROOT="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

PASS_COUNT=0
FAIL_COUNT=0

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf 'PASS: %s\n' "$1"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  printf 'FAIL: %s\n' "$1" >&2
}

assert_eq() {
  local expected="$1"
  local actual="$2"
  local msg="$3"
  if [[ "$expected" == "$actual" ]]; then
    pass "$msg"
  else
    fail "$msg (expected='$expected', actual='$actual')"
  fi
}

assert_contains() {
  local haystack="$1"
  local needle="$2"
  local msg="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    pass "$msg"
  else
    fail "$msg (missing '$needle' in: $haystack)"
  fi
}

init_git_repo() {
  local dir="$1"
  mkdir -p "$dir"
  git -C "$dir" init -q
  git -C "$dir" config user.name "Test User"
  git -C "$dir" config user.email "test@example.com"
  echo "# Notes" > "$dir/README.md"
  git -C "$dir" add README.md
  git -C "$dir" commit -q -m "init"
}

init_bare_and_clone() {
  local base="$1"
  local bare="$base/remote.git"
  local clone="$base/local"
  git init --bare -q "$bare"
  git clone -q "$bare" "$clone"
  git -C "$clone" config user.name "Test User"
  git -C "$clone" config user.email "test@example.com"
  echo "# Notes" > "$clone/README.md"
  git -C "$clone" add README.md
  git -C "$clone" commit -q -m "init"
  local branch
  branch="$(git -C "$clone" rev-parse --abbrev-ref HEAD)"
  git -C "$clone" push -q -u origin "$branch"
}

# 1. Path resolution priority & config parsing
test_resolution() {
  local ws="$TMP_ROOT/t_resolve"
  mkdir -p "$ws/home/.config/git-note" "$ws/home/.config/sjnote" "$ws/proj/sub/deep"

  local r_cli="$ws/repo_cli"
  local r_env="$ws/repo_env"
  local r_sj="$ws/repo_sj"
  local r_proj="$ws/proj/rel-notes"
  local r_glob="$ws/repo_glob"
  local r_leg="$ws/repo_leg"
  init_git_repo "$r_cli"
  init_git_repo "$r_env"
  init_git_repo "$r_sj"
  init_git_repo "$r_proj"
  init_git_repo "$r_glob"
  init_git_repo "$r_leg"

  # Legacy global config
  printf 'SJNOTE_DIR="%s"\n' "$r_leg" > "$ws/home/.config/sjnote/config"
  local out
  out="$(env -u NOTE_REPO_DIR -u SJNOTE_DIR HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$SYNC_SH" --resolve)"
  assert_eq "$(cd "$r_leg" && pwd -P)" "$out" "resolve: legacy global config"

  # Global config with CRLF, trailing comment, and SJNOTE_DIR after NOTE_REPO_DIR
  printf 'NOTE_REPO_DIR="%s" # comment\r\nSJNOTE_DIR="%s"\r\n' "$r_glob" "$r_leg" > "$ws/home/.config/git-note/config"
  out="$(env -u NOTE_REPO_DIR -u SJNOTE_DIR HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$SYNC_SH" --resolve)"
  assert_eq "$(cd "$r_glob" && pwd -P)" "$out" "resolve: global config NOTE_REPO_DIR wins over trailing SJNOTE_DIR & handles CRLF/comments"

  # Project .git-note.env with relative path resolved from .git-note.env dir when run from nested subdir
  printf "NOTE_REPO_DIR='./rel-notes' # relative to .git-note.env\n" > "$ws/proj/.git-note.env"
  out="$(cd "$ws/proj/sub/deep" && env -u NOTE_REPO_DIR -u SJNOTE_DIR HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$SYNC_SH" --resolve)"
  assert_eq "$(cd "$r_proj" && pwd -P)" "$out" "resolve: .git-note.env upward search & relative path"

  # SJNOTE_DIR env beats .git-note.env
  out="$(cd "$ws/proj/sub/deep" && env -u NOTE_REPO_DIR SJNOTE_DIR="$r_sj" HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$SYNC_SH" --resolve)"
  assert_eq "$(cd "$r_sj" && pwd -P)" "$out" "resolve: SJNOTE_DIR env overrides .git-note.env"

  # NOTE_REPO_DIR env beats SJNOTE_DIR
  out="$(cd "$ws/proj/sub/deep" && env NOTE_REPO_DIR="$r_env" SJNOTE_DIR="$r_sj" HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$SYNC_SH" --resolve)"
  assert_eq "$(cd "$r_env" && pwd -P)" "$out" "resolve: NOTE_REPO_DIR env overrides SJNOTE_DIR"

  # --dir beats everything
  out="$(cd "$ws/proj/sub/deep" && env NOTE_REPO_DIR="$r_env" HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$SYNC_SH" --dir "$r_cli" --resolve)"
  assert_eq "$(cd "$r_cli" && pwd -P)" "$out" "resolve: --dir overrides NOTE_REPO_DIR"
}

# 2. Secret & sensitive file scanning
test_secret_scanning() {
  local ws="$TMP_ROOT/t_secrets"
  local repo="$ws/repo"
  init_git_repo "$repo"

  # Chinese filename with private key -> blocked
  printf -- '-----BEGIN RSA PRIVATE KEY-----\nabc\n-----END RSA PRIVATE KEY-----\n' > "$repo/中文密钥笔记.md"
  if bash "$SYNC_SH" --dir "$repo" --no-push -m "test" >/dev/null 2>&1; then
    fail "secrets: Chinese filename with private key should be blocked"
  else
    pass "secrets: Chinese filename with private key blocked"
  fi
  rm -f "$repo/中文密钥笔记.md"

  # Untracked subdirectory with private key -> blocked
  mkdir -p "$repo/newdir/sub"
  printf -- '-----BEGIN OPENSSH PRIVATE KEY-----\nxyz\n-----END OPENSSH PRIVATE KEY-----\n' > "$repo/newdir/sub/key.md"
  if bash "$SYNC_SH" --dir "$repo" --no-push -m "test" >/dev/null 2>&1; then
    fail "secrets: untracked subdir .md with private key should be blocked"
  else
    pass "secrets: untracked subdir .md with private key blocked"
  fi
  rm -rf "$repo/newdir"

  # Renamed file with private key -> blocked
  echo "clean" > "$repo/old.md"
  git -C "$repo" add old.md
  git -C "$repo" commit -q -m "add old"
  git -C "$repo" mv old.md new.md
  printf -- '-----BEGIN EC PRIVATE KEY-----\n123\n-----END EC PRIVATE KEY-----\n' > "$repo/new.md"
  if bash "$SYNC_SH" --dir "$repo" --no-push -m "test" >/dev/null 2>&1; then
    fail "secrets: renamed file with private key should be blocked"
  else
    pass "secrets: renamed file with private key blocked"
  fi
  git -C "$repo" reset -q --hard HEAD

  # GitHub & AWS tokens -> blocked
  printf 'token: ghp_1234567890abcdef1234567890abcdef1234\n' > "$repo/tok.md"
  if bash "$SYNC_SH" --dir "$repo" --no-push -m "test" >/dev/null 2>&1; then
    fail "secrets: GitHub token should be blocked"
  else
    pass "secrets: GitHub token blocked"
  fi
  rm -f "$repo/tok.md"

  printf 'aws: AKIAIOSFODNN7EXAMPLE\n' > "$repo/aws.md"
  if bash "$SYNC_SH" --dir "$repo" --no-push -m "test" >/dev/null 2>&1; then
    fail "secrets: AWS key should be blocked"
  else
    pass "secrets: AWS key blocked"
  fi
  rm -f "$repo/aws.md"

  # Sensitive files (.env, .pem) -> blocked
  echo "FOO=bar" > "$repo/.env"
  if bash "$SYNC_SH" --dir "$repo" --no-push -m "test" >/dev/null 2>&1; then
    fail "secrets: .env file should be blocked"
  else
    pass "secrets: .env file blocked"
  fi
  rm -f "$repo/.env"

  echo "not a key" > "$repo/cert.pem"
  if bash "$SYNC_SH" --dir "$repo" --no-push -m "test" >/dev/null 2>&1; then
    fail "secrets: .pem file should be blocked"
  else
    pass "secrets: .pem file blocked"
  fi
  rm -f "$repo/cert.pem"

  # Placeholder note -> succeeds
  printf '# Safe Note\nUse `<TOKEN>` and `.env.example`.\n' > "$repo/safe.md"
  if bash "$SYNC_SH" --dir "$repo" --no-push -m "docs: safe" >/dev/null 2>&1; then
    pass "secrets: safe note with placeholder succeeds"
  else
    fail "secrets: safe note with placeholder failed"
  fi
}

# 3. Git sync workflows
test_git_sync() {
  local ws="$TMP_ROOT/t_sync"
  init_bare_and_clone "$ws"
  local repo="$ws/local"
  local bare="$ws/remote.git"

  # Commit & push to bare remote
  echo "hello" > "$repo/note1.md"
  bash "$SYNC_SH" --dir "$repo" -m "docs: note1" >/dev/null
  local local_head remote_head
  local_head="$(git -C "$repo" rev-parse HEAD)"
  remote_head="$(git --git-dir="$bare" rev-parse HEAD)"
  assert_eq "$local_head" "$remote_head" "sync: commit & push updates remote"

  # --no-push then clean-worktree run pushes pending commit
  echo "pending" > "$repo/note2.md"
  bash "$SYNC_SH" --dir "$repo" --no-push -m "docs: note2" >/dev/null
  local_head="$(git -C "$repo" rev-parse HEAD)"
  remote_head="$(git --git-dir="$bare" rev-parse HEAD)"
  if [[ "$local_head" != "$remote_head" ]]; then
    pass "sync: --no-push leaves commit local"
  else
    fail "sync: --no-push pushed unexpectedly"
  fi
  bash "$SYNC_SH" --dir "$repo" >/dev/null
  remote_head="$(git --git-dir="$bare" rev-parse HEAD)"
  assert_eq "$local_head" "$remote_head" "sync: clean-worktree run pushes pending commit"

  # --pull pulls remote commits
  local peer="$ws/peer"
  git clone -q "$bare" "$peer"
  git -C "$peer" config user.name "Peer"
  git -C "$peer" config user.email "peer@example.com"
  echo "from peer" > "$peer/peer.md"
  git -C "$peer" add peer.md
  git -C "$peer" commit -q -m "peer note"
  git -C "$peer" push -q
  bash "$SYNC_SH" --dir "$repo" --pull >/dev/null
  if [[ -f "$repo/peer.md" ]]; then
    pass "sync: --pull fetches remote changes"
  else
    fail "sync: --pull did not fetch peer.md"
  fi

  # --file stages only specified file
  echo "target" > "$repo/only.md"
  echo "draft" > "$repo/draft.md"
  bash "$SYNC_SH" --dir "$repo" --file only.md -m "docs: only" >/dev/null
  if [[ -n "$(git -C "$repo" status --porcelain -- draft.md)" && -z "$(git -C "$repo" status --porcelain -- only.md)" ]]; then
    pass "sync: --file commits only target and leaves draft unstaged"
  else
    fail "sync: --file did not isolate staged files"
  fi
  rm -f "$repo/draft.md"

  # Local-only repo (no remote) exits 0 cleanly
  local local_only="$ws/local_only"
  init_git_repo "$local_only"
  echo "offline" > "$local_only/a.md"
  if bash "$SYNC_SH" --dir "$local_only" -m "docs: local" >/dev/null; then
    pass "sync: local-only repo without remote exits 0"
  else
    fail "sync: local-only repo without remote failed"
  fi

  # Subdirectory of parent git repo only stages files inside NOTE_DIR
  local parent="$ws/parent"
  init_git_repo "$parent"
  mkdir -p "$parent/notes" "$parent/src"
  echo "app code" > "$parent/src/app.txt"
  echo "sub note" > "$parent/notes/sub.md"
  bash "$SYNC_SH" --dir "$parent/notes" --no-push -m "docs: sub" >/dev/null
  if [[ -n "$(git -C "$parent" status --porcelain -- src/app.txt)" && -z "$(git -C "$parent" status --porcelain -- notes/sub.md)" ]]; then
    pass "sync: subdirectory NOTE_DIR does not stage parent repo files"
  else
    fail "sync: subdirectory NOTE_DIR leaked into parent repo staging"
  fi
}

# 4. install.sh lifecycle
test_installer() {
  local ws="$TMP_ROOT/t_install"
  mkdir -p "$ws/home/.claude" "$ws/proj" "$ws/src/skills/git-note/scripts"
  cp "$ROOT_DIR/skills/git-note/SKILL.md" "$ws/src/skills/git-note/SKILL.md"
  cp "$SYNC_SH" "$ws/src/skills/git-note/scripts/sync-note.sh"
  echo "stale" > "$ws/src/skills/git-note/old.txt"
  git -C "$ws/src" init -q
  git -C "$ws/src" config user.name "Test"
  git -C "$ws/src" config user.email "test@example.com"
  git -C "$ws/src" add .
  git -C "$ws/src" commit -q -m "v1"

  local notes="$ws/notes"
  local notes2="$ws/notes2"
  init_git_repo "$notes"
  init_git_repo "$notes2"

  # Global install from local git repo
  HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$INSTALL_SH" --install --global --repo "$ws/src" --ref "$(git -C "$ws/src" rev-parse --abbrev-ref HEAD)" --note-dir "$notes" >/dev/null
  if [[ -L "$ws/home/.claude/skills/git-note" && -f "$ws/home/.agents/skills/git-note/.version" ]]; then
    pass "install: global install creates skill and symlink"
  else
    fail "install: global install missing skill or symlink"
  fi

  # Update when already up to date still applies --note-dir
  HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$INSTALL_SH" --update --global --note-dir "$notes2" >/dev/null
  local resolved
  resolved="$(env -u NOTE_REPO_DIR -u SJNOTE_DIR HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$ws/home/.agents/skills/git-note/scripts/sync-note.sh" --resolve)"
  assert_eq "$(cd "$notes2" && pwd -P)" "$resolved" "install: --update applies --note-dir even when up to date"

  # Update from saved REPO/REF cleans stale files
  git -C "$ws/src" rm -q skills/git-note/old.txt
  git -C "$ws/src" commit -q -m "v2 remove old.txt"
  HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$INSTALL_SH" --update --global >/dev/null
  if [[ ! -f "$ws/home/.agents/skills/git-note/old.txt" ]]; then
    pass "install: --update preserves saved repo/ref and cleans stale files"
  else
    fail "install: --update left stale old.txt behind"
  fi

  # Project install preserves unrelated lines in .git-note.env
  printf 'CUSTOM_VAR="keep-me"\nNOTE_REPO_DIR="/old"\n' > "$ws/proj/.git-note.env"
  HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$INSTALL_SH" --install --project "$ws/proj" --from-local "$ws/src" --note-dir "$notes" >/dev/null
  local env_content
  env_content="$(cat "$ws/proj/.git-note.env")"
  assert_contains "$env_content" 'CUSTOM_VAR="keep-me"' "install: write_note_config preserves unrelated lines"

  # Status distinguishes invalid directory error from <not configured>
  printf 'NOTE_REPO_DIR="%s/does-not-exist"\n' "$ws" > "$ws/proj/.git-note.env"
  local status_out
  status_out="$(env -u NOTE_REPO_DIR -u SJNOTE_DIR HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$INSTALL_SH" --status --project "$ws/proj")"
  assert_contains "$status_out" "<error:" "install: --status reports real error instead of <not configured>"

  # Uninstall removes skill & symlinks, preserves config & notes
  HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" bash "$INSTALL_SH" --uninstall --global >/dev/null
  if [[ ! -d "$ws/home/.agents/skills/git-note" && ! -L "$ws/home/.claude/skills/git-note" && -f "$ws/home/.config/git-note/config" ]]; then
    pass "install: --uninstall removes skill & symlinks while preserving config"
  else
    fail "install: --uninstall failed"
  fi
}

# 5. Agent selection & non-interactive flag
test_agent_selection() {
  local ws="$TMP_ROOT/t_agents"
  mkdir -p "$ws/src/skills/git-note/scripts"
  cp "$ROOT_DIR/skills/git-note/SKILL.md" "$ws/src/skills/git-note/SKILL.md"
  cp "$SYNC_SH" "$ws/src/skills/git-note/scripts/sync-note.sh"

  # --agents claude,cursor creates .claude and .cursor even when absent, skips .codex
  local h1="$ws/h1"
  mkdir -p "$h1"
  HOME="$h1" XDG_CONFIG_HOME="$h1/.config" bash "$INSTALL_SH" -y --install --global --from-local "$ws/src" --agents claude,cursor >/dev/null
  if [[ -L "$h1/.claude/skills/git-note" && -L "$h1/.cursor/skills/git-note" && ! -e "$h1/.codex/skills/git-note" ]]; then
    pass "agents: --agents claude,cursor links only claude and cursor"
  else
    fail "agents: --agents claude,cursor unexpected symlinks"
  fi

  # --agents none skips symlinks even when .claude exists
  local h2="$ws/h2"
  mkdir -p "$h2/.claude"
  HOME="$h2" XDG_CONFIG_HOME="$h2/.config" bash "$INSTALL_SH" -y --install --global --from-local "$ws/src" --agents none >/dev/null
  if [[ -d "$h2/.agents/skills/git-note" && ! -e "$h2/.claude/skills/git-note" ]]; then
    pass "agents: --agents none skips extra symlinks"
  else
    fail "agents: --agents none created unexpected symlink"
  fi

  # --agents all links all three
  local h3="$ws/h3"
  mkdir -p "$h3"
  HOME="$h3" XDG_CONFIG_HOME="$h3/.config" bash "$INSTALL_SH" -y --install --global --from-local "$ws/src" --agents all >/dev/null
  if [[ -L "$h3/.gemini/config/skills/git-note" && -L "$h3/.claude/skills/git-note" && -L "$h3/.codex/skills/git-note" && -L "$h3/.cursor/skills/git-note" ]]; then
    pass "agents: --agents all links antigravity, claude, codex, and cursor"
  else
    fail "agents: --agents all missing symlinks"
  fi

  # Invalid --agents exits non-zero
  if HOME="$h3" XDG_CONFIG_HOME="$h3/.config" bash "$INSTALL_SH" -y --agents foo --from-local "$ws/src" >/dev/null 2>&1; then
    fail "agents: invalid --agents foo should fail"
  else
    pass "agents: invalid --agents foo rejected"
  fi

  # Global scope: all new/3-level agents resolve cleanly (using agy alias for antigravity)
  local h4="$ws/h4"
  mkdir -p "$h4"
  HOME="$h4" XDG_CONFIG_HOME="$h4/.config" bash "$INSTALL_SH" -y --install --global --from-local "$ws/src" --agents agy,claude,cursor,opencode,pi,hermes,openclaw,windsurf,copilot,cline,roo,kilo,amp,goose,kiro,droid,augment,trae >/dev/null
  if [[ -f "$h4/.gemini/config/skills/git-note/SKILL.md" && \
        -f "$h4/.config/opencode/skills/git-note/SKILL.md" && \
        -f "$h4/.pi/agent/skills/git-note/SKILL.md" && \
        -f "$h4/.hermes/skills/git-note/SKILL.md" && \
        -f "$h4/.openclaw/skills/git-note/SKILL.md" && \
        -f "$h4/.codeium/windsurf/skills/git-note/SKILL.md" && \
        -f "$h4/.copilot/skills/git-note/SKILL.md" && \
        -f "$h4/.cline/skills/git-note/SKILL.md" && \
        -f "$h4/.roo/skills/git-note/SKILL.md" && \
        -f "$h4/.kilocode/skills/git-note/SKILL.md" && \
        -f "$h4/.config/amp/skills/git-note/SKILL.md" && \
        -f "$h4/.config/goose/skills/git-note/SKILL.md" && \
        -f "$h4/.kiro/skills/git-note/SKILL.md" && \
        -f "$h4/.factory/skills/git-note/SKILL.md" && \
        -f "$h4/.augment/skills/git-note/SKILL.md" && \
        -f "$h4/.trae/skills/git-note/SKILL.md" ]]; then
    pass "agents: global symlinks for all supported agents resolve"
  else
    fail "agents: one or more global symlinks failed to resolve"
  fi

  # Project scope: antigravity, opencode, pi, hermes, openclaw, windsurf, copilot, kilo, amp, goose, kiro, droid, augment resolve cleanly
  local proj="$ws/proj"
  mkdir -p "$proj"
  HOME="$h4" XDG_CONFIG_HOME="$h4/.config" bash "$INSTALL_SH" -y --install --project "$proj" --from-local "$ws/src" --agents antigravity,opencode,pi,hermes,openclaw,windsurf,copilot,kilo,amp,goose,kiro,droid,augment >/dev/null
  if [[ -f "$proj/.agent/skills/git-note/SKILL.md" && \
        -f "$proj/.opencode/skills/git-note/SKILL.md" && \
        -f "$proj/.pi/skills/git-note/SKILL.md" && \
        -f "$proj/.hermes/skills/git-note/SKILL.md" && \
        -f "$proj/.openclaw/skills/git-note/SKILL.md" && \
        -f "$proj/.windsurf/skills/git-note/SKILL.md" && \
        -f "$proj/.github/skills/git-note/SKILL.md" && \
        -f "$proj/.kilocode/skills/git-note/SKILL.md" && \
        -f "$proj/.amp/skills/git-note/SKILL.md" && \
        -f "$proj/.goose/skills/git-note/SKILL.md" && \
        -f "$proj/.kiro/skills/git-note/SKILL.md" && \
        -f "$proj/.factory/skills/git-note/SKILL.md" && \
        -f "$proj/.augment/skills/git-note/SKILL.md" ]]; then
    pass "agents: project symlinks for all supported agents resolve"
  else
    fail "agents: project symlinks failed to resolve"
  fi

  # Selective uninstall removes only selected symlinks and keeps core & others
  HOME="$h4" XDG_CONFIG_HOME="$h4/.config" bash "$INSTALL_SH" -y --uninstall --global --agents antigravity,claude,opencode,pi >/dev/null
  if [[ ! -L "$h4/.gemini/config/skills/git-note" && ! -L "$h4/.claude/skills/git-note" && ! -L "$h4/.config/opencode/skills/git-note" && ! -L "$h4/.pi/agent/skills/git-note" && \
        -L "$h4/.cursor/skills/git-note" && -L "$h4/.hermes/skills/git-note" && -d "$h4/.agents/skills/git-note" ]]; then
    pass "agents: selective --uninstall removes only antigravity, claude, opencode & pi, keeps cursor, hermes & core"
  else
    fail "agents: selective --uninstall did not preserve expected files"
  fi

  # Full uninstall removes remaining symlinks and core directory
  HOME="$h4" XDG_CONFIG_HOME="$h4/.config" bash "$INSTALL_SH" -y --uninstall --global >/dev/null
  if [[ ! -L "$h4/.cursor/skills/git-note" && ! -L "$h4/.codeium/windsurf/skills/git-note" && ! -d "$h4/.agents/skills/git-note" ]]; then
    pass "agents: full --uninstall removes all remaining symlinks and core directory"
  else
    fail "agents: full --uninstall left files behind"
  fi
}

# 6. npx / bin/cli.js entrypoint
test_npx_cli() {
  if ! command -v node >/dev/null 2>&1; then
    return 0
  fi
  local ws="$TMP_ROOT/t_npx"
  mkdir -p "$ws/home"
  HOME="$ws/home" XDG_CONFIG_HOME="$ws/home/.config" node "$ROOT_DIR/bin/cli.js" -y --global --agents claude >/dev/null
  if [[ -f "$ws/home/.agents/skills/git-note/SKILL.md" && -L "$ws/home/.claude/skills/git-note" ]]; then
    pass "npx: bin/cli.js installs skill and claude symlink"
  else
    fail "npx: bin/cli.js failed to install"
  fi
}

test_resolution
test_secret_scanning
test_git_sync
test_installer
test_agent_selection
test_npx_cli

echo "----------------------------------------"
printf 'Total: %d passed, %d failed\n' "$PASS_COUNT" "$FAIL_COUNT"
if [[ "$FAIL_COUNT" -ne 0 ]]; then
  exit 1
fi
