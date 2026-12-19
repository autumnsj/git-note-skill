#!/usr/bin/env bash
set -euo pipefail

SKILL_NAME="git-note"
DEFAULT_REPO="https://github.com/autumnsj/git-note-skill.git"
DEFAULT_REF="main"
ALL_AGENTS="antigravity claude codex cursor opencode pi hermes openclaw windsurf copilot cline roo kilo amp goose kiro droid augment trae"

ACTION="install"
SCOPE="global"
PROJECT_DIR="."
NOTE_DIR=""
AGENTS_OPT="auto"
REPO_URL="$DEFAULT_REPO"
REF="$DEFAULT_REF"

ACTION_EXPLICIT=0
SCOPE_EXPLICIT=0
NOTE_DIR_EXPLICIT=0
AGENTS_EXPLICIT=0
REPO_EXPLICIT=0
REF_EXPLICIT=0
FORCE_INTERACTIVE=0
NON_INTERACTIVE=0

FROM_LOCAL=""
TMP_DIR=""

cleanup() {
  if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then
    rm -rf "$TMP_DIR"
  fi
}
trap cleanup EXIT

usage() {
  cat <<'EOF'
Usage: install.sh [ACTION] [SCOPE] [OPTIONS]

Install, update, inspect, or uninstall the git-note skill.
Running with no arguments in a terminal launches the interactive wizard.

Actions:
  --install              Install the skill (default)
  --update               Update an existing installation (preserves your config)
  --uninstall            Remove the skill and its symlinks (or only selected --agents)
  --status               Show installation status, version, symlinks, and note repo

Scope:
  --global               Install into ~/.agents/skills/git-note (default)
  --project [dir]        Install into <dir>/.agents/skills/git-note (default: .)

Options:
  -i, --interactive      Force interactive wizard mode
  -y, --yes              Non-interactive mode (never prompt)
  --agents <spec>        Agent symlinks: auto (default), all, none, or comma-separated list:
                         antigravity, claude, codex, cursor, opencode, pi, hermes, openclaw,
                         windsurf, copilot, cline, roo, kilo, amp, goose, kiro, droid, augment, trae
                         With --uninstall, specifying agents removes only those symlinks and
                         preserves the core .agents/skills/git-note directory.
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
      ACTION_EXPLICIT=1
      shift
      ;;
    --update)
      ACTION="update"
      ACTION_EXPLICIT=1
      shift
      ;;
    --uninstall)
      ACTION="uninstall"
      ACTION_EXPLICIT=1
      shift
      ;;
    --status)
      ACTION="status"
      ACTION_EXPLICIT=1
      shift
      ;;
    --global)
      SCOPE="global"
      SCOPE_EXPLICIT=1
      shift
      ;;
    --project)
      SCOPE="project"
      SCOPE_EXPLICIT=1
      if [[ $# -ge 2 && "$2" != -* ]]; then
        PROJECT_DIR="$2"
        shift 2
      else
        PROJECT_DIR="."
        shift
      fi
      ;;
    -i|--interactive)
      FORCE_INTERACTIVE=1
      shift
      ;;
    -y|--yes)
      NON_INTERACTIVE=1
      shift
      ;;
    --agents)
      if [[ $# -lt 2 ]]; then
        echo "Error: --agents requires a value (auto, all, none, or agent list)." >&2
        exit 1
      fi
      AGENTS_OPT="$2"
      AGENTS_EXPLICIT=1
      shift 2
      ;;
    --note-dir)
      if [[ $# -lt 2 ]]; then
        echo "Error: --note-dir requires a path." >&2
        exit 1
      fi
      NOTE_DIR="$2"
      NOTE_DIR_EXPLICIT=1
      shift 2
      ;;
    --repo)
      if [[ $# -lt 2 ]]; then
        echo "Error: --repo requires a URL." >&2
        exit 1
      fi
      REPO_URL="$2"
      REPO_EXPLICIT=1
      shift 2
      ;;
    --ref)
      if [[ $# -lt 2 ]]; then
        echo "Error: --ref requires a branch or tag." >&2
        exit 1
      fi
      REF="$2"
      REF_EXPLICIT=1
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

to_lower() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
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

agent_display_name() {
  case "$1" in
    antigravity) printf 'Antigravity' ;;
    claude)      printf 'Claude Code' ;;
    codex)    printf 'Codex' ;;
    cursor)   printf 'Cursor' ;;
    opencode) printf 'OpenCode' ;;
    pi)       printf 'Pi' ;;
    hermes)   printf 'Hermes' ;;
    openclaw) printf 'OpenClaw' ;;
    windsurf) printf 'Windsurf' ;;
    copilot)  printf 'GitHub Copilot' ;;
    cline)    printf 'Cline' ;;
    roo)      printf 'Roo Code' ;;
    kilo)     printf 'Kilo Code' ;;
    amp)      printf 'Amp' ;;
    goose)    printf 'Goose' ;;
    kiro)     printf 'Kiro' ;;
    droid)    printf 'Factory Droid' ;;
    augment)  printf 'Augment' ;;
    trae)     printf 'Trae' ;;
    *)        printf '%s' "$1" ;;
  esac
}

agent_detect_dir() {
  local id="$1"
  if [[ "$SCOPE" == "global" ]]; then
    case "$id" in
      antigravity) printf '%s/.gemini/config' "$BASE_DIR" ;;
      opencode)    printf '%s/opencode' "${XDG_CONFIG_HOME:-$HOME/.config}" ;;
      amp)      printf '%s/amp' "${XDG_CONFIG_HOME:-$HOME/.config}" ;;
      goose)    printf '%s/goose' "${XDG_CONFIG_HOME:-$HOME/.config}" ;;
      pi)       printf '%s/.pi/agent' "$BASE_DIR" ;;
      hermes)   printf '%s' "${HERMES_HOME:-$HOME/.hermes}" ;;
      windsurf) printf '%s/.codeium/windsurf' "$BASE_DIR" ;;
      copilot)  printf '%s/.copilot' "$BASE_DIR" ;;
      kilo)     printf '%s/.kilocode' "$BASE_DIR" ;;
      droid)    printf '%s/.factory' "$BASE_DIR" ;;
      *)        printf '%s/.%s' "$BASE_DIR" "$id" ;;
    esac
  else
    case "$id" in
      antigravity) printf '%s/.agent' "$BASE_DIR" ;;
      copilot)     printf '%s/.github' "$BASE_DIR" ;;
      kilo)    printf '%s/.kilocode' "$BASE_DIR" ;;
      droid)   printf '%s/.factory' "$BASE_DIR" ;;
      *)       printf '%s/.%s' "$BASE_DIR" "$id" ;;
    esac
  fi
}

agent_skills_dir() {
  printf '%s/skills' "$(agent_detect_dir "$1")"
}

agent_symlink_target() {
  local id="$1"
  if [[ "$SCOPE" == "project" ]]; then
    printf '../../.agents/skills/%s' "$SKILL_NAME"
    return 0
  fi
  case "$id" in
    antigravity|pi|windsurf)
      printf '../../../.agents/skills/%s' "$SKILL_NAME"
      ;;
    opencode|amp|goose)
      local xdg="${XDG_CONFIG_HOME:-$HOME/.config}"
      if [[ "$xdg" == "$HOME/.config" ]]; then
        printf '../../../.agents/skills/%s' "$SKILL_NAME"
      else
        printf '%s' "$TARGET_DIR"
      fi
      ;;
    hermes)
      local hh="${HERMES_HOME:-$HOME/.hermes}"
      if [[ "$hh" == "$HOME/.hermes" ]]; then
        printf '../../.agents/skills/%s' "$SKILL_NAME"
      else
        printf '%s' "$TARGET_DIR"
      fi
      ;;
    *)
      printf '../../.agents/skills/%s' "$SKILL_NAME"
      ;;
  esac
}

map_agent_name() {
  case "$1" in
    antigravity|agy)        printf 'antigravity' ;;
    claude|claude-code)     printf 'claude' ;;
    codex)                  printf 'codex' ;;
    cursor)                 printf 'cursor' ;;
    opencode|open-code)     printf 'opencode' ;;
    pi|pi-coding-agent)     printf 'pi' ;;
    hermes|hermes-agent)    printf 'hermes' ;;
    openclaw)               printf 'openclaw' ;;
    windsurf)               printf 'windsurf' ;;
    copilot|github-copilot) printf 'copilot' ;;
    cline)                  printf 'cline' ;;
    roo|roo-code)           printf 'roo' ;;
    kilo|kilocode|kilo-code) printf 'kilo' ;;
    amp)                    printf 'amp' ;;
    goose)                  printf 'goose' ;;
    kiro|kiro-cli)          printf 'kiro' ;;
    droid|factory|factory-droid) printf 'droid' ;;
    augment|auggie)         printf 'augment' ;;
    trae)                   printf 'trae' ;;
    *)                      return 1 ;;
  esac
}

validate_agents_opt() {
  local lower
  lower="$(to_lower "$AGENTS_OPT")"
  case "$lower" in
    auto|all|none)
      AGENTS_OPT="$lower"
      return 0
      ;;
  esac

  local normalized="" token mapped
  local old_ifs="$IFS"
  IFS=','
  for token in $lower; do
    token="${token#"${token%%[![:space:]]*}"}"
    token="${token%"${token##*[![:space:]]}"}"
    [[ -n "$token" ]] || continue
    if ! mapped="$(map_agent_name "$token")"; then
      IFS="$old_ifs"
      echo "Error: unknown agent '$token' in --agents (valid: auto, all, none, $ALL_AGENTS)." >&2
      exit 1
    fi
    if [[ -z "$normalized" ]]; then
      normalized="$mapped"
    elif [[ ",$normalized," != *",$mapped,"* ]]; then
      normalized="$normalized,$mapped"
    fi
  done
  IFS="$old_ifs"

  if [[ -z "$normalized" ]]; then
    AGENTS_OPT="none"
  else
    AGENTS_OPT="$normalized"
  fi
}

resolve_scope_paths() {
  if [[ "$SCOPE" == "global" ]]; then
    BASE_DIR="$HOME"
    CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/git-note/config"
  else
    PROJECT_DIR="$(expand_tilde "$PROJECT_DIR")"
    if [[ ! -d "$PROJECT_DIR" ]]; then
      echo "Error: project directory does not exist: $PROJECT_DIR" >&2
      exit 1
    fi
    BASE_DIR="$(cd "$PROJECT_DIR" && pwd -P)"
    CONFIG_FILE="$BASE_DIR/.git-note.env"
  fi
  TARGET_DIR="$BASE_DIR/.agents/skills/$SKILL_NAME"
}

read_existing_note_dir() {
  local cfg="$1"
  if [[ -f "$cfg" ]]; then
    local line val=""
    line=$(tr -d '\r' < "$cfg" | grep -E '^[[:space:]]*(export[[:space:]]+)?(NOTE_REPO_DIR|SJNOTE_DIR)=' | tail -n 1 || true)
    if [[ -n "$line" ]]; then
      val="${line#*=}"
      val="${val%\"}"
      val="${val#\"}"
      val="${val%\'}"
      val="${val#\'}"
      printf '%s' "$val"
      return 0
    fi
  fi
  if [[ -n "${NOTE_REPO_DIR:-}" ]]; then
    printf '%s' "$NOTE_REPO_DIR"
    return 0
  fi
  if [[ -n "${SJNOTE_DIR:-}" ]]; then
    printf '%s' "$SJNOTE_DIR"
    return 0
  fi
  return 1
}

prompt_tty() {
  local prompt_text="$1"
  local reply=""
  printf '%s' "$prompt_text" >/dev/tty
  IFS= read -r reply </dev/tty || reply=""
  printf '%s' "$reply"
}

tty_println() {
  printf '%s\n' "$1" >/dev/tty
}

parse_wizard_agent_selection() {
  local raw="$1"
  local allow_none="$2"
  local lower
  lower="$(to_lower "$raw")"

  if [[ -z "$lower" ]]; then
    printf 'auto'
    return 0
  fi
  if [[ "$lower" == "a" || "$lower" == "all" ]]; then
    printf 'all'
    return 0
  fi
  if [[ "$allow_none" -eq 1 && ( "$lower" == "n" || "$lower" == "none" ) ]]; then
    printf 'none'
    return 0
  fi

  local parsed="" tok mapped
  lower="${lower//,/ }"
  for tok in $lower; do
    case "$tok" in
      1)  mapped="antigravity" ;;
      2)  mapped="claude" ;;
      3)  mapped="codex" ;;
      4)  mapped="cursor" ;;
      5)  mapped="opencode" ;;
      6)  mapped="pi" ;;
      7)  mapped="hermes" ;;
      8)  mapped="openclaw" ;;
      9)  mapped="windsurf" ;;
      10) mapped="copilot" ;;
      11) mapped="cline" ;;
      12) mapped="roo" ;;
      13) mapped="kilo" ;;
      14) mapped="amp" ;;
      15) mapped="goose" ;;
      16) mapped="kiro" ;;
      17) mapped="droid" ;;
      18) mapped="augment" ;;
      19) mapped="trae" ;;
      *)
        if ! mapped="$(map_agent_name "$tok")"; then
          return 1
        fi
        ;;
    esac
    if [[ -z "$parsed" ]]; then
      parsed="$mapped"
    elif [[ ",$parsed," != *",$mapped,"* ]]; then
      parsed="$parsed,$mapped"
    fi
  done

  [[ -n "$parsed" ]] || return 1
  printf '%s' "$parsed"
}

run_interactive_wizard() {
  if [[ ! -r /dev/tty || ! -w /dev/tty ]]; then
    echo "Error: interactive mode requires a TTY (/dev/tty)." >&2
    exit 1
  fi

  tty_println ""
  tty_println "=== git-note-skill 安装向导 ==="

  # 1. Action
  if [[ "$ACTION_EXPLICIT" -eq 0 ]]; then
    tty_println ""
    tty_println "请选择操作:"
    tty_println "  1) install   安装 (默认)"
    tty_println "  2) update    更新"
    tty_println "  3) status    查看状态"
    tty_println "  4) uninstall 卸载"
    while true; do
      local act_choice
      act_choice="$(to_lower "$(prompt_tty "输入编号 [1-4，默认 1]: ")")"
      case "$act_choice" in
        ""|1|install) ACTION="install"; break ;;
        2|update)     ACTION="update"; break ;;
        3|status)     ACTION="status"; break ;;
        4|uninstall)  ACTION="uninstall"; break ;;
        *) tty_println "无效选项，请输入 1-4。" ;;
      esac
    done
  fi

  # 2. Scope
  if [[ "$SCOPE_EXPLICIT" -eq 0 ]]; then
    tty_println ""
    tty_println "请选择范围:"
    tty_println "  1) global   全局 (~/.agents/skills/git-note) (默认)"
    tty_println "  2) project  当前/指定项目 (<dir>/.agents/skills/git-note)"
    while true; do
      local scope_choice
      scope_choice="$(to_lower "$(prompt_tty "输入编号 [1-2，默认 1]: ")")"
      case "$scope_choice" in
        ""|1|global)
          SCOPE="global"
          break
          ;;
        2|project)
          SCOPE="project"
          while true; do
            local pdir
            pdir="$(prompt_tty "请输入项目目录 [默认 .]: ")"
            [[ -n "$pdir" ]] || pdir="."
            pdir="$(expand_tilde "$pdir")"
            if [[ -d "$pdir" ]]; then
              PROJECT_DIR="$pdir"
              break
            fi
            tty_println "目录不存在: $pdir，请重新输入。"
          done
          break
          ;;
        *) tty_println "无效选项，请输入 1 或 2。" ;;
      esac
    done
  fi

  resolve_scope_paths

  if [[ "$ACTION" == "install" || "$ACTION" == "update" ]]; then
    # 3. Agents selection (install / update)
    if [[ "$AGENTS_EXPLICIT" -eq 0 ]]; then
      tty_println ""
      tty_println "标准目录 $TARGET_DIR 将始终安装（通用 Agent 标准路径）。"
      tty_println "请选择需要额外创建软链接的智能体（可多选，逗号或空格分隔）:"
      local idx=1 id detect_dir link_dir status_tag
      for id in $ALL_AGENTS; do
        detect_dir="$(agent_detect_dir "$id")"
        link_dir="$(agent_skills_dir "$id")/$SKILL_NAME"
        if [[ -d "$detect_dir" ]]; then
          status_tag="已检测到"
        else
          status_tag="未检测到"
        fi
        printf '  %2d) %-15s (%s) [%s]\n' "$idx" "$(agent_display_name "$id")" "$link_dir" "$status_tag" >/dev/tty
        idx=$((idx + 1))
      done
      tty_println "  直接回车 = 自动链接已检测到的；a = 全部创建；n = 跳过额外软链"

      while true; do
        local ag_input sel
        ag_input="$(prompt_tty "选择 [例如 1,3,4 / a / n，默认 auto]: ")"
        if sel="$(parse_wizard_agent_selection "$ag_input" 1)"; then
          AGENTS_OPT="$sel"
          break
        fi
        tty_println "无法识别的选项，请输入 1-19、智能体名称、a 或 n。"
      done
    fi

    # 4. Note repository directory
    if [[ "$NOTE_DIR_EXPLICIT" -eq 0 ]]; then
      local existing_note=""
      existing_note="$(read_existing_note_dir "$CONFIG_FILE" || true)"
      tty_println ""
      if [[ -n "$existing_note" ]]; then
        tty_println "当前已检测到的笔记仓库路径: $existing_note"
      fi
      local note_prompt="" note_in="" confirm_dir="" confirm_git=""
      while true; do
        if [[ -n "$existing_note" ]]; then
          note_prompt="请输入笔记 Git 仓库路径（支持 ~，直接回车沿用当前配置）: "
        else
          note_prompt="请输入笔记 Git 仓库路径（支持 ~，直接回车暂不配置）: "
        fi
        note_in="$(prompt_tty "$note_prompt")"
        if [[ -z "$note_in" ]]; then
          NOTE_DIR=""
          break
        fi
        note_in="$(expand_tilde "$note_in")"
        if [[ ! -d "$note_in" ]]; then
          confirm_dir="$(to_lower "$(prompt_tty "目录尚不存在 ($note_in)，仍要写入配置吗? [y/N]: ")")"
          if [[ "$confirm_dir" == "y" || "$confirm_dir" == "yes" ]]; then
            NOTE_DIR="$note_in"
            break
          fi
          continue
        fi
        if command -v git >/dev/null 2>&1 && ! git -C "$note_in" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
          confirm_git="$(to_lower "$(prompt_tty "该目录还不是 Git 仓库 ($note_in)，仍要写入配置吗? [y/N]: ")")"
          if [[ "$confirm_git" == "y" || "$confirm_git" == "yes" ]]; then
            NOTE_DIR="$note_in"
            break
          fi
          continue
        fi
        NOTE_DIR="$note_in"
        break
      done
    fi
  elif [[ "$ACTION" == "uninstall" && "$AGENTS_EXPLICIT" -eq 0 ]]; then
    # 3. Agents selection (uninstall)
    tty_println ""
    tty_println "请选择要卸载的智能体（可多选，逗号或空格分隔）:"
    local idx=1 id lp status_tag
    for id in $ALL_AGENTS; do
      lp="$(agent_skills_dir "$id")/$SKILL_NAME"
      if [[ -L "$lp" ]]; then
        status_tag="已链接"
      elif [[ -d "$lp" ]]; then
        status_tag="真实目录"
      else
        status_tag="未链接"
      fi
      printf '  %2d) %-15s (%s) [%s]\n' "$idx" "$(agent_display_name "$id")" "$lp" "$status_tag" >/dev/tty
      idx=$((idx + 1))
    done
    tty_println "  直接回车 或 a = 全部卸载（移除所有软链并删除核心目录 $TARGET_DIR）"
    tty_println "  输入编号/名称（如 1,4）= 仅移除所选智能体软链，保留核心目录"

    while true; do
      local un_input sel
      un_input="$(prompt_tty "选择 [例如 1,4 或 a，默认全部卸载]: ")"
      if sel="$(parse_wizard_agent_selection "$un_input" 0)"; then
        if [[ "$sel" == "auto" || "$sel" == "all" ]]; then
          AGENTS_OPT="all"
        else
          AGENTS_OPT="$sel"
          AGENTS_EXPLICIT=1
        fi
        break
      fi
      tty_println "无法识别的选项，请输入 1-19、智能体名称或 a。"
    done
  fi

  # 5. Summary & confirmation
  tty_println ""
  tty_println "--- 执行确认 ---"
  tty_println "操作:     $ACTION"
  tty_println "范围:     $SCOPE ($BASE_DIR)"
  tty_println "核心目录: $TARGET_DIR"
  if [[ "$ACTION" == "install" || "$ACTION" == "update" ]]; then
    tty_println "智能体:   $AGENTS_OPT"
    if [[ -n "$NOTE_DIR" ]]; then
      tty_println "笔记仓库: $NOTE_DIR"
    else
      tty_println "笔记仓库: (保持现有配置/不修改)"
    fi
    if [[ -n "$FROM_LOCAL" ]]; then
      tty_println "来源:     本地 $FROM_LOCAL"
    else
      tty_println "来源:     $REPO_URL ($REF)"
    fi
  elif [[ "$ACTION" == "uninstall" ]]; then
    if [[ "$AGENTS_EXPLICIT" -eq 1 && "$AGENTS_OPT" != "all" && "$AGENTS_OPT" != "auto" ]]; then
      tty_println "卸载模式: 仅移除所选智能体软链 ($AGENTS_OPT)，保留核心目录"
    else
      tty_println "卸载模式: 全部卸载（移除所有软链并删除核心目录；保留配置与笔记仓库）"
    fi
  fi

  local go
  go="$(to_lower "$(prompt_tty "确认执行? [Y/n]: ")")"
  if [[ "$go" == "n" || "$go" == "no" ]]; then
    tty_println "已取消。"
    exit 0
  fi
  tty_println ""
}

ensure_symlinks() {
  local targets=()
  local id
  case "$AGENTS_OPT" in
    none)
      return 0
      ;;
    auto)
      for id in $ALL_AGENTS; do
        if [[ -d "$(agent_detect_dir "$id")" ]]; then
          targets+=("$id")
        fi
      done
      ;;
    all)
      for id in $ALL_AGENTS; do
        targets+=("$id")
      done
      ;;
    *)
      local old_ifs="$IFS" token
      IFS=','
      for token in $AGENTS_OPT; do
        [[ -n "$token" ]] || continue
        targets+=("$token")
      done
      IFS="$old_ifs"
      ;;
  esac

  [[ ${#targets[@]} -gt 0 ]] || return 0

  for id in "${targets[@]}"; do
    local skills_dir link_path link_target
    skills_dir="$(agent_skills_dir "$id")"
    mkdir -p "$skills_dir"
    link_path="$skills_dir/$SKILL_NAME"
    link_target="$(agent_symlink_target "$id")"
    if [[ -d "$link_path" && ! -L "$link_path" ]]; then
      echo "Warning: $link_path is a real directory, skipping symlink." >&2
    else
      ln -sfn "$link_target" "$link_path"
      echo "Linked ($(agent_display_name "$id")): $link_path -> $link_target"
    fi
  done
}

remove_symlinks() {
  local targets=()
  local id
  if [[ "$AGENTS_EXPLICIT" -eq 1 && "$AGENTS_OPT" != "all" && "$AGENTS_OPT" != "auto" && "$AGENTS_OPT" != "none" ]]; then
    local old_ifs="$IFS" token
    IFS=','
    for token in $AGENTS_OPT; do
      [[ -n "$token" ]] || continue
      targets+=("$token")
    done
    IFS="$old_ifs"
  else
    for id in $ALL_AGENTS; do
      targets+=("$id")
    done
  fi

  [[ ${#targets[@]} -gt 0 ]] || return 0

  for id in "${targets[@]}"; do
    local link_path
    link_path="$(agent_skills_dir "$id")/$SKILL_NAME"
    if [[ -L "$link_path" ]]; then
      rm -f "$link_path"
      echo "Removed symlink ($(agent_display_name "$id")): $link_path"
    fi
  done
}

write_note_config() {
  [[ -n "$NOTE_DIR" ]] || return 0
  local abs_note
  abs_note="$(expand_tilde "$NOTE_DIR")"

  if [[ ! -d "$abs_note" ]]; then
    echo "Warning: note directory does not exist yet: $abs_note" >&2
  else
    abs_note="$(cd "$abs_note" && pwd -P)"
    if command -v git >/dev/null 2>&1 && ! git -C "$abs_note" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
      echo "Warning: $abs_note is not a git repository yet." >&2
    fi
  fi

  local cfg_dir
  cfg_dir="$(dirname "$CONFIG_FILE")"
  mkdir -p "$cfg_dir"

  if [[ -f "$CONFIG_FILE" ]]; then
    local tmp_cfg
    tmp_cfg="$(mktemp "$cfg_dir/.git-note-cfg.XXXXXX")"
    awk -v new_val="$abs_note" '
      BEGIN { replaced = 0 }
      /^[[:space:]]*(export[[:space:]]+)?NOTE_REPO_DIR=/ {
        if (!replaced) {
          printf "NOTE_REPO_DIR=\"%s\"\n", new_val
          replaced = 1
        }
        next
      }
      { print }
      END {
        if (!replaced) {
          printf "NOTE_REPO_DIR=\"%s\"\n", new_val
        }
      }
    ' "$CONFIG_FILE" > "$tmp_cfg"
    mv "$tmp_cfg" "$CONFIG_FILE"
  else
    printf 'NOTE_REPO_DIR="%s"\n' "$abs_note" > "$CONFIG_FILE"
  fi

  echo "Configured note repository in $CONFIG_FILE: $abs_note"

  if [[ "$SCOPE" == "project" ]]; then
    local gitignore="$BASE_DIR/.gitignore"
    if [[ ! -f "$gitignore" ]] || ! grep -qxF '.git-note.env' "$gitignore"; then
      echo "Tip: consider adding '.git-note.env' to $gitignore to avoid committing local paths."
    fi
  fi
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
    if ! command -v git >/dev/null 2>&1; then
      echo "Error: git is required to clone $REPO_URL." >&2
      exit 1
    fi
    local clone_err=""
    if ! clone_err="$(git clone --depth 1 --branch "$REF" "$REPO_URL" "$tmp_dir" 2>&1)"; then
      echo "Error: failed to clone $REPO_URL (ref: $REF):" >&2
      printf '%s\n' "$clone_err" >&2
      exit 1
    fi
  fi

  if [[ ! -f "$tmp_dir/skills/$SKILL_NAME/SKILL.md" ]]; then
    echo "Error: skills/$SKILL_NAME/SKILL.md not found in source." >&2
    exit 1
  fi

  if command -v git >/dev/null 2>&1 && git -C "$tmp_dir" rev-parse HEAD >/dev/null 2>&1; then
    SRC_COMMIT="$(git -C "$tmp_dir" rev-parse HEAD)"
  elif [[ -f "$tmp_dir/package.json" ]]; then
    local pkg_ver
    pkg_ver="$(grep -E '"version"[[:space:]]*:' "$tmp_dir/package.json" | head -n 1 | sed -E 's/.*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/' || true)"
    if [[ -n "$pkg_ver" ]]; then
      SRC_COMMIT="npm-$pkg_ver"
    else
      SRC_COMMIT="local"
    fi
  else
    SRC_COMMIT="local"
  fi
}

install_files() {
  local src_dir="$1"
  rm -rf "$TARGET_DIR"
  mkdir -p "$TARGET_DIR"
  cp -R "$src_dir/skills/$SKILL_NAME/." "$TARGET_DIR/"
  if [[ -d "$TARGET_DIR/scripts" ]]; then
    find "$TARGET_DIR/scripts" -maxdepth 1 -name '*.sh' -exec chmod +x {} +
  fi

  cat > "$TARGET_DIR/.version" <<EOF
COMMIT=$SRC_COMMIT
REF=$REF
REPO=$REPO_URL
UPDATED_AT=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
EOF
}

read_version_field() {
  local file="$1"
  local key="$2"
  grep -E "^${key}=" "$file" | head -n 1 | cut -d= -f2- || true
}

format_ver() {
  local v="$1"
  if [[ "$v" == npm-* || "$v" == "local" || -z "$v" ]]; then
    printf '%s' "$v"
  else
    printf '%s' "${v:0:7}"
  fi
}

do_install() {
  TMP_DIR="$(mktemp -d)"

  fetch_source "$TMP_DIR"
  install_files "$TMP_DIR"
  ensure_symlinks
  write_note_config

  echo "Installed $SKILL_NAME ($SCOPE) at $TARGET_DIR [$(format_ver "$SRC_COMMIT")]"
}

do_update() {
  if [[ ! -d "$TARGET_DIR" ]]; then
    echo "Error: $SKILL_NAME is not installed in $SCOPE scope ($TARGET_DIR). Run --install first." >&2
    exit 1
  fi

  local old_commit=""
  if [[ -f "$TARGET_DIR/.version" ]]; then
    old_commit="$(read_version_field "$TARGET_DIR/.version" "COMMIT")"
    if [[ "$REPO_EXPLICIT" -eq 0 ]]; then
      local saved_repo
      saved_repo="$(read_version_field "$TARGET_DIR/.version" "REPO")"
      [[ -n "$saved_repo" ]] && REPO_URL="$saved_repo"
    fi
    if [[ "$REF_EXPLICIT" -eq 0 ]]; then
      local saved_ref
      saved_ref="$(read_version_field "$TARGET_DIR/.version" "REF")"
      [[ -n "$saved_ref" ]] && REF="$saved_ref"
    fi
  fi

  TMP_DIR="$(mktemp -d)"

  fetch_source "$TMP_DIR"
  if [[ -n "$old_commit" && "$old_commit" == "$SRC_COMMIT" && "$SRC_COMMIT" != "local" ]]; then
    ensure_symlinks
    write_note_config
    echo "Already up to date ($(format_ver "$SRC_COMMIT"))."
    return 0
  fi

  install_files "$TMP_DIR"
  ensure_symlinks
  write_note_config
  echo "Updated $SKILL_NAME ($SCOPE): $(format_ver "$old_commit") -> $(format_ver "$SRC_COMMIT") (config preserved)"
}

do_uninstall() {
  remove_symlinks
  if [[ "$AGENTS_EXPLICIT" -eq 1 && "$AGENTS_OPT" != "all" && "$AGENTS_OPT" != "auto" ]]; then
    echo "Preserved core skill directory: $TARGET_DIR (removed selected agent symlinks only)."
  else
    if [[ -d "$TARGET_DIR" ]]; then
      rm -rf "$TARGET_DIR"
      echo "Removed skill directory: $TARGET_DIR"
    else
      echo "Skill not installed at $TARGET_DIR."
    fi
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
    local id
    for id in $ALL_AGENTS; do
      local lp
      lp="$(agent_skills_dir "$id")/$SKILL_NAME"
      if [[ -L "$lp" ]]; then
        echo "Symlink:     $lp -> $(readlink "$lp")"
      fi
    done
    local sync_sh="$TARGET_DIR/scripts/sync-note.sh"
    if [[ -x "$sync_sh" ]]; then
      local resolved="" err_file err_msg=""
      err_file="$(mktemp)"
      if resolved="$(cd "$BASE_DIR" && bash "$sync_sh" --resolve 2>"$err_file")"; then
        echo "Note repo:   $resolved"
      else
        err_msg="$(head -n 1 "$err_file" || true)"
        err_msg="${err_msg#Error: }"
        if [[ "$err_msg" == *"not configured"* || -z "$err_msg" ]]; then
          echo "Note repo:   <not configured>"
        else
          echo "Note repo:   <error: $err_msg>"
        fi
      fi
      rm -f "$err_file"
    fi
  else
    echo "Installed:   no"
  fi
}

validate_agents_opt

SHOULD_INTERACT=0
if [[ "$NON_INTERACTIVE" -eq 0 ]]; then
  if [[ "$FORCE_INTERACTIVE" -eq 1 ]]; then
    SHOULD_INTERACT=1
  elif [[ "$ACTION_EXPLICIT" -eq 0 && "$SCOPE_EXPLICIT" -eq 0 && "$NOTE_DIR_EXPLICIT" -eq 0 && "$AGENTS_EXPLICIT" -eq 0 ]]; then
    if [[ -r /dev/tty && -w /dev/tty ]]; then
      SHOULD_INTERACT=1
    fi
  fi
fi

if [[ "$SHOULD_INTERACT" -eq 1 ]]; then
  run_interactive_wizard
else
  resolve_scope_paths
fi

case "$ACTION" in
  install)   do_install ;;
  update)    do_update ;;
  uninstall) do_uninstall ;;
  status)    do_status ;;
esac
