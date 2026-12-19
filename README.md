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

## Linting & Formatting — Two Workflows

> **TL;DR:** nvim **formats on save + shows diagnostics** (human fixes); agents **format+lint+vet via `bin/lint` then fix** (agent fixes). Same map, different trigger. See [`README.lint-lsp.md`](./README.lint-lsp.md) (agents) and [`config/nvim/README.md`](config/nvim/README.md) (nvim).

**1. nvim — human workflow (format + show, human fixes):** `conform` on save + `nvim-lint` + live LSP (`basedpyright`/`gopls`/`shuck` `openFilesOnly`). Shows lint/vet as virtual text, never auto-fixes beyond formatting.

**2. Agents — agentic workflow (process + fix):** `bin/lint [files|--all]` batch gate (1 invocation/tool, scoped, `.venv` ignored) → `pullDiagnostics` + code actions. Auto-fixes formatting, fixes vet.

| Language              | nvim (format + show)                                                                          | Agents (process + fix)                                                                                  |
| --------------------- | --------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------- |
| **Python**            | `ruff_fix/format/I` + `ruff` lint via `nvim-lint` + `basedpyright` LSP live; vet deferred     | `ruff` 3-pass batched + `basedpyright "${PY_FILES[@]}"` scoped + `basedpyright` LSP pull → agent fixes  |
| **Go**                | `goimports` + `gopls` live; `golangci-lint` deferred                                          | `goimports` batched + `golangci-lint ./<pkg>/...` per-derived-pkg + `gopls` → agent fixes               |
| **Shell** `sh`/`bash` | `shfmt` + `shuck` live                                                                        | `shfmt` batched + `shuck` pull → agent fixes                                                            |
| **Zsh**               | `shfmt -ln=zsh` + `shuck` live; `zsh -n` deferred                                             | `shfmt -ln=zsh` batched + `zsh -n` per-file + `shuck` → agent fixes                                     |
| **Lua**               | `stylua` + `lua_ls` live; `lua --check` deferred                                              | `stylua` batched + `lua --check` per-file + `lua_ls` → agent fixes                                      |
| **TOML**              | `tombi format` + `tombi` lint via `nvim-lint`                                                 | `tombi format` + `tombi lint` batched → agent fixes                                                     |
| **JSON/YAML/MD**      | `prettier` + `markdownlint`/`cfn-lint`/`tombi` via `nvim-lint` + `jsonls`/`yamlls`/`marksman` | `prettier` single `PRETTIER_FILES` + `markdownlint`/`cfn-lint`/`tombi lint` batched + LSP → agent fixes |
| **Other**             | `trim_whitespace`                                                                             | `trim` fallback                                                                                         |

**Shared:** formatter/linter map locked via 3-way SYNC (`bin/lint` ↔ `config/nvim/init.lua` ↔ `agents/lint-lsp.md` + inventory). `typeCheckingMode:standard`, `openFilesOnly`, no workspace scan, `golangci-lint` per-derived-pkg, `.venv` ignored via `git ls-files`, stub noise stated. Verify with `bin/lint --all` + `bin/check-tooling`.

## Package inventory

See [packages.md](packages.md) for a complete table of system packages, language tools, Neovim plugins, Mason-managed tools, formatters, and Treesitter parsers.

## Notes

- Safe to re-run across macOS and Rocky/RHEL.
- Some tools may come via cargo/npm/uv on Linux if dnf lacks them.
- `cargo install` won't upgrade existing crates; re-runs are idempotent.
- opencode `service.json` is runtime state and not symlinked.
- `gopls` installed by nvim/mason.
