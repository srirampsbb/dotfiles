# Post-Edit Lint and LSP Checks

## Code Checking, Formatting & LSP Remediation

After making code changes (or when asked to validate code), run
`~/.dotfiles/bin/lint` first to format/lint/vet, and then verify diagnostics
using the configured Language Server Protocol (LSP) tools.

### 1. Configured Language Servers

- **Python**: `basedpyright`. `typeCheckingMode: standard`,
  `diagnosticMode: openFilesOnly` (target modified files directly).
- **Lua**: `lua-language-server`. `vim` is a configured global. Formatting is
  disabled.
- **Shell** (`.sh`, `.bash`, `.zsh`, `.zshrc`): `shuck`. Invoked as
  `shuck server`; root markers: `.git`, `.zshrc`.
- **JSON**: `vscode-json-language-server`. Formatting is disabled
  (`provideFormatter: false`).
- **YAML**: `yamlls`. Validation/hover/completion enabled. Formatting is
  disabled.
- **Markdown**: `marksman`. Default settings.
- **Rust**: `rust-analyzer`. Default settings.
- **Go**: `gopls`. Default settings.

**Explicitly Disabled (do NOT use and do NOT treat as missing):**

- `pyright` (replaced by `basedpyright`)
- `bashls` (replaced by `shuck`)

### 2. Missing Tool & LSP Policy (Fail Loudly)

Before reporting any file as clean, verify that both the expected LSP and the
tools invoked by `~/.dotfiles/bin/lint` were available and passed.

- **Missing/unresponsive LSP:** Halt the LSP check for that language and
  report: `ERROR: Missing or unavailable LSP "<server>" for <file>. <reason>`
  (include the exact error/reason).
- **Non-zero exit from `lint`:** Capture both stdout and stderr. Exit code
  bitmask: `0` = all passed, `1` = one or more checks failed, `2` = one or more
  required tools missing from `PATH`, `3` = both. Report any `!! ERROR:`,
  `!! MISSING TOOLS:`, or `!! FAILED CHECKS` lines verbatim.
- Do **not** silently skip a file, report it as "clean," or silently substitute
  a disabled server (`pyright`, `bashls`).
- Even if `lint` ran `basedpyright` or `lua-language-server` as a CLI, that does
  **not** excuse a missing LSP server. Still emit the `ERROR:` line for the
  missing LSP and label the script output as **CLI check, not LSP**.

### 3. Workflow

#### Step 1: Run `~/.dotfiles/bin/lint`

- For modified and newly created files: run `~/.dotfiles/bin/lint` (or pass
  explicit file paths to narrow scope).
- Only use `--all` if explicitly requested.
- Note any files modified in place by formatters/auto-fixers, and fix any
  reported check failures before proceeding (or note clear blockers).

#### Step 2: Run LSP Diagnostics

1. **Discover available LSP tools** for diagnostics, hover/type info, or code
   actions. Do not assume harness-specific tool names.
2. **Pull diagnostics** for all modified/new files using the expected server
   from Section 1 (expand to the full workspace only if requested).
3. **Fix errors first, then warnings**, keeping edits minimal and idiomatic. Use
   LSP-provided code actions/quick-fixes when available and safe. Do not invoke
   LSP formatting on servers where formatting is disabled.
4. **Re-run affected checks** after edits (re-run
   `~/.dotfiles/bin/lint <edited-files>` if code changed, then re-query LSP
   diagnostics) to confirm fixes did not introduce new issues. Repeat until
   clean or you hit a clear blocker (e.g., ambiguous requirement, unrelated
   legacy code, or missing dependency).

### 4. Handling Other LSP Communication Errors

If an active LSP fails mid-workflow (e.g., crash, timeout, malformed response,
or stale index):

- Record the **exact error message**, the affected server/language/file(s), and
  which step failed.
- If the failure appears transient (e.g., timeout or uninitialized server),
  retry once.
- If it still fails, emit an `ERROR:` line as defined in Section 2 rather than
  treating the file as clean.

### 5. Required Output Summary

End your response with a concise report using these four sections (write `None`
when empty):

- **Lint Script (`~/.dotfiles/bin/lint`):** Exit code, files checked, auto-fixes
  applied, remaining errors, and any `!! MISSING TOOLS:` / `!! FAILED CHECKS` /
  `!! ERROR:` lines.
- **Diagnostics Fixed (LSP):** Count of errors and warnings resolved, grouped by
  file (with a short note on what changed).
- **Remaining Diagnostics:** Any unresolved errors/warnings, their locations, and
  why they were left alone.
- **LSP Status & Errors:** Which configured server(s) responded successfully,
  plus any `ERROR:` entries for missing, unavailable, or failing LSPs.
