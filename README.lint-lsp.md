# Agent Lint + LSP — Batch Gate

> **Scope:** agent/batch/CI workflow (process + fix). nvim human view in [`config/nvim/README.md`](config/nvim/README.md). Overall in [`README.md`](./README.md) § Linting.
>
> **SYNC 3-way:** `bin/lint` (batch gate) ↔ `config/nvim/init.lua` `formatters_by_ft` ↔ `agents/lint-lsp.md` (workflow) + this file. 1 invocation/tool, scoped. Verify with `bin/lint --all`.

## Architecture — Agent Fixes (No Per-Edit Hook)

`lint-lsp.ts` deleted — agents don't auto-format on `write`/`edit`. All via `bin/lint [files|--all]` → `pullDiagnostics` + code actions. No workspace scan; `.venv` never listed (`git ls-files`). `basedpyright` `openFilesOnly` `standard` (deps followed, only listed files reported). Stub noise stated, not hidden via `pyproject.toml`.

## Tools by Language (Agent Process + Fix)

| Language              | Format (auto-fix)                                                                  | Lint (file-local)            | Vet (package, not auto-fix)                                                   | LSP pull                     |
| --------------------- | ---------------------------------------------------------------------------------- | ---------------------------- | ----------------------------------------------------------------------------- | ---------------------------- |
| **Python**            | `ruff check --fix → ruff format → ruff check --select I --fix` on `${PY_FILES[@]}` | same `ruff` passes           | `basedpyright "${PY_FILES[@]}"` scoped `openFilesOnly`                        | `basedpyright` → agent fixes |
| **Go**                | `goimports -w` on `${GO_FILES[@]}`                                                 | —                            | `golangci-lint ./<pkg>/...` per-derived-pkg                                   | `gopls` → agent fixes        |
| **Shell** `sh`/`bash` | `shfmt -w` on `${SH_FILES[@]}`                                                     | —                            | —                                                                             | `shuck` → agent fixes        |
| **Zsh**               | `shfmt -ln=zsh -w` on `${ZSH_FILES[@]}`                                            | —                            | `zsh -n` per-file                                                             | `shuck` → agent fixes        |
| **Lua**               | `stylua` on `${LUA_FILES[@]}`                                                      | —                            | `lua --check --checklevel=Warning` per-file                                   | `lua_ls` → agent fixes       |
| **TOML**              | `tombi format` on `${TOML_FILES[@]}`                                               | `tombi lint --quiet` batched | —                                                                             | —                            |
| **JSON**              | `prettier --write` on `${PRETTIER_FILES[@]}` (JSON+YAML+MD)                        | —                            | —                                                                             | `jsonls` → agent fixes       |
| **YAML**              | `prettier --write` on `${YAML_FILES[@]}`                                           | —                            | `cfn-lint` on `${CFN_FILES[@]}` filtered (`AWSTemplateFormatVersion`/`AWS::`) | `yamlls` → agent fixes       |
| **Markdown**          | `prettier --write` on `${MD_FILES[@]}`                                             | `markdownlint` batched       | —                                                                             | `marksman` → agent fixes     |
| **Other**             | `trim` (preserve CRLF, skip binary/NUL/UTF-8)                                      | —                            | —                                                                             | —                            |

## LSP Servers (Batch Truth, Agent Fixes)

| Lang   | nvim name       | OMP key                       | Binary                        | Notes                                            |
| ------ | --------------- | ----------------------------- | ----------------------------- | ------------------------------------------------ |
| Python | `basedpyright`  | `basedpyright`                | `basedpyright`                | `standard`, `openFilesOnly`, `autoSearchPaths`   |
| Lua    | `lua_ls`        | `lua-language-server`         | `lua-language-server`         | `vim` global, no format                          |
| Shell  | `shuck`         | `shuck`                       | `shuck`                       | cargo, only semantic shell check beyond `zsh -n` |
| JSON   | `jsonls`        | `vscode-json-language-server` | `vscode-json-language-server` | no format                                        |
| YAML   | `yamlls`        | `yamlls`                      | `yaml-language-server`        | validate only                                    |
| MD     | `marksman`      | `marksman`                    | `marksman`                    | —                                                |
| Rust   | `rust_analyzer` | `rust-analyzer`               | `rust-analyzer`               | —                                                |
| Go     | `gopls`         | `gopls`                       | `gopls`                       | —                                                |

Disabled: `pyright`, `bashls`. `.venv` never emitted.

## Install Sources

| Source                        | Tools                                                                                                                                         |
| ----------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| **Brewfile**                  | `shfmt`, `prettier`, `markdownlint-cli`, `stylua`, `tombi`, `ruff`, `cfn-lint`, `goimports`, `golangci-lint`, `lua-language-server`, `neovim` |
| **bootstrap.sh `go install`** | `shfmt`, `goimports`, `golangci-lint`                                                                                                         |
| **bootstrap.sh `npm`**        | `prettier`, `markdownlint-cli`                                                                                                                |
| **bootstrap.sh `cargo`**      | `shuck-cli`→`shuck`, `zoxide`                                                                                                                 |
| **bootstrap.sh `uv tool`**    | `basedpyright`, `ruff`, `cfn-lint`, `tombi`                                                                                                   |
| **Mason**                     | `basedpyright`, `gopls`, `jsonls`, `yamlls`, `rust_analyzer`, `lua_ls`, `marksman`                                                            |
| **System**                    | `zsh` (`zsh -n`)                                                                                                                              |

`bin/check-tooling` verifies all.

## References

- `bin/lint` header — batch gate design
- `config/nvim/init.lua` §7 — formatters
- `config/nvim/lua/kickstart/plugins/lint.lua` — nvim-lint
- `agents/lint-lsp.md` — agent workflow
- `config/nvim/README.md` — nvim workflow
