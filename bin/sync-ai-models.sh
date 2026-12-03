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

# Pi: baseUrl is a literal string in models.json (Pi does not expand $NAME in baseUrl, only in apiKey),
# so write the resolved value from the environment. Generated file is local, never committed.
# apiKey stays a $NAME reference so the secret is not written to disk.
jq '
  {
    "$schema": "https://pi.dev/schemas/models.schema.json",
    providers: (.providers | with_entries(
      .value |= {
        baseUrl: ($ENV[.baseUrlEnv] // "" | if . == "" then "${\(.baseUrlEnv)}" else . end),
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
import json, os, pathlib
src = pathlib.Path("$SRC")
data = json.loads(src.read_text())
first_provider = next(iter(data["providers"]))
first_model = next(iter(data["providers"][first_provider]["models"]))
opencode_model = data.get("defaults", {}).get("opencode", {}).get("model", f"{first_provider}/{first_model}")
out = {
    "\$schema": "https://opencode.ai/config.json",
    "model": opencode_model,
    "plugins": ["opencode-models-discovery@latest"],
    "providers": {}
}
for k, v in data["providers"].items():
    out["providers"][k] = {
        "name": k,
        "package": "aisdk:@ai-sdk/openai-compatible",
        "env": [v["apiKeyEnv"]],
        # opencode does not expand {env:...} in baseURL (Route requires a literal), so write the resolved endpoint
        "settings": {"baseURL": os.environ.get(v["baseUrlEnv"]) or f"{{env:{v['baseUrlEnv']}}}", "apiKey": f"{{env:{v['apiKeyEnv']}}}"},
        "models": {mk: {"capabilities": {"tools": True, "input": mv["input"], "output": ["text"]}, "limit": {"context": mv["contextWindow"], "output": mv["maxTokens"]}} for mk, mv in v["models"].items()}
    }
# Merge: "providers" and "model" are owned by this script; keep every other key already in the file
cfg = pathlib.Path("$OPENCODE_CFG")
existing = json.loads(cfg.read_text()) if cfg.exists() else {}
if existing:
    existing["providers"] = out["providers"]
    existing["model"] = out["model"]
    out = existing
pathlib.Path("$OPENCODE_CFG.tmp").write_text(json.dumps(out, indent=2) + "\n")
PY
mv "$OPENCODE_CFG.tmp" "$OPENCODE_CFG"
echo "wrote $OPENCODE_CFG"

# Pi defaults: default provider/model = first provider and its first model, unless set explicitly in defaults.pi.
# Derived here (not from enabledModels) because enabledModels may contain globs like NAI/*.
PI_SETTINGS="$HOME/.pi/agent/settings.json"
if [[ -f "$PI_SETTINGS" ]]; then
  jq --argjson d "$(jq '
    (.defaults.pi // {}) as $pi
    | ($pi.defaultProvider // (.providers | keys_unsorted[0])) as $p
    | $pi + {
        defaultProvider: $p,
        defaultModel: ($pi.defaultModel // (.providers[$p].models | keys_unsorted[0]))
      }
  ' "$SRC")" '. * $d' "$PI_SETTINGS" > "$PI_SETTINGS.tmp" && mv "$PI_SETTINGS.tmp" "$PI_SETTINGS"
  echo "updated $PI_SETTINGS defaults"
fi
