#!/usr/bin/env bash
# sync-ai-models.sh — generate Pi + Opencode configs from canonical config/ai/providers.json
# Single source of truth. Safe to re-run. Called by bootstrap.sh.
set -euo pipefail

REPO="${DOTFILES:-$HOME/.dotfiles}"
SRC="$REPO/config/ai/providers.json"
PI_MODELS="$HOME/.pi/agent/models.json"
OPENCODE_CFG="$HOME/.config/opencode/opencode.json"

[[ -f "$SRC" ]] || { echo "Missing $SRC" >&2; exit 1; }
command -v jq >/dev/null || { echo "jq required" >&2; exit 1; }

mkdir -p "$(dirname "$PI_MODELS")" "$(dirname "$OPENCODE_CFG")"

warn_env() { printf '\033[1;33m!! %s\033[0m\n' "$*" >&2; }
for var in $(jq -r '.providers[] | [.baseUrlEnv, .apiKeyEnv] | .[] // empty' "$SRC"); do
  if [[ -z "${!var:-}" ]]; then
    warn_env "$var is not set — set it in your shell (e.g. zsh/local/env_vars.zsh or 1Password plugin); leaving \${$var}/{env:$var} reference in generated configs (requests will fail until set)."
  fi
done

# Pi: env-only — no hardcoded URLs/secrets
jq '
  {
    "$schema": "https://pi.dev/schemas/models.schema.json",
    providers: (.providers | with_entries(
      .value |= {
        baseUrl: "${\(.baseUrlEnv)}",
        api: .api,
        apiKey: "${\(.apiKeyEnv)}",
        models: (.models | to_entries | map({id: .key, name: .key} + .value))
      }
    ))
  }
' "$SRC" > "$PI_MODELS.tmp" && mv "$PI_MODELS.tmp" "$PI_MODELS"
echo "wrote $PI_MODELS"

# Opencode: generated via python to avoid jq escaping issues; also env-only
python3 <<PY
import json, pathlib
src = pathlib.Path("$SRC")
data = json.loads(src.read_text())
opencode_model = data.get("defaults", {}).get("opencode", {}).get("model", "NAI/ntnx-muse-spark")
out = {
    "\$schema": "https://opencode.ai/config.json",
    "model": opencode_model,
    "policies": [
        {"action": "provider.use", "resource": "*", "effect": "deny"},
        {"action": "provider.use", "resource": "NAI", "effect": "allow"},
    ],
    "plugins": ["opencode-models-discovery@latest"],
    "providers": {}
}
for k, v in data["providers"].items():
    out["providers"][k] = {
        "name": k,
        "package": "aisdk:@ai-sdk/openai-compatible",
        "env": [v["apiKeyEnv"]],
        "settings": {"baseURL": f"{{env:{v['baseUrlEnv']}}}", "apiKey": f"{{env:{v['apiKeyEnv']}}}"},
        "models": {mk: {"capabilities": {"tools": True, "input": mv["input"], "output": ["text"]}, "limit": {"context": mv["contextWindow"], "output": mv["maxTokens"]}} for mk, mv in v["models"].items()}
    }
pathlib.Path("$OPENCODE_CFG.tmp").write_text(json.dumps(out, indent=2) + "\n")
PY
mv "$OPENCODE_CFG.tmp" "$OPENCODE_CFG"
echo "wrote $OPENCODE_CFG"

# Sync Pi defaults: defaultModel/provider always = first of enabledModels (single source)
if jq -e '.defaults.pi.enabledModels' "$SRC" >/dev/null; then
  jq '
    .defaults.pi.defaultModel = (.defaults.pi.enabledModels[0] | split("/")[1]) |
    .defaults.pi.defaultProvider = (.defaults.pi.enabledModels[0] | split("/")[0]) |
    .defaults.opencode.model = .defaults.pi.enabledModels[0]
  ' "$SRC" > "$SRC.tmp" && mv "$SRC.tmp" "$SRC"
fi
if jq -e '.defaults.pi' "$SRC" >/dev/null; then
  PI_SETTINGS="$HOME/.pi/agent/settings.json"
  if [[ -f "$PI_SETTINGS" ]]; then
    jq --argjson d "$(jq '.defaults.pi' "$SRC")" '. * $d' "$PI_SETTINGS" > "$PI_SETTINGS.tmp" && mv "$PI_SETTINGS.tmp" "$PI_SETTINGS"
    echo "updated $PI_SETTINGS defaults (default=${d:-default from enabledModels[0]})"
  fi
fi
if jq -e '.defaults.opencode.model' "$SRC" >/dev/null; then
  # ensure opencode default stays in sync with Pi default (already set above)
  :
fi
