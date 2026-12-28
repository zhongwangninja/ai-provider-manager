- 性价比、网络等原因，通过官方 api 使用 claude, codex, gemini 往往并不实惠、稳定
- 单独使用一家中转 api 也很难确保全时段稳定
- 多家中转 api 联合使用，可能会带来更好的稳定性和性价比，但切换时需要手动修改配置文件
考虑到 shell 脚本的通用性，我决定写一个 ai-provider-manager 脚本，来解决切使用各家 cli 时切换中转 api 配置的问题。

支持指令：
- list 展示当前可用的中转 api 提供商
- current 显示当前使用的中转 api 提供商
- use 先选择类型，再进入对应脚本交互选择供应商
- use <type> 直接进入 claude/codex/gemini 提供商交互选择
- use <TYPE> <PROVIDER> 直接修改 claude/codex/gemini 的配置

## claude 配置示例

> 由于 claude 官方 cli 不太方便记录多个中转配置，我们的配置由自己的 claude-provider-manager.toml 维护，切换时写入 settings.json

- claude-code 官方配置文件 settings.json

```json
{
  "env": {
    "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
    "ANTHROPIC_AUTH_TOKEN": "88_88",
    "ANTHROPIC_BASE_URL": "https://www.88.org/api"
  }
}
```

- ai-provider-manager 生成的 claude-provider-manager.toml，记录自己的中转 api 配置

```toml
[88code]
ANTHROPIC_AUTH_TOKEN = "88_88"
ANTHROPIC_BASE_URL = "https://www.88.org/api"

[99code]
ANTHROPIC_AUTH_TOKEN = "99_99"
ANTHROPIC_BASE_URL = "https://www.99.org/api"
```

- use 指令会将 claude-provider-manager.toml 中的配置写入 settings.json  

### 伍六七API（Claude 分组）

[伍六七API](https://vooqi.xyz) 是第三方付费 API 网关。以下示例仅说明本脚本的配置方式，未进行在线兼容性验证。

先备份已有的 `~/.claude/settings.json`，再将以下配置追加到与 `claude-provider-manager.sh` 同目录的 `claude-provider-manager.toml`：

```toml
[vooqi]
ANTHROPIC_AUTH_TOKEN = "REPLACE_WITH_YOUR_VOOQI_CLAUDE_GROUP_KEY"
ANTHROPIC_BASE_URL = "https://vooqi.xyz"
```

将占位字符串 `REPLACE_WITH_YOUR_VOOQI_CLAUDE_GROUP_KEY` 替换为自己的 **Claude 分组 key**，不能与 GPT 分组 key 混用。脚本按字面量读取配置值，不支持环境变量展开；不要将真实 key 提交到仓库。

保存后，在脚本目录执行：

```bash
bash ./claude-provider-manager.sh list
bash ./claude-provider-manager.sh use vooqi
bash ./claude-provider-manager.sh current
```

`use` 会写入 `~/.claude/settings.json`，并在终端明文打印 token。请勿分享包含真实 key 的命令输出、截图或日志。


## codex 配置示例

- codex 官方配置文件 config.toml

```toml
model_provider = "88code"
model = "gpt-5"

model_reasoning_effort = "high"
disable_response_storage = true
network_access = "enabled"

[model_providers.88code]
name = "88code"
base_url = "https://www.88.org/api"
wire_api = "responses"
env_key = "codex_88code_api_key"

[model_providers.99code]
name = "99code"
base_url = "https://www.99.org/api"
wire_api = "responses"
env_key = "codex_99code_api_key"
```

- 此外还要在 .zshrc/.bashrc 中配置 env_key 环境变量，写入你的中转 api key

```
export codex_88code_api_key="88_88"
export codex_99code_api_key="99_99"
```

- use 指令会更改 toml 配置中的 model_provider

## gemini 配置示例

gemini 如果使用 api 的话，还需要在 gemini 配置目录下创建 .env 文件配置 api url/key

- env 示例

```shell
; model_provider=cli
; GOOGLE_GEMINI_BASE_URL=https://cli2api.org
; GEMINI_API_KEY=cli_key

; model_provider=GPTLoad
GOOGLE_GEMINI_BASE_URL=https://gptload.org/proxy/gemini
GEMINI_API_KEY=gptload_key
```

- 执行 use，会注释掉其他 model_provider 的配置，解除对应 provider 的注释

最后推荐两个性价比挺高，稳定性也不错的中转 api，此外，两个站点还都提供了公益服务。

- [88code](https://www.88code.org/register?ref=B52K6M) - 一个套餐支持 claude, codex，在 linux.do 能够蹲到 Free 套餐，足够每日轻量体验 claude, codex
- [YesCode](https://co.yes.vg/register?ref=zhongwan) - 支持 claude, codex，支持按量/按月付费，站方还提供了一个公益站，在 linux.do 能够蹲到余额兑换码，体验 claude, codex