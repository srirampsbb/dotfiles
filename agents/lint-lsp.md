# Post-Edit Lint & LSP Checks

## 0. Design — Two Layers, Not Redundant

- **Tier 1 — Per-edit hook (`config/agent/extensions/lint-lsp.ts`):** **pi + OMP only — does NOT run in nvim** (nvim's parallel Tier 1 is `conform.nvim` `format_on_save` in `init.lua` §7 with same `formatters_by_ft`; `lsp.formatOnWrite:false` there is nvim-only). File-level, cheap, mutating. Runs only **formatters** (`ruff --fix`/`ruff format`/`ruff --select I`, `goimports -w`, `shfmt [-ln=zsh] -w`, `stylua`, `tombi format`, `prettier --write`, `trim`) on the single file the agent just wrote. No lint/vet here — that batches better. Reports `additionalContext` on formatter failure only.
- **Tier 2+3 — Batch gate (`bin/lint`):** file-aggregatable lint + package-level vet, **one invocation per tool** batched over `CHANGED_FILES` buckets (`PY_FILES`, `GO_FILES`, `SH_FILES`, `ZSH_FILES`, `LUA_FILES`, `TOML_FILES`, `JSON_FILES`, `YAML_FILES`, `CFN_FILES`, `MD_FILES`). Scoped — never workspace scan. `basedpyright "${PY_FILES[@]}"` scoped to changed files with `openFilesOnly` (follows deps for signatures, reports only in listed files); `golangci-lint` per-package (`./...` or `./pkg/...` derived from changed Go file dirs, not hardcoded `pkg/`). `.venv`/`site-packages` never listed (`git ls-files` excludes ignored); if stub noise (`reportUnknownMemberType`) appears, **state it, don't create `pyproject.toml`** to auto-ignore.
- **Formatting is file-level, vet is package-level** — hook does formatting at file-level (cheap, parallelizable via `prettier --write files...` etc); vet needs package context so it lives in batch gate + live LSP, not per-file CLI.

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

1. **Hook (automatic):** `lint-lsp.ts` formats the file the agent just edited. Fix formatter failures it reports before continuing.
2. **Batch gate:** `~/.dotfiles/bin/lint [files]` (only `--all` if asked — it batches to one invocation/tool; do not re-run per-file). Note auto-fixes; fix failures before continuing. This covers lint (file-aggregatable) + vet (package-level, scoped to changed files).
3. **Diagnostics:** Discover LSP tools, pull diagnostics for modified/new files (workspace only if asked), fix errors then warnings (prefer LSP code actions; respect no-format servers). LSP here is vet's live counterpart — batch CLI is truth, LSP is live.
4. **Re-verify:** Re-run `bin/lint` + diagnostics on edited files until clean or blocked.

LSP mid-workflow failure (crash/timeout/bad response): record exact error + server/file/step, retry once if transient, else emit `ERROR:` per §2.

## 4. Output Summary

End with four sections (`None` if empty):

- **Hook (`lint-lsp.ts`):** formatter results for edited file(s).
- **Lint Script (`~/.dotfiles/bin/lint`):** exit code, files checked, auto-fixes, remaining errors, `!!` lines.
- **Diagnostics Fixed (LSP):** errors/warnings fixed per file + what changed.
- **Remaining Diagnostics:** unresolved issues + location + reason.
- **LSP Status & Errors:** servers responding + any `ERROR:` lines.
