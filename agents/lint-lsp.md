# Post-Edit Lint & LSP Checks

## 0. Design — Two Workflows, Different Owners

No per-edit hook — `config/agent/extensions/lint-lsp.ts` was removed. Formatting is owned by the batch gate for agents; by `conform` for humans.

- **nvim — human workflow (format + show, human fixes):** `conform.nvim` `format_on_save` in `config/nvim/init.lua` §7 with `formatters_by_ft` (`ruff_fix`/`ruff_format`/`ruff_organize_imports`, `goimports`, `shfmt`, `stylua`, `tombi`, `prettier`, `trim`). `lsp.formatOnWrite:false` — LSP never formats. `nvim-lint` (`lint.lua`) runs `markdownlint`/`tombi` on `BufEnter`/`BufWritePost`. Live LSP (`basedpyright`/`gopls`/`shuck` `openFilesOnly`) shows vet warnings/errors via virtual text/diagnostics — **nvim never auto-fixes lint/vet; up to the human to fix**.
- **Batch gate (`bin/lint`) — agentic workflow (process + fix):** shared batch gate, single invocation per tool over `CHANGED_FILES` buckets (`PY_FILES`, `GO_FILES`, `SH_FILES`, `ZSH_FILES`, `LUA_FILES`, `TOML_FILES`, `JSON_FILES`, `YAML_FILES`, `CFN_FILES`, `MD_FILES`). File-aggregatable lint (ruff 3-pass, prettier, shfmt, stylua, tombi lint, cfn-lint, markdownlint) + package-level vet (basedpyright scoped to `PY_FILES`, golangci-lint per-package derived from changed Go dirs, lua_ls --check, zsh -n) batched. Scoped — never workspace scan. `basedpyright "${PY_FILES[@]}"` with `openFilesOnly`; `golangci-lint` per-package (`./...` or `./pkg/...` derived from changed Go file dirs, not hardcoded `pkg/`). `.venv`/`site-packages` never listed (`git ls-files` excludes ignored); if stub noise (`reportUnknownMemberType`) appears, **state it, don't create `pyproject.toml`**. **Agents process and fix**: `bin/lint` auto-fixes formatting, then `pullDiagnostics` + code actions fix vet.

**Lint vs Vet vs LSP:**

- **Lint** — file-local, fast, often auto-fixable (`ruff`, `prettier`, `shfmt`, `stylua`, `tombi lint`, `markdownlint`, `cfn-lint`).
- **Vet** — cross-file/package, not auto-fixable, expensive (`basedpyright` typecheck, `golangci-lint`, `lua-language-server --check`, `zsh -n`).
- **LSP** — incremental live server (`basedpyright`, `gopls`, `shuck`, `lua_ls`) for open buffers + code actions; overlaps vet but live/approximate. Batch CLI (`bin/lint`) is CI truth; LSP is convenience. `shuck` is the only semantic shell check beyond `zsh -n`.

## 1. LSP Servers

| Language                        | Server                                           | Notes                                                         |
| ------------------------------- | ------------------------------------------------ | ------------------------------------------------------------- |
| Python                          | `basedpyright`                                   | `typeCheckingMode: standard`, `diagnosticMode: openFilesOnly` |
| Lua                             | `lua-language-server`                            | `vim` global; no formatting                                   |
| Shell (`.sh/.bash/.zsh/.zshrc`) | `shuck` (`shuck server`, roots: `.git`/`.zshrc`) |                                                               |
| JSON                            | `vscode-json-language-server`                    | no formatting                                                 |
| YAML                            | `yamlls`                                         | validation/hover/completion; no formatting                    |
| Markdown                        | `marksman`                                       |                                                               |
| Rust                            | `rust-analyzer`                                  |                                                               |
| Go                              | `gopls`                                          |                                                               |

Disabled (do not use/substitute): `pyright`, `bashls`.

## 2. Failure Policy

- Missing/unresponsive LSP → halt checks for that language, emit: `ERROR: Missing or unavailable LSP "<server>" for <file>. <reason>`
- `lint` non-zero → report verbatim `!! ERROR:` / `!! MISSING TOOLS:` / `!! FAILED CHECKS:` lines; exit codes: `0` clean, `1` check failed, `2` tool missing, `3` both.
- `lint` CLI check ≠ LSP — still error if LSP missing. Never silently skip or mark clean.
- 3rd-party `basedpyright` noise inside `.venv` is never auto-hidden via repo config — state it.

## 3. Workflow

1. **Batch gate:** `~/.dotfiles/bin/lint [files]` (only `--all` if asked — it batches to one invocation/tool). Note auto-fixes; fix failures before continuing. This covers lint (file-aggregatable) + vet (package-level, scoped to changed files).
2. **Diagnostics:** Discover LSP tools, pull diagnostics for modified/new files (workspace only if asked), fix errors then warnings (prefer LSP code actions; respect no-format servers).
3. **Re-verify:** Re-run `bin/lint` + diagnostics on edited files until clean or blocked.

LSP mid-workflow failure (crash/timeout/bad response): record exact error + server/file/step, retry once if transient, else emit `ERROR:` per §2.

## 4. Output Summary

End with four sections (`None` if empty):

- **Lint Script (`~/.dotfiles/bin/lint`):** exit code, files checked, auto-fixes, remaining errors, `!!` lines.
- **Diagnostics Fixed (LSP):** errors/warnings fixed per file + what changed.
- **Remaining Diagnostics:** unresolved issues + location + reason.
- **LSP Status & Errors:** servers responding + any `ERROR:` lines.
