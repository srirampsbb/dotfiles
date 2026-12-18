# Post-Edit Lint & LSP Checks

After edits or validation requests: run `~/.dotfiles/bin/lint`, then LSP diagnostics.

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

## 3. Workflow

1. **Lint:** `~/.dotfiles/bin/lint [files]` (only `--all` if asked). Note auto-fixes; fix failures before continuing.
2. **Diagnostics:** Discover LSP tools, pull diagnostics for modified/new files (workspace only if asked), fix errors then warnings (prefer LSP code actions; respect no-format servers).
3. **Re-verify:** Re-run `lint` + diagnostics on edited files until clean or blocked.

LSP mid-workflow failure (crash/timeout/bad response): record exact error + server/file/step, retry once if transient, else emit `ERROR:` per §2.

## 4. Output Summary

End with four sections (`None` if empty):

- **Lint Script (`~/.dotfiles/bin/lint`):** exit code, files checked, auto-fixes, remaining errors, `!!` lines.
- **Diagnostics Fixed (LSP):** errors/warnings fixed per file + what changed.
- **Remaining Diagnostics:** unresolved issues + location + reason.
- **LSP Status & Errors:** servers responding + any `ERROR:` lines.
