# dotfiles

This repo provisions a fresh machine (macOS or Rocky Linux 8+) via [`bootstrap.sh`](./bootstrap.sh). It's safe to re-run.

## Quick start

```bash
git clone git@github.com-personal:srirampsbb/dotfiles.git ~/.dotfiles
cd ~/.dotfiles
./bootstrap.sh
```

Override repo location: `DOTFILES=/path/to/repo ./bootstrap.sh`.

---

## What bootstrap.sh does

### 1. Git submodules

- `git submodule update --init --recursive`
- Submodules: `config/nvim` → [`git@github.com-personal:srirampsbb/nvim-config.git`](https://github.com-personal/srirampsbb/nvim-config.git)

### 2. OS packages

**macOS (Darwin)**

- Installs Homebrew if missing (non-interactive)
- Sets up Homebrew env (`/opt/homebrew` or `/usr/local`)
- Runs `brew bundle --file Brewfile`

**Rocky Linux 8 / RHEL family (Linux)**

- Installs base tools via `dnf` (git, zsh, curl/wget, util-linux-user)
- Enables EPEL and CRB/Powertools
- Installs CLI/editor tools via dnf (fzf, ripgrep, jq, fd-find→fd, neovim, tree-sitter, python3, nodejs/npm, go, build deps)
- Tries bat/eza, gh, shfmt/stylua/prettier/golangci-lint/lua-language-server if available
- Skips GUI casks (wezterm/Nerd Font); logs guidance
- Notes optional tools (herdr/opencode/yazi) if not packaged

See [packages.md](./packages.md) for the full list of packages.

### 3. Language packages

- **Rust/cargo**: if `cargo` missing, installs `rustup` (minimal profile) and sources env; then `cargo install shuck-cli zoxide`
- **Go**: logs `$(go env GOPATH)/bin` (gopls handled by nvim/mason)
- **npm**: no global packages by default
- **uv**: installs `uv` via official script if missing; runs `uv tool install basedpyright`

Creates `~/.local/bin` and `~/.cargo/bin` as needed.

### 4. Symlinks (Option A)

Keeps real `~/.config` dirs so runtime state (sockets/logs/caches, `service.json`) stays outside git.

| Target              | Source                                                  |
| ------------------- | ------------------------------------------------------- |
| `~/.zshrc`          | `zsh/zshrc`                                             |
| `~/.bashrc`         | `bash/bashrc` (prompt + PATH only)                      |
| `~/.bash_profile`   | `bash/bash_profile` (symlinked, or appended if present) |
| `~/.config/nvim`    | `config/nvim` (submodule)                               |
| `~/.config/wezterm` | `config/wezterm` (linked only if present)               |

**opencode** (real dir; runtime preserved):

- Moves `service.json` to real config if present; links `cli.json`, `tui.json`, `commands/`

**herdr** (real dir):

- Links only `config.toml`

### 5. Misc

- Installs zsh if needed but leaves the existing login shell unchanged

---

## Python version

`zsh/zshrc` pins which Homebrew Python `python`, `python3`, `pip`, and `pip3`
resolve to, through a single variable:

```zsh
HOMEBREW_PYTHON_VERSION=3.14
```

Homebrew's versioned Python is keg-only: it links only `python3.14` into
`$HOMEBREW_PREFIX/bin`, while the unversioned `python`/`python3`/`pip`/`pip3`
symlinks live in `$HOMEBREW_PREFIX/opt/python@<version>/libexec/bin`. The `zshrc`
prepends that directory to `PATH`, so both names point at the pinned version and
take precedence over `/usr/bin/python3`.

The variable is the single source of truth for the shell, but the version also
appears in the `Brewfile` formula name — keep the two in sync:

| Place       | Value                          |
| ----------- | ------------------------------ |
| `zsh/zshrc` | `HOMEBREW_PYTHON_VERSION=3.14` |
| `Brewfile`  | `brew "python@3.14"`           |

To upgrade (e.g. to 3.15):

1. Set `HOMEBREW_PYTHON_VERSION=3.15` in `zsh/zshrc`.
2. Change the `Brewfile` line to `brew "python@3.15"`.
3. Install it — `brew install python@3.15` or re-run `./bootstrap.sh`.
4. `exec zsh` (or open a new terminal) to pick up the new `PATH`.

---

## Directory layout

```
.
├── Brewfile
├── bootstrap.sh
├── packages.md
├── bash/
│   ├── bashrc
│   ├── bash_profile
│   └── aliases.sh
├── config/
│   ├── herdr/config.toml
│   ├── nvim/          # git submodule
│   ├── opencode/
│   │   ├── cli.json
│   │   ├── commands/
│   │   │   ├── code-checker.md
│   │   │   └── code-checker.zsh
│   │   └── tui.json
│   └── wezterm/wezterm.lua
└── zsh/
    ├── aliases.zsh
    ├── git-functions.zsh
    ├── jira/
    │   ├── _jira_common
    │   ├── _create_ticket
    │   ├── jira
    │   ├── describe_ticket
    │   ├── create_ticket
    │   ├── update_ticket
    │   ├── list_tickets
    │   ├── my_filed_tickets
    │   ├── my_resolved_tickets
    │   ├── my_open_tickets
    │   └── show_epic_summary
    └── zshrc
```

## Linting & Formatting — Two Workflows (Compare)

> **TL;DR:** nvim **formats on save + shows diagnostics** (human fixes); agents/batch/CI **format+lint+vet via `bin/lint` then fix** (agent fixes). Same formatter/linter map, different trigger and ownership. Sync contract in [`README.lint-lsp.md`](./README.lint-lsp.md) (agents), workflow in [`agents/lint-lsp.md`](agents/lint-lsp.md) (agents), nvim details in [`config/nvim/README.md`](config/nvim/README.md).

| Language                                       | nvim — human workflow (format + show, human fixes)                                                                                                                                                                                                                                                                         | Agents — agentic workflow (process + fix)                                                                                                                                                                                                                                                                                                                            |
| ---------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Python**                                     | **Format:** `conform` `ruff_fix` → `ruff_format` → `ruff_organize_imports` on save (500ms). **Lint:** `nvim-lint` `ruff` (non-fixable `E`/`F`/`B`) + `basedpyright` LSP `standard` live. **Vet (deferred):** `basedpyright` CLI scoped `"${PY_FILES[@]}"` not run in nvim — batch gate only. Human fixes shown diagnostics. | **Format:** `bin/lint` `ruff check --fix` → `ruff format` → `ruff check --select I --fix` on `${PY_FILES[@]}` batched. **Lint:** same `ruff` passes (auto-fix). **Vet:** `bin/lint` `basedpyright "${PY_FILES[@]}"` scoped `openFilesOnly` (follows deps, reports only in listed files; batched). **LSP:** `pullDiagnostics` then code actions; agent **fixes** all. |
| **Go**                                         | **Format:** `conform` `goimports` on save. **Vet:** `gopls` live (approx). `golangci-lint` per-pkg **deferred** to batch (needs package context).                                                                                                                                                                          | **Format:** `bin/lint` `goimports -w` on `${GO_FILES[@]}` batched. **Vet:** `bin/lint` `golangci-lint run --fix ./<pkg>/...` per derived pkg (or `./...`) — package-level. **LSP:** `gopls` `pullDiagnostics`; agent fixes.                                                                                                                                          |
| **Shell** `sh`/`bash`                          | **Format:** `conform` `shfmt -w` on save. **Lint:** `shuck` LSP live (semantic).                                                                                                                                                                                                                                           | **Format:** `bin/lint` `shfmt -w` on `${SH_FILES[@]}` batched. **Lint:** `shuck` `pullDiagnostics`; agent fixes.                                                                                                                                                                                                                                                     |
| **Zsh** (incl. `.zshrc`/`.zshenv`/`.zprofile`) | **Format:** `conform` `shfmt_zsh` (`shfmt -ln=zsh --filename`) on save. **Lint:** `shuck` live. `zsh -n` syntax check **deferred** to batch.                                                                                                                                                                               | **Format:** `bin/lint` `shfmt -ln=zsh -w` on `${ZSH_FILES[@]}` batched. **Vet:** `bin/lint` `zsh -n` per-file (syntax). **Lint:** `shuck`; agent fixes.                                                                                                                                                                                                              |
| **Lua**                                        | **Format:** `conform` `stylua` on save. **Lint:** `lua_ls` live (`format.enable:false`, `vim` global). `lua-language-server --check` **deferred** to batch.                                                                                                                                                                | **Format:** `bin/lint` `stylua` on `${LUA_FILES[@]}` batched. **Vet:** `bin/lint` `lua-language-server --check --checklevel=Warning` per-file (no batch API). **LSP:** `lua_ls`; agent fixes.                                                                                                                                                                        |
| **TOML**                                       | **Format:** `conform` `tombi format` on save. **Lint:** `nvim-lint` `tombi` on `BufEnter`/`BufWritePost`.                                                                                                                                                                                                                  | **Format:** `bin/lint` `tombi format` on `${TOML_FILES[@]}` batched. **Lint:** `bin/lint` `tombi lint --quiet` on `${TOML_FILES[@]}` batched. Agent fixes.                                                                                                                                                                                                           |
| **JSON**/`JSONC`                               | **Format:** `conform` `prettier` on save.                                                                                                                                                                                                                                                                                  | **Format:** `bin/lint` `prettier --write` on `${JSON_FILES[@]}` (single `PRETTIER_FILES` invocation). Agent fixes.                                                                                                                                                                                                                                                   |
| **YAML** (`yml`/`yaml`)                        | **Format:** `conform` `prettier` on save. **Lint (CFN):** `nvim-lint` `cfn-lint` via `lua/custom/plugins/cfn-lint.lua` when `AWSTemplateFormatVersion`/`AWS::` present.                                                                                                                                                    | **Format:** `bin/lint` `prettier --write` on `${YAML_FILES[@]}`. **Lint:** `bin/lint` `cfn-lint` on `${CFN_FILES[@]}` batched (filtered). Agent fixes.                                                                                                                                                                                                               |
| **Markdown**                                   | **Format:** `conform` `prettier` on save. **Lint:** `nvim-lint` `markdownlint` on `BufEnter`/`BufWritePost`.                                                                                                                                                                                                               | **Format:** `bin/lint` `prettier --write` on `${MD_FILES[@]}` (part of `PRETTIER_FILES`). **Lint:** `bin/lint` `markdownlint` on `${MD_FILES[@]}` batched. Agent fixes.                                                                                                                                                                                              |
| **Other** (`mdx` etc)                          | **Format:** `conform` `_` → `trim_whitespace` (preserve CRLF, skip binary/NUL/invalid UTF-8).                                                                                                                                                                                                                              | **Format:** `bin/lint` `trim_trailing_whitespace` (same guards) per-file fallback. Agent leaves as-is.                                                                                                                                                                                                                                                               |

**Ownership:** nvim **shows** lint/vet warnings/errors (virtual text) but never auto-fixes beyond formatting — **human fixes**. Agents **process and fix**: `bin/lint` auto-fixes formatting, then `pullDiagnostics` + code actions fix vet. See [`config/nvim/README.md`](config/nvim/README.md) for nvim-only view, [`README.lint-lsp.md`](./README.lint-lsp.md) for agent-only view. **Shared:** formatter/linter map and vet policy (`typeCheckingMode:standard`, `openFilesOnly`, no workspace scan, `golangci-lint` per-derived-pkg not hardcoded `pkg/`, `.venv` ignored via `git ls-files`, stub noise stated) locked via 3-way SYNC (`bin/lint` ↔ `config/nvim/init.lua` ↔ `agents/lint-lsp.md` + inventory). Verify with `bin/lint --all` + `bin/check-tooling`.

## Package inventory

See [packages.md](packages.md) for a complete table of system packages, language tools, Neovim plugins, Mason-managed tools, formatters, and Treesitter parsers.

## Notes

- Safe to re-run across macOS and Rocky/RHEL.
- Some tools may come via cargo/npm/uv on Linux if dnf lacks them.
- `cargo install` won't upgrade existing crates; re-runs are idempotent.
- opencode `service.json` is runtime state and not symlinked.
- `gopls` installed by nvim/mason.
