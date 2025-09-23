#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

CLAUDE_MGR="${SCRIPT_DIR}/claude-provider-manager.sh"
CODEX_MGR="${SCRIPT_DIR}/codex-provider-manager.sh"
GEMINI_MGR="${SCRIPT_DIR}/gemini-provider-manager.sh"

# Section title style
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  STYLE_TITLE=$'\033[1m'
  STYLE_RESET=$'\033[0m'
else
  STYLE_TITLE=''
  STYLE_RESET=''
fi

usage() {
  echo "用法: $(basename "$0") {list|current|use|add [TYPE] [PROVIDER]}" >&2
  echo "  list                    显示 Claude/Codex/Gemini 供应商列表" >&2
  echo "  current                 显示各类型当前供应商" >&2
  echo "  use                     先选择类型，再进入对应脚本交互选择供应商" >&2
  echo "  use <TYPE>             直接进入该类型脚本的交互选择" >&2
  echo "  use <TYPE> <PROVIDER>  直接切换到该供应商（调用对应脚本）" >&2
  echo "  add                     与 use 等价（兼容旧命令）" >&2
  exit 1
}

list_section() {
  local title="$1"
  local manager="$2"

  printf "%s%s%s\n" "$STYLE_TITLE" "$title" "$STYLE_RESET"

  if [[ ! -x "$manager" ]]; then
    printf "%s\n\n" "- 脚本不存在或不可执行: $manager"
    return 0
  fi

  local out
  if out=$("$manager" list 2>&1); then
    # Remove known header lines from sub-scripts
    out=$(printf "%s\n" "$out" | sed '/^可用的供应商:$/d; /^Available providers:$/d')
    if [[ -z "$out" ]]; then
      printf "%s\n\n" "- 未找到可用供应商"
      return 0
    fi
    while IFS= read -r line; do
      [[ -z "$line" ]] && continue
      printf "%s\n" "- $line"
    done <<< "$out"
    printf "\n"
  else
    # Show the error from the sub-script
    printf "%s\n\n" "- 读取失败: $out"
  fi
}

# Extract current provider name from a manager's `current` output
extract_current_provider() {
  local manager="$1"
  [[ -x "$manager" ]] || return 1
  local out provider
  if ! out=$("$manager" current 2>&1); then
    return 1
  fi
  # Claude prints lines including "当前供应商:" and possibly BASE_URL
  provider=$(printf "%s\n" "$out" | sed -n 's/^当前供应商[：:][[:space:]]*//p' | head -n1)
  if [[ -z "${provider}" ]]; then
    # Remove BASE_URL line if present, then take first non-empty line
    out=$(printf "%s\n" "$out" | sed '/^当前BASE_URL/d')
    provider=$(printf "%s\n" "$out" | sed -n '/^\s*$/d;1p')
  fi
  [[ -n "${provider}" ]] || return 1
  printf "%s\n" "$provider"
}

# Show section with current provider and list
overview_section() {
  local title="$1" manager="$2"
  printf "%s%s%s\n" "$STYLE_TITLE" "$title" "$STYLE_RESET"
  local cur
  if cur=$(extract_current_provider "$manager" 2>/dev/null); then
    printf "%s\n" "- 当前: $cur"
  else
    printf "%s\n" "- 当前: 未设置"
  fi
  # Then list providers
  if [[ -x "$manager" ]]; then
    local out
    if out=$("$manager" list 2>&1); then
      out=$(printf "%s\n" "$out" | sed '/^可用的供应商:$/d; /^Available providers:$/d')
      if [[ -z "$out" ]]; then
        printf "%s\n\n" "- 未找到可用供应商"
        return 0
      fi
      while IFS= read -r line; do
        [[ -z "$line" ]] && continue
        printf "%s\n" "- $line"
      done <<< "$out"
      printf "\n"
    else
      printf "%s\n\n" "- 读取失败"
    fi
  else
    printf "%s\n\n" "- 脚本不存在或不可执行: $manager"
  fi
}

main() {
  case "${1:-}" in
    list)
      list_section "Claude" "$CLAUDE_MGR"
      list_section "Codex" "$CODEX_MGR"
      list_section "Gemini" "$GEMINI_MGR"
      ;;
    current)
      current_only_section() {
        local title="$1" manager="$2"
        printf "%s%s%s\n" "$STYLE_TITLE" "$title" "$STYLE_RESET"
        if [[ ! -x "$manager" ]]; then
          printf "%s\n\n" "- 脚本不存在或不可执行: $manager"
          return 0
        fi
        local cur
        if cur=$(extract_current_provider "$manager" 2>/dev/null); then
          printf "%s\n\n" "- $cur"
        else
          printf "%s\n\n" "- 未设置"
        fi
      }
      current_only_section "Claude" "$CLAUDE_MGR"
      current_only_section "Codex" "$CODEX_MGR"
      current_only_section "Gemini" "$GEMINI_MGR"
      ;;
    use)
      # Same behavior as add (compat)
      # Map type keyword to manager path
      get_mgr_by_type() {
        local t=$(printf "%s" "${1:-}" | tr 'A-Z' 'a-z')
        case "$t" in
          claude|cl|cd) printf "%s\n" "$CLAUDE_MGR" ;;
          codex|cx|co)  printf "%s\n" "$CODEX_MGR"  ;;
          gemini|gm|ge) printf "%s\n" "$GEMINI_MGR" ;;
          *) return 1 ;;
        esac
      }
      shift || true
      if [[ $# -eq 0 ]]; then
        list_section "Claude" "$CLAUDE_MGR"
        list_section "Codex" "$CODEX_MGR"
        list_section "Gemini" "$GEMINI_MGR"

        echo "请选择类型:"
        echo "  1) Claude"
        echo "  2) Codex"
        echo "  3) Gemini"
        read -rp "输入序号或名称: " sel
        if [[ -z "${sel:-}" ]]; then
          echo "未输入类型" >&2; exit 1
        fi
        local type
        case "$sel" in
          1) type=claude ;;
          2) type=codex  ;;
          3) type=gemini ;;
          *) type="$sel" ;;
        esac
        if ! mgr=$(get_mgr_by_type "$type"); then
          echo "未知类型: $type (可选: claude|codex|gemini)" >&2
          exit 1
        fi
        exec "$mgr" use
      elif [[ $# -eq 1 ]]; then
        if ! mgr=$(get_mgr_by_type "$1"); then
          echo "未知类型: $1 (可选: claude|codex|gemini)" >&2
          exit 1
        fi
        exec "$mgr" use
      elif [[ $# -ge 2 ]]; then
        if ! mgr=$(get_mgr_by_type "$1"); then
          echo "未知类型: $1 (可选: claude|codex|gemini)" >&2
          exit 1
        fi
        shift
        exec "$mgr" use "$@"
      fi
      ;;
    add)
      # Map type keyword to manager path
      get_mgr_by_type() {
        local t=$(printf "%s" "${1:-}" | tr 'A-Z' 'a-z')
        case "$t" in
          claude|cl|cd) printf "%s\n" "$CLAUDE_MGR" ;;
          codex|cx|co)  printf "%s\n" "$CODEX_MGR"  ;;
          gemini|gm|ge) printf "%s\n" "$GEMINI_MGR" ;;
          *) return 1 ;;
        esac
      }
      canonical_title() {
        local t=$(printf "%s" "${1:-}" | tr 'A-Z' 'a-z')
        case "$t" in
          claude|cl|cd) echo "Claude" ;;
          codex|cx|co)  echo "Codex"  ;;
          gemini|gm|ge) echo "Gemini" ;;
          *) echo "$1" ;;
        esac
      }

      shift || true
      if [[ $# -eq 0 ]]; then
        # Show lists (with inline (current) marks), no separate current line
        list_section "Claude" "$CLAUDE_MGR"
        list_section "Codex" "$CODEX_MGR"
        list_section "Gemini" "$GEMINI_MGR"

        echo "请选择类型:"
        echo "  1) Claude"
        echo "  2) Codex"
        echo "  3) Gemini"
        read -rp "输入序号或名称: " sel
        if [[ -z "${sel:-}" ]]; then
          echo "未输入类型" >&2; exit 1
        fi
        local type
        case "$sel" in
          1) type=claude ;;
          2) type=codex  ;;
          3) type=gemini ;;
          *) type="$sel" ;;
        esac
        if ! mgr=$(get_mgr_by_type "$type"); then
          echo "未知类型: $type (可选: claude|codex|gemini)" >&2
          exit 1
        fi
        exec "$mgr" add
      elif [[ $# -eq 1 ]]; then
        if ! mgr=$(get_mgr_by_type "$1"); then
          echo "未知类型: $1 (可选: claude|codex|gemini)" >&2
          exit 1
        fi
        exec "$mgr" add
      elif [[ $# -ge 2 ]]; then
        if ! mgr=$(get_mgr_by_type "$1"); then
          echo "未知类型: $1 (可选: claude|codex|gemini)" >&2
          exit 1
        fi
        shift
        exec "$mgr" add "$@"
      fi
      ;;
    *)
      usage
      ;;
  esac
}

main "$@"
