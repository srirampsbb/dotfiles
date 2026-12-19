# Lint + LSP Tool Inventory

> **SYNC CONTRACT — keep these 4 in lock-step:**
>
> 1. `bin/lint` — `check_file()` per-file dispatch + package-level `golangci-lint`
> 2. `config/nvim/init.lua` — `conform.formatters_by_ft` + `config/nvim/lua/kickstart/plugins/lint.lua` `linters_by_ft`
> 3. `config/agent/extensions/lint-lsp.ts` — `stepsFor()` (pi + OMP post-edit hook)
> 4. `agents/lint-lsp.md` — agent workflow (lint first → LSP second)
>
> **Rule:** change a tool, flag, or filetype mapping in one → update all four + this file.
> Verify with `bin/lint --all` and `bin/check-tooling`.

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

## 2. Formatters — `bin/lint` auto-fixes in place (stage 1)

| Extension / basename                                             | Tool            | Command                                                                                                 | nvim `conform`                                     | `lint-lsp.ts`                                                                                                                                                      |
| ---------------------------------------------------------------- | --------------- | ------------------------------------------------------------------------------------------------------- | -------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `.py`                                                            | `ruff`          | `ruff check --fix` → `ruff format` → `ruff check --select I --fix` (`--force-exclude` honored)          | `ruff_fix`, `ruff_format`, `ruff_organize_imports` | same, with `--exit-zero` + lint JSON passthrough                                                                                                                   |
| `.go`                                                            | `goimports`     | `goimports -w` (per-file)                                                                               | `goimports`                                        | `goimports -w`                                                                                                                                                     |
| `.go` (pkg)                                                      | `golangci-lint` | `golangci-lint run --fix ./<pkg>/...` (one invocation per package with changed files; `./...` for root) | — (comment in nvim)                                | — (deferred to `bin/lint` batch/CI — too expensive + needs pkg context; see skip-rationale in `bin/lint:217` and `lint-lsp.ts:150`; LSP `gopls` covers live edits) |
| `.sh`, `.bash`                                                   | `shfmt`         | `shfmt -w`                                                                                              | `shfmt`                                            | `shfmt -w`                                                                                                                                                         |
| `.zsh` + `.zshrc`, `.zshenv`, `.zprofile`, `.zlogin`, `.zlogout` | `shfmt`         | `shfmt -ln=zsh -w`                                                                                      | `shfmt_zsh` (`shfmt -ln=zsh --filename`)           | `shfmt -ln=zsh -w`                                                                                                                                                 |
| `.lua`                                                           | `stylua`        | `stylua`                                                                                                | `stylua`                                           | `stylua`                                                                                                                                                           |
| `.toml`                                                          | `tombi`         | `tombi format`                                                                                          | `tombi`                                            | `tombi format`                                                                                                                                                     |
| `.json`, `.jsonc`, `.yml`, `.yaml`, `.md`                        | `prettier`      | `prettier --write`                                                                                      | `prettier`                                         | `prettier --write`                                                                                                                                                 |
| `.mdx`, other                                                    | —               | `trim_trailing_whitespace` (preserve CRLF, skip binary/NUL, skip invalid UTF-8)                         | `trim_whitespace` (`_` fallback)                   | `trim`                                                                                                                                                             |
| `*`                                                              | `zsh`           | `zsh -n` syntax check (zsh files, `bin/lint` only)                                                      | —                                                  | —                                                                                                                                                                  |

## 3. Linters — reported after formatting (stage 2)

Only findings on **changed lines** are surfaced by `lint-lsp.ts` (via `git diff --no-index --unified=0` ranges); `bin/lint` reports all.

| Filetype                | Tool                  | Command                                              | Parse                                                                                                                             |
| ----------------------- | --------------------- | ---------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| `.py`                   | `ruff`                | `ruff check --output-format json --force-exclude`    | JSON `code + message` @ `location.row`                                                                                            |
| `.lua`                  | `lua-language-server` | `lua-language-server --check --checklevel=Warning`   | (`bin/lint` only)                                                                                                                 |
| `.toml`                 | `tombi`               | `tombi lint --quiet` / `--diagnostics-format github` | GitHub `::error line=N::msg`                                                                                                      |
| `.md`                   | `markdownlint`        | `markdownlint --json`                                | JSON `ruleNames + ruleDescription`                                                                                                |
| `.yml/.yaml` (CFN only) | `cfn-lint`            | `cfn-lint --format json --non-zero-exit-code none`   | JSON `Rule.Id + Message` @ `Location.Start.LineNumber`; triggered when file contains `AWSTemplateFormatVersion` or `Type: …AWS::` |

`nvim-lint` (`lint.lua`) configures `markdownlint` + `tombi` only; `cfn-lint` is wired via `config/nvim/lua/custom/plugins/cfn-lint.lua` (conditional on `AWSTemplateFormatVersion`/`AWS::`), and `ruff` for Python is via `conform` (fix/format/imports) + `basedpyright` LSP — not duplicated in `nvim-lint` to keep **one linter per language** and avoid duplicate diagnostics.

> **Why `lint-lsp.ts` skips `zsh -n`, `lua-language-server --check`, `basedpyright` CLI, `golangci-lint`:**
> These are covered by LSP diagnostics in `agents/lint-lsp.md` step 2 (`shuck`, `lua_ls`, `basedpyright`, `gopls`). Spawning them per-edit would be slow/incorrect (`golangci-lint` needs package-level context, `basedpyright` scans the workspace). `bin/lint` stays the batch/CI fallback that runs them all — the extension stays fast and scoped to changed lines.

## 4. LSP servers — `agents/lint-lsp.md` stage 2

| Language | nvim name       | OMP `lsp.json` key            | Binary                                          | Notes                                                                            |
| -------- | --------------- | ----------------------------- | ----------------------------------------------- | -------------------------------------------------------------------------------- |
| Python   | `basedpyright`  | `basedpyright`                | `basedpyright`                                  | `typeCheckingMode: standard`, `diagnosticMode: openFilesOnly`, `autoSearchPaths` |
| Lua      | `lua_ls`        | `lua-language-server`         | `lua-language-server`                           | `vim` global, `format.enable: false`                                             |
| Shell    | `shuck`         | `shuck`                       | `shuck` (`shuck server`, roots `.git`/`.zshrc`) | cargo-installed, Mason ignored                                                   |
| JSON     | `jsonls`        | `vscode-json-language-server` | `vscode-json-language-server`                   | `provideFormatter: false`                                                        |
| YAML     | `yamlls`        | `yamlls`                      | `yaml-language-server`                          | `validate/hover/completion`, no format                                           |
| Markdown | `marksman`      | `marksman`                    | `marksman`                                      |                                                                                  |
| Rust     | `rust_analyzer` | `rust-analyzer`               | `rust-analyzer`                                 |                                                                                  |
| Go       | `gopls`         | `gopls`                       | `gopls`                                         |                                                                                  |

Disabled: `pyright`, `bashls` (must stay off).

## 5. How to update safely

1. Edit **all four** sync peers (see top).
2. If adding a tool: add to `Brewfile` + `bootstrap.sh` install block + `bin/check-tooling` (`TOOLS` or `LSP_PAIRS`) + this table.
3. Run `bin/check-tooling` and `bin/lint --all` before opening a PR.
4. Bump `packages.md` if user-visible.

## 6. Known bootstrap gaps (fixed)

- `markdownlint-cli` was Brewfile-only; now installed via `npm i -g markdownlint-cli` in `bootstrap.sh` for Linux.
- `lua-language-server` on Linux is provided by Mason (`lua_ls`); `bin/check-tooling` finds it under `~/.local/share/nvim/mason/bin`. Ensure `nvim --headless "+MasonToolsInstallSync"` runs (bootstrap does).

## 7. References

- `bin/lint` header — sync notice
- `config/nvim/init.lua` §7 — sync notice
- `config/agent/extensions/lint-lsp.ts` — sync notice
- `config/nvim/lua/kickstart/plugins/lint.lua` — sync notice
- `agents/lint-lsp.md` — post-edit workflow
