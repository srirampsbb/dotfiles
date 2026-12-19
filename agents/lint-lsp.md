# AI Agent — Lint & Fix Before Commit

After batch edits, before `git commit`:

## Actions

1. **Batch gate:** `~/.dotfiles/bin/lint [files]` — no files → staged+unstaged+untracked (non-ignored); `--all` → full repo. Auto-fixes formatting (1 invocation/tool, scoped). `.venv` ignored; stub noise stated.
2. **LSP:** `pullDiagnostics` for edited files via `basedpyright` (py), `gopls` (go), `shuck` (sh/bash/zsh), `lua_ls` (lua), `jsonls` (json), `yamlls` (yaml), `marksman` (md), `rust_analyzer` (rs) — `openFilesOnly`.
3. **Fix:** address `!! FAILED CHECKS`/`!! ERROR:` (codes `1`=failed, `2`=tool missing, `3`=both) and LSP errors → warnings (prefer code actions). For complex vet (signature, import cycle, cross-file type) use holistic view: `git diff --name-only $(git merge-base HEAD main)...HEAD` → `bin/lint` all branch files, fix across package.
4. **Re-verify:** re-run `bin/lint` + diagnostics until clean or blocked. LSP timeout/crash → retry once, else `ERROR:`.

## Output (4 sections, `None` if empty)

- **Lint Script:** exit code, files checked, auto-fixes, `!!` lines.
- **Diagnostics Fixed:** per-file fixes + change.
- **Remaining Diagnostics:** unresolved + location + reason.
- **LSP Status:** servers responding + `ERROR:` lines.
