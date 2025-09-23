#!/usr/bin/env bash
set -euo pipefail

CONFIG_FILE="${HOME}/.codex/config.toml"

# Color config for marking current provider
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  COLOR_CUR=$'\033[1;32m'
  COLOR_RESET=$'\033[0m'
else
  COLOR_CUR=''
  COLOR_RESET=''
fi

usage() {
  echo "用法: $(basename "$0") {list|current|use|add [PROVIDER]}" >&2
  echo "  list                    显示可用的供应商（标注当前）" >&2
  echo "  current                 显示当前供应商" >&2
  echo "  use                     交互选择并切换供应商" >&2
  echo "  use <PROVIDER>          直接切换到该供应商" >&2
  echo "  add [PROVIDER]          与 use 等价（兼容旧命令）" >&2
  echo "  help                    显示此帮助信息" >&2
  exit 1
}

require_config() {
  if [[ ! -f "${CONFIG_FILE}" ]]; then
    echo "Config file not found at ${CONFIG_FILE}" >&2
    exit 1
  fi
}

list_providers() {
  require_config
  awk '
    BEGIN { in_section = 0 }
    /^\[model_providers\./ { in_section = 1; next }
    /^\[/ { in_section = 0 }
    in_section && /^name[[:space:]]*=/ {
      name = $3
      gsub(/"/, "", name)
      print name
    }
  ' "${CONFIG_FILE}"
}

print_providers_with_current() {
  require_config
  local current
  current=$(current_provider 2>/dev/null || true)

  # Print providers; mark current if available
  while IFS= read -r p; do
    if [[ -n "${current:-}" && "$p" == "$current" ]]; then
      printf "%s %s(current)%s\n" "$p" "$COLOR_CUR" "$COLOR_RESET"
    else
      printf "%s\n" "$p"
    fi
  done < <(list_providers)
}

add_provider() {
  local provider="$1"
  if ! list_providers | grep -Fxq "${provider}"; then
    echo "Provider '${provider}' is not defined in ${CONFIG_FILE}" >&2
    exit 1
  fi

  require_config
  local tmp_file
  tmp_file=$(mktemp)

  awk -v provider="${provider}" '
    BEGIN { updated = 0 }
    /^model_provider[[:space:]]*=/ {
      printf("model_provider = \"%s\"\n", provider)
      updated = 1
      next
    }
    { print }
    END {
      if (updated == 0) {
        printf("model_provider = \"%s\"\n", provider)
      }
    }
  ' "${CONFIG_FILE}" > "${tmp_file}"

  mv "${tmp_file}" "${CONFIG_FILE}"
  echo "Updated model_provider to '${provider}'."
}

prompt_and_add_provider() {
  require_config
  # Collect providers into an array (compatible with older bash)
  providers=()
  while IFS= read -r p; do
    providers+=("$p")
  done < <(list_providers)

  if [[ ${#providers[@]} -eq 0 ]]; then
    echo "No providers found in ${CONFIG_FILE}." >&2
    exit 1
  fi

  echo "Available providers:"
  local current
  current=$(current_provider 2>/dev/null || true)
  local i=1
  for p in "${providers[@]}"; do
    if [[ -n "${current:-}" && "$p" == "$current" ]]; then
      printf "%2d) %s %s(current)%s\n" "$i" "$p" "$COLOR_CUR" "$COLOR_RESET"
    else
      printf "%2d) %s\n" "$i" "$p"
    fi
    ((i++))
  done

  local selection provider
  read -rp "Enter provider number or name: " selection

  if [[ -z "${selection:-}" ]]; then
    echo "No selection entered." >&2
    exit 1
  fi

  # If numeric, map to provider; otherwise treat as name
  if [[ "$selection" =~ ^[0-9]+$ ]]; then
    local idx=$selection
    if (( idx < 1 || idx > ${#providers[@]} )); then
      echo "Invalid selection number: $selection" >&2
      exit 1
    fi
    provider="${providers[$((idx-1))]}"
  else
    provider="$selection"
  fi

  # Validate provider exists
  if ! printf '%s\n' "${providers[@]}" | grep -Fxq "${provider}"; then
    echo "Provider '${provider}' is not defined in ${CONFIG_FILE}" >&2
    exit 1
  fi

  add_provider "${provider}"
}

current_provider() {
  require_config
  local current
  current=$(awk '
    BEGIN { FS = "=" }
    /^[[:space:]]*model_provider[[:space:]]*=/ {
      val = $2
      sub(/^[[:space:]]*/, "", val)
      sub(/[[:space:]]*$/, "", val)
      gsub(/^"|"$/, "", val)
      gsub(/^\047|\047$/, "", val)
      print val
      exit
    }
  ' "${CONFIG_FILE}")

  if [[ -z "${current:-}" ]]; then
    echo "model_provider is not set in ${CONFIG_FILE}" >&2
    exit 1
  fi

  echo "${current}"
}

main() {
  if [[ $# -lt 1 ]]; then
    usage
  fi

  case "$1" in
    help|-h|--help)
      usage
      ;;
    list)
      if [[ $# -ne 1 ]]; then
        usage
      fi
      print_providers_with_current
      ;;
    current)
      if [[ $# -ne 1 ]]; then
        usage
      fi
      current_provider
      ;;
    use)
      if [[ $# -eq 1 ]]; then
        # Interactive mode: list providers and prompt for selection
        prompt_and_add_provider
      elif [[ $# -eq 2 ]]; then
        add_provider "$2"
      else
        usage
      fi
      ;;
    add)
      # Backward-compat alias for use
      if [[ $# -eq 1 ]]; then
        prompt_and_add_provider
      elif [[ $# -eq 2 ]]; then
        add_provider "$2"
      else
        usage
      fi
      ;;
    *)
      usage
      ;;
  esac
}

main "$@"
