# ==============================================================================
# Brewfile — macOS packages required by this dotfiles repo
#   brew bundle --file ~/.dotfiles/Brewfile
# ==============================================================================

# --- Shell & CLI --------------------------------------------------------------
brew "fzf"                     # fuzzy finder (zsh, git + jira helpers)
brew "fd"                      # fast find (telescope.nvim)
brew "ripgrep"                 # fast grep (telescope.nvim)
brew "jq"                      # JSON (jira helpers)
brew "gh"                      # GitHub CLI (octo.nvim)
brew "eza"                     # ls replacement (ll/l aliases)
brew "bat"                     # cat replacement
brew "yazi"                    # terminal file manager
brew "sevenzip"                # 7-Zip archiver (7z)
brew "git"
brew "zsh-autosuggestions"     # zsh plugin (sourced from brew share)
brew "zsh-syntax-highlighting" # zsh plugin (sourced from brew share)
brew "zsh-completions"         # zsh completion functions (FPATH)

# --- Languages & runtimes -----------------------------------------------------
brew "python@3.14"             # keep in sync with HOMEBREW_PYTHON_VERSION (zsh/zshrc)
brew "node"
brew "bun"                     # JS runtime; omp (Oh My Pi) launches it
brew "go"
brew "rustup"                  # provides cargo for `cargo install` tools
brew "uv"

# --- Editor & formatting tooling ---------------------------------------------
brew "neovim"
brew "tree-sitter"
brew "tree-sitter-cli"
brew "shfmt"                   # shell formatting (code-checker)
brew "prettier"               # json/yaml/md formatting (nvim + code-checker)
brew "markdownlint-cli"       # markdown lint (nvim-lint + OMP hook)
brew "stylua"                  # lua formatting (nvim + code-checker)
brew "tombi"                   # toml formatting + linting (code-checker)
brew "ruff"                    # python lint/format (nvim)
brew "cfn-lint"                # CloudFormation lint (nvim-lint cfn_lint)
brew "goimports"               # go formatting (nvim)
brew "golangci-lint"           # go linting (code-checker)
brew "lua-language-server"     # lua checks (code-checker)

# --- Agent tools --------------------------------------------------------------
brew "herdr"                   # core formula with native Linux bottles too
brew "hunk"                    # review-first terminal diff viewer
brew "opencode"                # AI coding agent, built for the terminal

cask "wezterm" if OS.mac?              # macOS-only GUI app
cask "font-jetbrains-mono-nerd-font" if OS.mac? # wezterm primary font (config/wezterm/wezterm.lua)
cask "font-hack-nerd-font" if OS.mac?           # wezterm fallback font; macOS-only cask (Linux renders client-side over SSH)
