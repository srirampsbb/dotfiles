# Post-Edit Lint & LSP Checks

## 0. Design — Two Workflows

- **nvim — human workflow:** `conform` format on save + `nvim-lint` + live LSP (`basedpyright`/`gopls`/`shuck` `openFilesOnly`). Formats + shows diagnostics, **human fixes**. See `config/nvim/README.md`.
- **Agents — agentic workflow:** `bin/lint` batch gate (1 invocation/tool, scoped) → `pullDiagnostics` + code actions. **Agent fixes**. This file is the agent workflow. Overall in `README.md`.

`.venv` never listed (`git ls-files`); `basedpyright` scoped `openFilesOnly`; stub noise stated, not hidden.

## 1. LSP Servers

| Lang   | Server                        | Notes                       |
| ------ | ----------------------------- | --------------------------- |
| Python | `basedpyright`                | `standard`, `openFilesOnly` |
| Lua    | `lua-language-server`         | `vim` global, no format     |
| Shell  | `shuck`                       | `.sh/.bash/.zsh/.zshrc`     |
| JSON   | `vscode-json-language-server` | no format                   |
| YAML   | `yamlls`                      | validate only               |
| MD     | `marksman`                    | —                           |
| Rust   | `rust_analyzer`               | —                           |
| Go     | `gopls`                       | —                           |

Disabled: `pyright`, `bashls`.

## 2. Failure Policy

- Missing LSP → `ERROR: Missing or unavailable LSP "<server>" for <file>. <reason>`
- `lint` non-zero → verbatim `!! ERROR:`/`!! MISSING TOOLS:`/`!! FAILED CHECKS:`; codes `0` clean, `1` failed, `2` tool missing, `3` both.
- `lint` ≠ LSP — error if either missing.

## 3. Workflow (Agent Process + Fix)

1. **Batch gate:** `~/.dotfiles/bin/lint [files]` (only `--all` if asked; 1 invocation/tool). Auto-fixes formatting; fix failures.
2. **Diagnostics:** `pullDiagnostics` for modified files (workspace if asked). Fix errors → warnings via code actions.
3. **Re-verify:** re-run `bin/lint` + diagnostics until clean or blocked.

Transient LSP failure: retry once, else `ERROR:`.

## 4. Output Summary

`None` if empty.

- **Lint Script:** exit code, files checked, auto-fixes, remaining `!!` lines.
- **Diagnostics Fixed:** per-file fixes + what changed.
- **Remaining Diagnostics:** unresolved + location + reason.
- **LSP Status:** servers responding + `ERROR:` lines.
