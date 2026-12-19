# Agent Lint + LSP — Batch Gate (Agent-Only View)

> **Scope:** this file is the **agent/batch/CI workflow** (process + fix). nvim's save-time workflow (format + show, human fixes) lives in [`config/nvim/README.md`](config/nvim/README.md). Overall comparison with both workflows in [`README.md`](./README.md) § Linting & Formatting.
>
> **SYNC CONTRACT — keep these 3 in lock-step:**
>
> 1. `bin/lint` — batch buckets + batched tool invocations (1 invocation/tool; authoritative gate for agents)
> 2. `config/nvim/init.lua` — `conform.formatters_by_ft` + `config/nvim/lua/kickstart/plugins/lint.lua` `linters_by_ft` (nvim's fast per-save; same map as batch)
> 3. `agents/lint-lsp.md` — agent workflow (batch gate → LSP)
>
> **Rule:** change a tool, flag, or filetype mapping in one → update all three + this file.
> Verify with `bin/lint --all` and `bin/check-tooling`.

---

## 0. Architecture — Agent Workflow (Process + Fix, No Per-Edit Hook)

`config/agent/extensions/lint-lsp.ts` deleted — no agentic per-edit hook. Agents do **not** auto-format on `write`/`edit`; all formatting/lint/vet is batch gate `bin/lint` → LSP (see `agents/lint-lsp.md` §3).

- **Agent batch gate (`bin/lint [files|--all]`):** one invocation per tool over `CHANGED_FILES` buckets (`PY_FILES`, `GO_FILES`, `SH_FILES`, `ZSH_FILES`, `LUA_FILES`, `TOML_FILES`, `JSON_FILES`, `YAML_FILES`, `CFN_FILES`, `MD_FILES`). Scoped — never workspace; `.venv` never listed (`git ls-files` excludes ignored). `basedpyright` uses `diagnosticMode: openFilesOnly`, `typeCheckingMode: standard`, `autoSearchPaths:true` — follows deps for signatures, reports only in listed files. If 3rd-party stub noise (`reportUnknownMemberType`) appears, **state it, don't auto-create `pyproject.toml`**. Agent **processes and fixes** all reported issues (batch auto-fixes formatting, then `pullDiagnostics` + code actions fix vet).
- **nvim — not this file:** see `config/nvim/README.md` (format + show, human fixes).

**Shared:** formatter map and vet policy locked via 3-way SYNC. See [`README.md`](./README.md) for overall comparison (human fixes vs agent fixes).

**Boundaries:**

- No agentic hook — `lint-lsp.ts` deleted. No per-edit `basedpyright` CLI or `golangci-lint` in agents.
- Batch gate never scans workspace unscoped — `basedpyright "${PY_FILES[@]}"` only.
- Formatting is file-level (batch via `tool files...`), vet is package-level (`golangci-lint ./pkg/...` per derived pkg, not hardcoded `pkg/`).

---

## 1. Install sources

| Source                                                 | Tools                                                                                                                                                                                         | Notes                                                      |
| ------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------- |
| **Brewfile** (`brew bundle`)                           | `shfmt`, `prettier`, `markdownlint-cli`, `stylua`, `tombi`, `ruff`, `cfn-lint`, `goimports`, `golangci-lint`, `lua-language-server` + `neovim`, `tree-sitter`, `tree-sitter-cli`              | macOS canonical                                            |
| **bootstrap.sh — `go install`**                        | `shfmt`, `goimports`, `golangci-lint`                                                                                                                                                         | requires `go >=1.26`, else skipped                         |
| **bootstrap.sh — `npm i -g`**                          | `prettier`, `markdownlint-cli`                                                                                                                                                                | `npm` required                                             |
| **bootstrap.sh — `cargo install`**                     | `shuck-cli` (→ `shuck`), `zoxide`, `tree-sitter-cli`, `stylua` (if not already)                                                                                                               |                                                            |
| **bootstrap.sh — `uv tool install`**                   | `basedpyright`, `ruff`, `cfn-lint`, `tombi`                                                                                                                                                   |                                                            |
| **Mason** (`nvim --headless "+MasonToolsInstallSync"`) | `basedpyright`, `gopls`, `jsonls` (→ `vscode-json-language-server`), `yamlls` (→ `yaml-language-server`), `rust_analyzer` (→ `rust-analyzer`), `lua_ls` (→ `lua-language-server`), `marksman` | LSP servers; `shuck` explicitly ignored — comes from cargo |
| **System**                                             | `zsh` (for `zsh -n` syntax check)                                                                                                                                                             |                                                            |

`bin/check-tooling` verifies all of the above (`TOOLS` + `LSP_PAIRS`); run it after bootstrap.

## 2. Agent Workflow — Tools by Language (Process + Fix)

All batch in `bin/lint` to one invocation/tool; then `pullDiagnostics` via LSP. Agent **fixes** all stages.

| Language                                                                   | Stage: Format (auto-fix)                                                                                                               | Stage: Lint (file-local, auto-fixable)                  | Stage: Vet (package-level, not auto-fixable)                                                                                               | Stage: LSP pull (live, code actions)                         |
| -------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------------------ |
| **Python** (`*.py`)                                                        | `ruff check --fix --force-exclude` → `ruff format --force-exclude` → `ruff check --select I --fix --force-exclude` on `${PY_FILES[@]}` | `ruff` lint is the fix passes above (file-aggregatable) | `basedpyright "${PY_FILES[@]}"` scoped `openFilesOnly` `standard` (follows deps, reports only in listed files; do not expand to workspace) | `basedpyright` `pullDiagnostics` → code actions; agent fixes |
| **Go** (`*.go`)                                                            | `goimports -w` on `${GO_FILES[@]}` batched                                                                                             | —                                                       | `golangci-lint run --fix ./<pkg>/...` per derived pkg (or `./...` if root) — package-level; deferred from nvim                             | `gopls` live → agent fixes                                   |
| **Shell** (`*.sh`, `*.bash`)                                               | `shfmt -w` on `${SH_FILES[@]}` batched                                                                                                 | —                                                       | —                                                                                                                                          | `shuck` semantic → agent fixes                               |
| **Zsh** (`*.zsh`, `.zshrc`, `.zshenv`, `.zprofile`, `.zlogin`, `.zlogout`) | `shfmt -ln=zsh -w` on `${ZSH_FILES[@]}` batched                                                                                        | —                                                       | `zsh -n` syntax per-file                                                                                                                   | `shuck` → agent fixes                                        |
| **Lua** (`*.lua`)                                                          | `stylua` on `${LUA_FILES[@]}` batched                                                                                                  | —                                                       | `lua-language-server --check --checklevel=Warning` per-file (no batch API)                                                                 | `lua_ls` → agent fixes                                       |
| **TOML** (`*.toml`)                                                        | `tombi format` on `${TOML_FILES[@]}` batched                                                                                           | `tombi lint --quiet` on `${TOML_FILES[@]}` batched      | —                                                                                                                                          | —                                                            |
| **JSON** (`*.json`, `*.jsonc`)                                             | `prettier --write` on `${JSON_FILES[@]}` as part of single `${PRETTIER_FILES[@]}` (JSON+YAML+MD)                                       | —                                                       | —                                                                                                                                          | `jsonls` validate → agent fixes                              |
| **YAML** (`*.yml`, `*.yaml`)                                               | `prettier --write` on `${YAML_FILES[@]}` part of `${PRETTIER_FILES[@]}`                                                                | —                                                       | `cfn-lint` on `${CFN_FILES[@]}` batched (filtered via `AWSTemplateFormatVersion`/`AWS::`)                                                  | `yamlls` validate → agent fixes                              |
| **Markdown** (`*.md`)                                                      | `prettier --write` on `${MD_FILES[@]}` part of `${PRETTIER_FILES[@]}`                                                                  | `markdownlint` on `${MD_FILES[@]}` batched              | —                                                                                                                                          | `marksman` → agent fixes                                     |
| **Other** (`*.mdx` etc)                                                    | `trim_trailing_whitespace` (preserve CRLF, skip binary/NUL/invalid UTF-8) fallback                                                     | —                                                       | —                                                                                                                                          | —                                                            |

`nvim-lint` `markdownlint`/`tombi` not used here — `bin/lint` is the agent's linter; `ruff` via `conform` + `basedpyright` LSP is intentionally not duplicated in `nvim-lint`.

## 3. LSP servers — live counterpart to vet (batch gate is truth, agent fixes via LSP)

| Language | nvim name       | OMP `lsp.json` key            | Binary                                          | Notes                                                                            |
| -------- | --------------- | ----------------------------- | ----------------------------------------------- | -------------------------------------------------------------------------------- |
| Python   | `basedpyright`  | `basedpyright`                | `basedpyright`                                  | `typeCheckingMode: standard`, `diagnosticMode: openFilesOnly`, `autoSearchPaths` |
| Lua      | `lua_ls`        | `lua-language-server`         | `lua-language-server`                           | `vim` global, `format.enable: false`                                             |
| Shell    | `shuck`         | `shuck`                       | `shuck` (`shuck server`, roots `.git`/`.zshrc`) | cargo-installed, Mason ignored; only semantic shell check beyond `zsh -n`        |
| JSON     | `jsonls`        | `vscode-json-language-server` | `vscode-json-language-server`                   | `provideFormatter: false`                                                        |
| YAML     | `yamlls`        | `yamlls`                      | `yaml-language-server`                          | `validate/hover/completion`, no format                                           |
| Markdown | `marksman`      | `marksman`                    | `marksman`                                      |                                                                                  |
| Rust     | `rust_analyzer` | `rust-analyzer`               | `rust-analyzer`                                 |                                                                                  |
| Go       | `gopls`         | `gopls`                       | `gopls`                                         |                                                                                  |

Disabled: `pyright`, `bashls` (must stay off). `.venv` diagnostics never emitted (not open, not in `git ls-files`). Agents **process and fix** vet errors via code actions.

## 4. How to update safely

1. Edit **all three** sync peers (see top: batch gate buckets + tool→flag mapping).
2. If adding a tool: add to `Brewfile` + `bootstrap.sh` install block + `bin/check-tooling` (`TOOLS` or `LSP_PAIRS`) + tables above.
3. Run `bin/check-tooling` and `bin/lint --all` before opening a PR (batch mode: ~1 invocation/tool).
4. Bump `packages.md` if user-visible.

## 5. Known bootstrap gaps (fixed)

- `markdownlint-cli` was Brewfile-only; now installed via `npm i -g markdownlint-cli` in `bootstrap.sh` for Linux.
- `lua-language-server` on Linux is provided by Mason (`lua_ls`); `bin/check-tooling` finds it under `~/.local/share/nvim/mason/bin`. Ensure `nvim --headless "+MasonToolsInstallSync"` runs (bootstrap does).

## 6. References

- `bin/lint` header — design (batch gate, scoped basedpyright, ignore-noise policy)
- `config/nvim/init.lua` §7 — sync notice (formatters_by_ft)
- `config/nvim/lua/kickstart/plugins/lint.lua` — nvim-lint linters
- `agents/lint-lsp.md` — post-edit workflow (batch gate → LSP, agent fixes)
- `config/nvim/README.md` — nvim-only workflow (format + show, human fixes)
