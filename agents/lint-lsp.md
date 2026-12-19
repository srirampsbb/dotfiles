# AI Agent — Lint & Fix Before Commit

After editing files in a batch, before `git commit`: format, lint, vet, and fix.

## Run

```bash
~/.dotfiles/bin/lint [files]      # no files → auto-detect staged + unstaged + untracked (non-ignored); --all → full repo (git ls-files)
# then
pullDiagnostics for modified files  # via LSP: basedpyright (py), gopls (go), shuck (sh/bash/zsh), lua_ls (lua), jsonls (json), yamlls (yaml), marksman (md), rust_analyzer (rs) — openFilesOnly
```

- `bin/lint` auto-fixes formatting (`ruff`, `prettier`, `shfmt`, `stylua`, `tombi`, `goimports`) — 1 invocation/tool, scoped to changed files. `.venv` ignored; stub noise (`reportUnknownMemberType`) stated, not hidden.
- Vet is package-level (`basedpyright "${PY_FILES[@]}"` scoped, `golangci-lint ./<pkg>/...`, `zsh -n`, `lua --check`) — shown in `bin/lint` + LSP. **you fix** via code actions.

## Fix

1. Address `bin/lint` `!! FAILED CHECKS` / `!! ERROR:` (exit `1`=failed, `2`=tool missing, `3`=both) — re-run until clean.
2. Pull LSP diagnostics for edited files, fix errors → warnings (prefer code actions).
   - **Complex vet/LSP (signature change, import cycle, cross-file type):** take holistic view — `git diff --name-only $(git merge-base HEAD main)...HEAD` (or `main...HEAD`) → run `bin/lint` on all branch files and fix across package, not just the error's file.
3. Re-run `bin/lint` + diagnostics until clean or blocked.

LSP timeout/crash: retry once, else emit `ERROR: Missing or unavailable LSP "<server>" for <file>. <reason>`.

## Output (4 sections, `None` if empty)

- **Lint Script:** exit code, files checked, auto-fixes, `!!` lines.
- **Diagnostics Fixed:** per-file fixes + change.
- **Remaining Diagnostics:** unresolved + location + reason.
- **LSP Status:** servers responding + `ERROR:` lines.
