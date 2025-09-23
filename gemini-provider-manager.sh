#!/usr/bin/env sh

# Manage ~/.gemini/.env model provider blocks
# Commands:
#   list                 - list all providers
#   current              - show current active provider
#   use <PROVIDER_NAME>  - activate provider by uncommenting its URL/KEY and commenting others

set -e

ENV_FILE=${GEMINI_ENV_FILE:-"$HOME/.gemini/.env"}

# Color config for marking current provider
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  esc=$(printf '\033')
  C_CUR="${esc}[1;32m"
  C_RESET="${esc}[0m"
else
  C_CUR=""
  C_RESET=""
fi

usage() {
  echo "用法: $(basename "$0") {list|current|use|add [PROVIDER]}" 1>&2
  echo "  list                    显示可用的供应商（标注当前）" 1>&2
  echo "  current                 显示当前供应商" 1>&2
  echo "  use                     交互选择并切换供应商" 1>&2
  echo "  use <PROVIDER>          直接切换到该供应商" 1>&2
  echo "  add [PROVIDER]          与 use 等价（兼容旧命令）" 1>&2
  echo "  help                    显示此帮助信息" 1>&2
  exit 1
}

require_env() {
  if [ ! -f "$ENV_FILE" ]; then
    echo "Env file not found: $ENV_FILE" 1>&2
    exit 1
  fi
}

list_providers() {
  require_env
  awk '
    /^[ \t]*[;#][ \t]*model_provider[ \t]*[:=]?[ \t]*/ {
      line=$0;
      sub(/^[ \t]*[;#][ \t]*model_provider[ \t]*[:=]?[ \t]*/, "", line);
      gsub(/^[ \t]+|[ \t]+$/, "", line);
      if (length(line) > 0) print line;
    }
  ' "$ENV_FILE"
}

print_providers_with_current() {
  require_env
  current=$(current_provider 2>/dev/null || true)
  list_providers | while IFS= read -r p; do
    if [ -n "$current" ] && [ "$p" = "$current" ]; then
      printf "%s %s(current)%s\n" "$p" "$C_CUR" "$C_RESET"
    else
      printf "%s\n" "$p"
    fi
  done
}

current_provider() {
  require_env
  awk '
    BEGIN { block=""; active=""; have_url=0; have_key=0 }
    function trim(s){ sub(/^[ \t]+/,"",s); sub(/[ \t]+$/,"",s); return s }
    {
      line=$0
      # Start of a provider block
      if (match(line, /^[ \t]*[;#][ \t]*model_provider[ \t]*[:=]?[ \t]*/)) {
        block=line
        gsub(/^[ \t]*[;#][ \t]*model_provider[ \t]*[:=]?[ \t]*/, "", block)
        block=trim(block)
        have_url=0; have_key=0
        next
      }

      if (block != "" && active == "") {
        # Skip commented lines
        if (match(line, /^[ \t]*[;#]/)) next
        if (match(line, /^[ \t]*GOOGLE_GEMINI_BASE_URL=/)) have_url=1
        if (match(line, /^[ \t]*GEMINI_API_KEY=/)) have_key=1
        if (have_url && have_key) active=block
      }
    }
    END { if (active != "") print active }
  ' "$ENV_FILE"
}

add_provider() {
  name="$1"
  [ -z "$name" ] && usage
  require_env

  # Ensure provider exists
  if ! list_providers | grep -Fx "$name" >/dev/null 2>&1; then
    echo "Provider not found in $ENV_FILE: $name" 1>&2
    exit 1
  fi

  current=$(current_provider || true)
  if [ "$current" = "$name" ]; then
    echo "Already current provider: $name"
    exit 0
  fi

  tmpfile=$(mktemp "${ENV_FILE##*/}.XXXXXX")
  # Rewrite file: comment all URL/KEY lines, then uncomment for target block
  awk -v target="$name" '
    function is_marker(l){ return (l ~ /^[ \t]*[;#][ \t]*model_provider[ \t]*[:=]?[ \t]*/) }
    function marker_name(l,   x){ x=l; gsub(/^[ \t]*[;#][ \t]*model_provider[ \t]*[:=]?[ \t]*/, "", x); sub(/^[ \t]+/,"",x); sub(/[ \t]+$/,"",x); return x }
    function is_var_line(l){ return (l ~ /^[ \t]*[;#]?[ \t]*(GOOGLE_GEMINI_BASE_URL|GEMINI_API_KEY)=/) }
    function normalize(l,   x){ x=l; sub(/^[ \t]*/, "", x); sub(/^[;#]?[ \t]*/, "", x); return x }

    BEGIN { in_target=0 }
    {
      line=$0
      if (is_marker(line)) {
        in_target = (marker_name(line) == target)
        print line
        next
      }

      if (is_var_line(line)) {
        core = normalize(line)
        if (in_target) {
          print core
        } else {
          print "; " core
        }
        next
      }

      print line
    }
  ' "$ENV_FILE" >"$tmpfile"

  # Replace without creating a backup
  mv "$tmpfile" "$ENV_FILE"
  echo "Switched provider to: $name"
}

prompt_and_add_provider() {
  require_env
  current=$(current_provider 2>/dev/null || true)

  echo "Available providers:"
  i=1
  list_providers | while IFS= read -r p; do
    if [ -n "$current" ] && [ "$p" = "$current" ]; then
      printf " %d) %s %s(current)%s\n" "$i" "$p" "$C_CUR" "$C_RESET"
    else
      printf " %d) %s\n" "$i" "$p"
    fi
    i=$((i+1))
  done

  printf "Enter provider number or name: "
  IFS= read selection
  if [ -z "$selection" ]; then
    echo "No selection entered." 1>&2
    exit 1
  fi

  case "$selection" in
    ''|*[!0-9]*)
      chosen="$selection"
      ;;
    *)
      idx=$selection
      # Get nth provider (1-based)
      chosen=$(list_providers | sed -n "${idx}p")
      ;;
  esac

  if [ -z "$chosen" ]; then
    echo "Invalid selection: $selection" 1>&2
    exit 1
  fi

  # Validate provider exists
  if ! list_providers | grep -Fx "$chosen" >/dev/null 2>&1; then
    echo "Provider not found in $ENV_FILE: $chosen" 1>&2
    exit 1
  fi

  add_provider "$chosen"
}

cmd=${1:-}
case "$cmd" in
  help|-h|--help)
    usage
    ;;
  list)
    print_providers_with_current
    ;;
  current)
    current_provider || true
    ;;
  use)
    shift
    if [ -z "${1:-}" ]; then
      prompt_and_add_provider
    else
      add_provider "$1"
    fi
    ;;
  add)
    # Backward-compat alias for use
    shift
    if [ -z "${1:-}" ]; then
      prompt_and_add_provider
    else
      add_provider "$1"
    fi
    ;;
  *)
    usage
    ;;
esac
