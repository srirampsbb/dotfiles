# Agent Lint + LSP — Batch Gate (Shared Tool Inventory)

> **Scope:** this file is the **agent/batch/CI view**. nvim's save-time view lives in [`config/nvim/README.md`](config/nvim/README.md) (nvim-specific section). Overall picture with both workflows in [`README.md`](./README.md) § Linting & Formatting.
>
> **SYNC CONTRACT — keep these 3 in lock-step:**
>
> 1. `bin/lint` — batch buckets + batched tool invocations (1 invocation/tool; authoritative gate for agents; nvim mirrors via `conform`)
> 2. `config/nvim/init.lua` — `conform.formatters_by_ft` + `config/nvim/lua/kickstart/plugins/lint.lua` `linters_by_ft` (nvim's fast per-save; same map as batch)
> 3. `agents/lint-lsp.md` — agent workflow (batch gate → LSP)
>
> **Rule:** change a tool, flag, or filetype mapping in one → update all three + this file.
> Verify with `bin/lint --all` and `bin/check-tooling`.

---

## 0. Architecture — Agent Workflow (No Per-Edit Hook, Agent Fixes)

`config/agent/extensions/lint-lsp.ts` deleted — no agentic per-edit hook. Agents do **not** auto-format on `write`/`edit`; all formatting/lint/vet is batch gate `bin/lint` → LSP (see `agents/lint-lsp.md` §3). Unlike nvim (format + show, human fixes), **agents process and fix**: `bin/lint` auto-fixes formatting, then agent applies LSP code actions to resolve vet errors (retry until clean).

- **Agent batch gate (this file's focus — agent fixes):** `bin/lint [files|--all]` — one invocation per tool over `CHANGED_FILES` buckets (`PY_FILES`, `GO_FILES`, `SH_FILES`, `ZSH_FILES`, `LUA_FILES`, `TOML_FILES`, `JSON_FILES`, `YAML_FILES`, `CFN_FILES`, `MD_FILES`). File-aggregatable lint (ruff 3-pass, prettier, shfmt, stylua, tombi lint, cfn-lint, markdownlint) + package-level vet (basedpyright scoped to `PY_FILES`, golangci-lint per-package derived from changed Go dirs, lua_ls --check, zsh -n). Scoped — never workspace; `.venv` never listed (`git ls-files` excludes ignored). `basedpyright` uses `diagnosticMode: openFilesOnly`, `typeCheckingMode: standard`, `autoSearchPaths:true` — follows deps for signatures, reports only in listed files. If 3rd-party stub noise (`reportUnknownMemberType`) appears, **state it, don't auto-create `pyproject.toml`**. Agent **processes and fixes** all reported issues.
- **nvim (human edits) — not this file, see `config/nvim/README.md`:** `conform.nvim` `format_on_save` (500ms, `formatters_by_ft` §7) + `nvim-lint` on `BufEnter`/`BufWritePost` + live LSP (`basedpyright`/`gopls`/`shuck` `openFilesOnly`) — **format + show, human fixes** (LSP shows vet warnings/errors, human decides). Fast per-save; package vet (`golangci-lint`, `basedpyright "${PY_FILES[@]}"` scoped) deferred to batch gate. `lsp.formatOnWrite:false` — LSP never formats.

**Shared:** formatter map (`ruff`, `prettier`, `shfmt -ln=zsh`, `stylua`, `tombi`, `goimports`) and vet policy (scoped `openFilesOnly`, no workspace scan) are locked via 3-way SYNC. See [`README.md`](./README.md) for overall picture with both workflows (human fixes vs agent fixes).

**Boundaries:**

- No agentic hook — `lint-lsp.ts` deleted. No per-edit `basedpyright` CLI or `golangci-lint` in agents.
- Batch gate never scans workspace unscoped — `basedpyright "${PY_FILES[@]}"` only.
- Formatting is file-level (batch via `tool files...`), vet is package-level (`golangci-lint ./pkg/...` per derived pkg, not hardcoded `pkg/`). Refer to `config/nvim/README.md` for nvim-specific triggers.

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

## 2. Formatters — auto-fix in place (nvim `conform` + batch gate `bin/lint`)

Batch gate batches to **one invocation per tool** over buckets; nvim `conform` mirrors per-save.

| Extension / basename                                             | Tool            | Command (batch gate `bin/lint`)                                                                            | nvim `conform`                                     |
| ---------------------------------------------------------------- | --------------- | ---------------------------------------------------------------------------------------------------------- | -------------------------------------------------- |
| `.py`                                                            | `ruff`          | `ruff check --fix` → `ruff format` → `ruff check --select I --fix` on `${PY_FILES[@]}` (`--force-exclude`) | `ruff_fix`, `ruff_format`, `ruff_organize_imports` |
| `.go`                                                            | `goimports`     | `goimports -w` on `${GO_FILES[@]}` (batch)                                                                 | `goimports`                                        |
| `.go` (pkg)                                                      | `golangci-lint` | `golangci-lint run --fix ./<pkg>/...` per derived pkg (or `./...` if root) — package-level vet             | — (batch gate only; `gopls` covers live)           |
| `.sh`, `.bash`                                                   | `shfmt`         | `shfmt -w` on `${SH_FILES[@]}` (batch)                                                                     | `shfmt`                                            |
| `.zsh` + `.zshrc`, `.zshenv`, `.zprofile`, `.zlogin`, `.zlogout` | `shfmt`         | `shfmt -ln=zsh -w` on `${ZSH_FILES[@]}` (batch)                                                            | `shfmt_zsh` (`shfmt -ln=zsh --filename`)           |
| `.lua`                                                           | `stylua`        | `stylua` on `${LUA_FILES[@]}` (batch)                                                                      | `stylua`                                           |
| `.toml`                                                          | `tombi`         | `tombi format` on `${TOML_FILES[@]}` (batch)                                                               | `tombi`                                            |
| `.json`, `.jsonc`, `.yml`, `.yaml`, `.md`                        | `prettier`      | `prettier --write` on `${PRETTIER_FILES[@]}` (single invocation for JSON+YAML+MD)                          | `prettier`                                         |
| `.mdx`, other                                                    | —               | `trim_trailing_whitespace` (preserve CRLF, skip binary/NUL, skip invalid UTF-8)                            | `trim_whitespace` (`_` fallback)                   |
| `*`                                                              | `zsh`           | `zsh -n` syntax check per-file (zsh files, batch gate only)                                                | —                                                  |

## 3. Linters & Vet — reported after formatting (batch gate `bin/lint`)

All lint/vet batches in `bin/lint` to one invocation/tool.

| Filetype                | Tool                  | Command (batch gate `bin/lint`)                                                          | Notes                                                                                     |
| ----------------------- | --------------------- | ---------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------- |
| `.py` (lint)            | `ruff`                | `ruff check --force-exclude` on `${PY_FILES[@]}` (fix passes above)                      | file-aggregatable                                                                         |
| `.py` (vet)             | `basedpyright`        | `basedpyright "${PY_FILES[@]}"` scoped (openFilesOnly, standard)                         | follows deps for signatures, reports only in listed files; **do not expand to workspace** |
| `.go` (vet)             | `golangci-lint`       | `golangci-lint run --fix ./<pkg>/...` per derived pkg                                    | package-level, deferred from hook                                                         |
| `.lua`                  | `lua-language-server` | `lua-language-server --check --checklevel=Warning` per-file (no batch API)               | batch gate only                                                                           |
| `.toml`                 | `tombi`               | `tombi lint --quiet` on `${TOML_FILES[@]}`                                               | batch                                                                                     |
| `.md`                   | `markdownlint`        | `markdownlint` on `${MD_FILES[@]}` (batch)                                               | batch                                                                                     |
| `.yml/.yaml` (CFN only) | `cfn-lint`            | `cfn-lint` on `${CFN_FILES[@]}` (batch; filtered via `AWSTemplateFormatVersion`/`AWS::`) | batch                                                                                     |

`nvim-lint` (`lint.lua`) configures `markdownlint` + `tombi` only; `cfn-lint` via `config/nvim/lua/custom/plugins/cfn-lint.lua` (conditional on `AWSTemplateFormatVersion`/`AWS::`), and `ruff` via `conform` + `basedpyright` LSP — one linter per language.

## 4. LSP servers — live counterpart to vet (batch gate is truth, LSP is live)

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

Disabled: `pyright`, `bashls` (must stay off). `.venv` diagnostics never emitted (not open, not in `git ls-files`).

## 5. How to update safely

1. Edit **all three** sync peers (see top: batch gate buckets + tool→flag mapping).
2. If adding a tool: add to `Brewfile` + `bootstrap.sh` install block + `bin/check-tooling` (`TOOLS` or `LSP_PAIRS`) + tables above.
3. Run `bin/check-tooling` and `bin/lint --all` before opening a PR (batch mode: ~1 invocation/tool).
4. Bump `packages.md` if user-visible.

## 6. Known bootstrap gaps (fixed)

- `markdownlint-cli` was Brewfile-only; now installed via `npm i -g markdownlint-cli` in `bootstrap.sh` for Linux.
- `lua-language-server` on Linux is provided by Mason (`lua_ls`); `bin/check-tooling` finds it under `~/.local/share/nvim/mason/bin`. Ensure `nvim --headless "+MasonToolsInstallSync"` runs (bootstrap does).

## 7. References

- `bin/lint` header — design (batch gate, scoped basedpyright, ignore-noise policy)
- `config/nvim/init.lua` §7 — sync notice (formatters_by_ft)
- `config/nvim/lua/kickstart/plugins/lint.lua` — nvim-lint linters
- `agents/lint-lsp.md` — post-edit workflow (batch gate → LSP)
