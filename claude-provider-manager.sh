#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$SCRIPT_DIR/claude-provider-manager.toml"
SETTINGS_FILE="$HOME/.claude/settings.json"

# 颜色配置（标注当前供应商）
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    COLOR_CUR=$'\033[1;32m'
    COLOR_RESET=$'\033[0m'
else
    COLOR_CUR=''
    COLOR_RESET=''
fi

# 检查配置文件是否存在
check_config_file() {
    if [[ ! -f "$CONFIG_FILE" ]]; then
        echo "错误: 配置文件 $CONFIG_FILE 不存在"
        exit 1
    fi
}

# 仅获取供应商名称列表（不包含标题）
get_provider_names() {
    check_config_file
    grep "^\[" "$CONFIG_FILE" | sed 's/\[//g' | sed 's/\]//g'
}

# 获取当前供应商名称，仅返回名称，不输出其它文本
get_current_provider_name() {
    if [[ ! -f "$SETTINGS_FILE" ]]; then
        return 0
    fi

    local current_url
    if command -v jq >/dev/null 2>&1; then
        current_url=$(jq -r '.env.ANTHROPIC_BASE_URL' "$SETTINGS_FILE" 2>/dev/null)
    else
        current_url=$(grep -E '"?ANTHROPIC_BASE_URL"?' "$SETTINGS_FILE" | sed 's/.*: *"\([^"]*\)".*/\1/' | head -n1)
    fi

    if [[ -z "$current_url" || "$current_url" == "null" ]]; then
        return 0
    fi

    local current_section=""
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ $line =~ ^\[([^\]]+)\] ]]; then
            current_section="${BASH_REMATCH[1]}"
            continue
        fi
        if [[ $line =~ ANTHROPIC_BASE_URL.*\"([^\"]+)\" ]]; then
            if [[ "${BASH_REMATCH[1]}" == "$current_url" ]]; then
                echo "$current_section"
                return 0
            fi
        fi
    done < "$CONFIG_FILE"
}

# 展示供应商列表并标注当前供应商
list_providers_with_current() {
    check_config_file
    local current
    current=$(get_current_provider_name 2>/dev/null || true)
    echo "可用的供应商:"
    while IFS= read -r p; do
        if [[ -n "$current" && "$p" == "$current" ]]; then
            printf "%s %s(current)%s\n" "$p" "$COLOR_CUR" "$COLOR_RESET"
        else
            printf "%s\n" "$p"
        fi
    done < <(get_provider_names)
}

# 交互选择供应商并更新
prompt_and_add_provider() {
    providers=()
    while IFS= read -r p; do providers+=("$p"); done < <(get_provider_names)
    if [[ ${#providers[@]} -eq 0 ]]; then
        echo "错误: 未在配置文件中找到任何供应商"
        exit 1
    fi

    local current
    current=$(get_current_provider_name 2>/dev/null || true)
    echo "可用的供应商:"
    local i=1
    for p in "${providers[@]}"; do
        if [[ -n "$current" && "$p" == "$current" ]]; then
            printf "%2d) %s %s(current)%s\n" "$i" "$p" "$COLOR_CUR" "$COLOR_RESET"
        else
            printf "%2d) %s\n" "$i" "$p"
        fi
        ((i++))
    done

    local selection provider
    read -rp "请输入供应商序号或名称: " selection
    if [[ -z "${selection:-}" ]]; then
        echo "错误: 未输入任何内容"
        exit 1
    fi

    if [[ "$selection" =~ ^[0-9]+$ ]]; then
        local idx=$selection
        if (( idx < 1 || idx > ${#providers[@]} )); then
            echo "错误: 无效的序号: $selection"
            exit 1
        fi
        provider="${providers[$((idx-1))]}"
    else
        provider="$selection"
    fi

    if ! printf '%s\n' "${providers[@]}" | grep -Fxq "$provider"; then
        echo "错误: 供应商 '$provider' 在配置文件中不存在"
        echo "可用的供应商有:"
        printf '%s\n' "${providers[@]}"
        exit 1
    fi

    update_settings "$provider"
}

# 从TOML文件获取供应商配置
get_provider_config() {
    local provider="$1"
    check_config_file

    # 检查供应商是否存在
    if ! grep -q "^\[$provider\]" "$CONFIG_FILE"; then
        echo "错误: 供应商 '$provider' 在配置文件中不存在" >&2
        echo "可用的供应商有:" >&2
        get_provider_names >&2
        return 1
    fi

    # 提取配置信息
    local auth_token=$(awk "
        /^\[$provider\]/ { in_section=1; next }
        /^\[/ && in_section { in_section=0 }
        in_section && /ANTHROPIC_AUTH_TOKEN/ { print \$3 }
    " "$CONFIG_FILE" | tr -d '"')

    local base_url=$(awk "
        /^\[$provider\]/ { in_section=1; next }
        /^\[/ && in_section { in_section=0 }
        in_section && /ANTHROPIC_BASE_URL/ { print \$3 }
    " "$CONFIG_FILE" | tr -d '"')

    if [[ -z "$auth_token" || -z "$base_url" ]]; then
        echo "错误: 供应商 '$provider' 的配置不完整" >&2
        return 1
    fi

    echo "$auth_token|$base_url"
}

# 更新settings.json文件
update_settings() {
    local provider="$1"
    local config

    # 获取配置，如果失败则直接退出
    if ! config=$(get_provider_config "$provider"); then
        exit 1
    fi

    local auth_token=$(echo "$config" | cut -d'|' -f1)
    local base_url=$(echo "$config" | cut -d'|' -f2)

    # 创建目录如果不存在
    mkdir -p "$(dirname "$SETTINGS_FILE")"

    # 如果settings.json不存在，创建基本结构
    if [[ ! -f "$SETTINGS_FILE" ]]; then
        cat > "$SETTINGS_FILE" << EOF
{
  "env": {
    "ANTHROPIC_AUTH_TOKEN": "$auth_token",
    "ANTHROPIC_BASE_URL": "$base_url"
  }
}
EOF
    else
        # 更新现有文件
        if command -v jq >/dev/null 2>&1; then
            # 使用jq更新JSON
            jq ".env.ANTHROPIC_AUTH_TOKEN = \"$auth_token\" | .env.ANTHROPIC_BASE_URL = \"$base_url\"" "$SETTINGS_FILE" > "${SETTINGS_FILE}.tmp" && mv "${SETTINGS_FILE}.tmp" "$SETTINGS_FILE"
        else
            # 如果没有jq，使用sed替换
            sed -i.bak "s|\"ANTHROPIC_AUTH_TOKEN\".*|\"ANTHROPIC_AUTH_TOKEN\": \"$auth_token\",|" "$SETTINGS_FILE"
            sed -i.bak "s|\"ANTHROPIC_BASE_URL\".*|\"ANTHROPIC_BASE_URL\": \"$base_url\"|" "$SETTINGS_FILE"
            rm -f "${SETTINGS_FILE}.bak"
        fi
    fi

    echo "已成功切换到供应商: $provider"
    echo "Auth Token: $auth_token"
    echo "Base URL: $base_url"
}

# 从settings.json中移除Anthropic相关配置
remove_settings() {
    if [[ ! -f "$SETTINGS_FILE" ]]; then
        echo "未找到配置文件: $SETTINGS_FILE"
        exit 1
    fi

    if ! grep -q '"ANTHROPIC_AUTH_TOKEN"' "$SETTINGS_FILE" && ! grep -q '"ANTHROPIC_BASE_URL"' "$SETTINGS_FILE"; then
        echo "env 中未找到 ANTHROPIC_AUTH_TOKEN 或 ANTHROPIC_BASE_URL"
        return 0
    fi

    local tmp_file="${SETTINGS_FILE}.tmp"

    if command -v jq >/dev/null 2>&1; then
        if ! jq 'if .env then .env |= (del(.ANTHROPIC_AUTH_TOKEN) | del(.ANTHROPIC_BASE_URL)) else . end' "$SETTINGS_FILE" > "$tmp_file"; then
            echo "错误: 使用 jq 处理 $SETTINGS_FILE 失败" >&2
            rm -f "$tmp_file"
            exit 1
        fi
    else
        if ! awk '
            function flush_prev(current_line) {
                if (prev_line != "") {
                    if (prev_line ~ /,[[:space:]]*$/ && current_line ~ /^[[:space:]]*[}\]]/) {
                        sub(/,[[:space:]]*$/, "", prev_line)
                    }
                    print prev_line
                }
            }

            {
                if ($0 ~ /"ANTHROPIC_AUTH_TOKEN"[[:space:]]*:/ || $0 ~ /"ANTHROPIC_BASE_URL"[[:space:]]*:/) {
                    next
                }
                flush_prev($0)
                prev_line = $0
            }

            END {
                if (prev_line != "") {
                    print prev_line
                }
            }
        ' "$SETTINGS_FILE" > "$tmp_file"; then
            echo "错误: 使用 awk 处理 $SETTINGS_FILE 失败" >&2
            rm -f "$tmp_file"
            exit 1
        fi
    fi

    mv "$tmp_file" "$SETTINGS_FILE"
    echo "已从 env 中移除 ANTHROPIC_AUTH_TOKEN 和 ANTHROPIC_BASE_URL"
}

# 查看当前供应商
show_current() {
    if [[ ! -f "$SETTINGS_FILE" ]]; then
        echo "未找到配置文件: $SETTINGS_FILE"
        exit 1
    fi

    local current_url
    if command -v jq >/dev/null 2>&1; then
        current_url=$(jq -r '.env.ANTHROPIC_BASE_URL' "$SETTINGS_FILE" 2>/dev/null)
    else
        current_url=$(grep "ANTHROPIC_BASE_URL" "$SETTINGS_FILE" | sed 's/.*: *"\([^"]*\)".*/\1/')
    fi

    if [[ -z "$current_url" || "$current_url" == "null" ]]; then
        echo "无法获取当前配置的BASE_URL"
        exit 1
    fi

    echo "当前BASE_URL: $current_url"

    # 在TOML文件中查找匹配的供应商
    check_config_file
    local provider_found=""

    while IFS= read -r line; do
        if [[ $line =~ ^\[([^\]]+)\] ]]; then
            current_section="${BASH_REMATCH[1]}"
        elif [[ $line =~ ANTHROPIC_BASE_URL.*\"([^\"]+)\" ]]; then
            if [[ "${BASH_REMATCH[1]}" == "$current_url" ]]; then
                provider_found="$current_section"
                break
            fi
        fi
    done < "$CONFIG_FILE"

    if [[ -n "$provider_found" ]]; then
        echo "当前供应商: $provider_found"
    else
        echo "当前供应商: 未知 (BASE_URL不匹配任何已配置的供应商)"
    fi
}

# 显示帮助信息
show_help() {
    echo "用法: $(basename "$0") {list|current|use|add|remove [供应商名称]}"
    echo "  list                    显示可用的供应商（标注当前）"
    echo "  current                 显示当前供应商及 BASE_URL"
    echo "  use                     交互选择并切换供应商"
    echo "  use <供应商名称>        直接切换到该供应商"
    echo "  add [供应商名称]        与 use 等价（兼容旧命令）"
    echo "  remove                  移除 settings.json 中 Anthropic 相关配置"
    echo "  help                    显示此帮助信息"
}

# 主逻辑
case "$1" in
    "list")
        list_providers_with_current
        ;;
    "use")
        if [[ -z "${2:-}" ]]; then
            prompt_and_add_provider
        else
            update_settings "$2"
        fi
        ;;
    "add")
        # 兼容旧命令
        if [[ -z "${2:-}" ]]; then
            prompt_and_add_provider
        else
            update_settings "$2"
        fi
        ;;
    "current")
        show_current
        ;;
    "remove")
        remove_settings
        ;;
    "help"|"-h"|"--help")
        show_help
        ;;
    *)
        echo "错误: 未知命令 '$1'"
        show_help
        exit 1
        ;;
esac
