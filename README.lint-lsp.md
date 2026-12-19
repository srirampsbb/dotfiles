# Lint + LSP Tool Inventory

> **SYNC CONTRACT — keep these 4 in lock-step:**
>
> 1. `bin/lint` — batch buckets + batched tool invocations (Tier 2+3 gate; 1 invocation/tool)
> 2. `config/nvim/init.lua` — `conform.formatters_by_ft` + `config/nvim/lua/kickstart/plugins/lint.lua` `linters_by_ft`
> 3. `config/agent/extensions/lint-lsp.ts` — format-only `stepsFor()` (Tier 1 per-edit hook; pi + OMP)
> 4. `agents/lint-lsp.md` — agent workflow (hook format → batch gate → LSP)
>
> **Rule:** change a tool, flag, or filetype mapping in one → update all four + this file.
> Verify with `bin/lint --all` and `bin/check-tooling`.

---

## 0. Architecture — Tier 1 Hook vs Tier 2+3 Batch Gate

- **Tier 1 — Per-edit hook (`lint-lsp.ts`):** **pi + OMP agentic harnesses only — does NOT run in nvim.** File-level, cheap, mutating. Only **formatters** (`ruff`, `prettier`, `shfmt`, `stylua`, `tombi format`, `trim`, `goimports`) on the single file just written via `write`/`edit` tool. No lint/vet — those batch better. Reports formatter failures as `additionalContext`. `lsp.formatOnWrite:false` in `init.lua` §7 is nvim-only (`conform` owns nvim formatting); the hook is the formatter of record for agent edits that bypass nvim. nvim's parallel Tier 1 is `conform.nvim` `format_on_save` (same `formatters_by_ft` mapping, 500ms); the hook mirrors it for pi/OMP.
- **Tier 2+3 — Batch gate (`bin/lint`):** shared by nvim and agents. One invocation per tool over `CHANGED_FILES` buckets (`PY_FILES`, `GO_FILES`, `SH_FILES`, `ZSH_FILES`, `LUA_FILES`, `TOML_FILES`, `JSON_FILES`, `YAML_FILES`, `CFN_FILES`, `MD_FILES`). File-aggregatable lint (ruff 3-pass, prettier, shfmt, stylua, tombi lint, cfn-lint, markdownlint) + package-level vet (basedpyright scoped to `PY_FILES`, golangci-lint per-package derived from changed Go dirs, lua_ls --check, zsh -n). Scoped — never workspace; `.venv` never listed (`git ls-files` excludes ignored). `basedpyright` uses `diagnosticMode: openFilesOnly`, `typeCheckingMode: standard`, `autoSearchPaths:true` — follows deps for signatures, reports only in listed files. If 3rd-party stub noise (`reportUnknownMemberType`) appears, **state it, don't auto-create `pyproject.toml`**.

**Function:** hook fixes formatting instantly for agent edits; batch gate gives full lint/vet inputs for agent to determine subset to fix.

**Boundaries:**

- Hook never spawns `basedpyright` CLI or `golangci-lint` (needs package context, 10-100x cost) — delegated to batch gate. Hook also never assumes workspace scan — changed-files only. Full picture is `bin/lint --all` gate.
- Batch gate never scans workspace unscoped — `basedpyright "${PY_FILES[@]}"` only.
- nvim never runs the hook; pi/OMP never run `conform`. SYNC contract keeps their formatter maps identical.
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

## 2. Formatters — auto-fix in place (Tier 1 hook + Tier 2+3 batch)

Batch gate `bin/lint` batches to **one invocation per tool** over buckets; hook `lint-lsp.ts` mirrors nvim `conform` per-file.

| Extension / basename                                             | Tool            | Command (batch gate `bin/lint`)                                                                            | nvim `conform`                                     | Hook `lint-lsp.ts` (Tier 1)                                                       |
| ---------------------------------------------------------------- | --------------- | ---------------------------------------------------------------------------------------------------------- | -------------------------------------------------- | --------------------------------------------------------------------------------- |
| `.py`                                                            | `ruff`          | `ruff check --fix` → `ruff format` → `ruff check --select I --fix` on `${PY_FILES[@]}` (`--force-exclude`) | `ruff_fix`, `ruff_format`, `ruff_organize_imports` | same 3 `ruff` file-level, `--exit-zero`                                           |
| `.go`                                                            | `goimports`     | `goimports -w` on `${GO_FILES[@]}` (batch)                                                                 | `goimports`                                        | `goimports -w` file                                                               |
| `.go` (pkg)                                                      | `golangci-lint` | `golangci-lint run --fix ./<pkg>/...` per derived pkg (or `./...` if root) — package-level vet             | —                                                  | — (deferred to batch gate; expensive, needs pkg context; LSP `gopls` covers live) |
| `.sh`, `.bash`                                                   | `shfmt`         | `shfmt -w` on `${SH_FILES[@]}` (batch)                                                                     | `shfmt`                                            | `shfmt -w` file                                                                   |
| `.zsh` + `.zshrc`, `.zshenv`, `.zprofile`, `.zlogin`, `.zlogout` | `shfmt`         | `shfmt -ln=zsh -w` on `${ZSH_FILES[@]}` (batch)                                                            | `shfmt_zsh` (`shfmt -ln=zsh --filename`)           | `shfmt -ln=zsh -w` file                                                           |
| `.lua`                                                           | `stylua`        | `stylua` on `${LUA_FILES[@]}` (batch)                                                                      | `stylua`                                           | `stylua` file                                                                     |
| `.toml`                                                          | `tombi`         | `tombi format` on `${TOML_FILES[@]}` (batch)                                                               | `tombi`                                            | `tombi format` file                                                               |
| `.json`, `.jsonc`, `.yml`, `.yaml`, `.md`                        | `prettier`      | `prettier --write` on `${PRETTIER_FILES[@]}` (single invocation for JSON+YAML+MD)                          | `prettier`                                         | `prettier --write` file                                                           |
| `.mdx`, other                                                    | —               | `trim_trailing_whitespace` (preserve CRLF, skip binary/NUL, skip invalid UTF-8)                            | `trim_whitespace` (`_` fallback)                   | `trim`                                                                            |
| `*`                                                              | `zsh`           | `zsh -n` syntax check per-file (zsh files, batch gate only)                                                | —                                                  | —                                                                                 |

## 3. Linters & Vet — reported after formatting (Tier 2+3 batch gate; hook is format-only)

Hook `lint-lsp.ts` is **format-only** — no `ruff --json`/`markdownlint`/`cfn-lint`/`tombi lint` there. They batch in `bin/lint` to one invocation/tool.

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

> **Why hook skips vet/lint:** `zsh -n`, `lua-language-server --check`, `basedpyright` CLI, `golangci-lint` are either covered by live LSP (`shuck`, `lua_ls`, `basedpyright`, `gopls` with `openFilesOnly`) or too expensive per-edit (package context, workspace scan). `bin/lint` is the batch/CI fallback that runs them batched and scoped. Hook stays fast and scoped to the edited file.

## 4. LSP servers — live counterpart to vet (Tier 1 live, Tier 3 truth is batch)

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

1. Edit **all four** sync peers (see top: batch gate buckets + tool→flag mapping).
2. If adding a tool: add to `Brewfile` + `bootstrap.sh` install block + `bin/check-tooling` (`TOOLS` or `LSP_PAIRS`) + tables above.
3. Run `bin/check-tooling` and `bin/lint --all` before opening a PR (batch mode: ~1 invocation/tool).
4. Bump `packages.md` if user-visible.

## 6. Known bootstrap gaps (fixed)

- `markdownlint-cli` was Brewfile-only; now installed via `npm i -g markdownlint-cli` in `bootstrap.sh` for Linux.
- `lua-language-server` on Linux is provided by Mason (`lua_ls`); `bin/check-tooling` finds it under `~/.local/share/nvim/mason/bin`. Ensure `nvim --headless "+MasonToolsInstallSync"` runs (bootstrap does).

## 7. References

- `bin/lint` header — design (Tier 1 vs Tier 2+3), batch buckets, scoped basedpyright, ignore-noise policy
- `config/nvim/init.lua` §7 — sync notice (formatters_by_ft)
- `config/agent/extensions/lint-lsp.ts` — Tier 1 format-only, boundaries
- `config/nvim/lua/kickstart/plugins/lint.lua` — nvim-lint linters
- `agents/lint-lsp.md` — post-edit workflow (hook → batch gate → LSP)
