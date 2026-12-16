#!/usr/bin/env zsh
# ------------------------------------------------------------------------------
# bootstrap.sh — provision a machine from this dotfiles repo (macOS or Rocky Linux 8+)
#
#   ~/.dotfiles/bootstrap.sh
#
# Installs, in order:
#   1. git submodules (nvim config lives in a submodule)
#   2. OS packages (Homebrew + Brewfile on macOS; dnf + extras on Rocky/RHEL)
#   3. language-specific packages (cargo/rustup, go, npm, uv)
#   4. symlinks into $HOME ("Option A": real ~/.config + per-entry links)
#
# Safe to re-run.
# ------------------------------------------------------------------------------
set -euo pipefail

# Options
SKIP_UPDATES=false
for arg in "$@"; do
	case "$arg" in
	--no-updates) SKIP_UPDATES=true ;;
	*)
		printf 'usage: %s [--no-updates]\n' "$0" >&2
		printf '  --no-updates  skip OS package installs (step 2) and language package installs (step 3)\n' >&2
		exit 2
		;;
	esac
done

REPO="${DOTFILES:-$HOME/.dotfiles}"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}"
OS="$(uname -s)"
# User-local bins first: node/npm/bun/omp installed there must win over system copies
# (Rocky's dnf nodejs is v10, too old for omp, and its global prefix is root-owned).
export PATH="$HOME/.local/bin:$HOME/.bun/bin:$PATH"

c_info=$'\033[1;34m'
c_warn=$'\033[1;33m'
c_err=$'\033[1;31m'
c_off=$'\033[0m'
log() { printf '%s==>%s %s\n' "$c_info" "$c_off" "$*"; }
warn() { printf '%s!!%s %s\n' "$c_warn" "$c_off" "$*" >&2; }
die() {
	printf '%sxx%s %s\n' "$c_err" "$c_off" "$*" >&2
	exit 1
}

[[ -d "$REPO/.git" ]] || die "dotfiles repo not found at '$REPO' (set DOTFILES=/path)"

# Detect Rocky/RHEL family on Linux
is_rocky_rhel=false
if [[ "$OS" == "Linux" ]] && [[ -r /etc/os-release ]]; then
	# shellcheck disable=SC1091
	source /etc/os-release
	if [[ "${ID:-}" == "rocky" || "${ID_LIKE:-}" == *"rhel"* || "${ID:-}" == "rhel" || "${ID:-}" == "centos" ]]; then
		is_rocky_rhel=true
	fi
fi

log "Detected OS: $OS (rocky/rhel family: $is_rocky_rhel)"

# 1 ── git submodules ----------------------------------------------------------
log "Initialising git submodules"
git -C "$REPO" submodule update --init --recursive

# 2 ── OS packages -------------------------------------------------------------
if [[ "$SKIP_UPDATES" == true ]]; then
	log "--no-updates: skipping OS package installs"
else
	if [[ "$OS" == "Darwin" ]]; then
		# Homebrew + Brewfile
		if ! command -v brew >/dev/null 2>&1; then
			log "Installing Homebrew"
			NONINTERACTIVE=1 /bin/bash -c \
				"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
		fi
		if [[ -x /opt/homebrew/bin/brew ]]; then
			eval "$(/opt/homebrew/bin/brew shellenv)"
		elif [[ -x /usr/local/bin/brew ]]; then
			eval "$(/usr/local/bin/brew shellenv)"
		fi
		log "Installing Homebrew bundle"
		brew bundle --file "$REPO/Brewfile"
	elif [[ "$is_rocky_rhel" == true ]]; then
		log "Rocky/RHEL detected: using dnf"
		# Base utilities — only install (and refresh metadata) if something is missing
		missing_pkgs=()
		for pkg in dnf-plugins-core curl wget git zsh unzip util-linux-user; do
			rpm -q "$pkg" &>/dev/null || missing_pkgs+=("$pkg")
		done
		if [ ${#missing_pkgs[@]} -gt 0 ]; then
			sudo dnf -y install "${missing_pkgs[@]}"
			sudo dnf -y makecache || true
		else
			log "Base packages already installed; skipping metadata refresh"
		fi
		# EPEL + CRB (needed for some tools on EL8)
		if ! dnf repolist | grep -q epel 2>/dev/null; then
			sudo dnf -y install epel-release || warn "epel-release install failed"
		fi
		sudo dnf config-manager --set-enabled crb 2>/dev/null || sudo dnf config-manager --set-enabled powertools 2>/dev/null || true

		# Core CLI/editor tools
		sudo dnf -y install \
			fzf \
			ripgrep \
			jq \
			fd-find \
			neovim \
			libtree-sitter \
			git \
			python3 \
			nodejs \
			npm \
			go \
			gcc \
			gcc-c++ \
			make \
			pkgconfig \
			openssl-devel \
			libgit2-devel \
			zlib-devel ||
			warn "some dnf packages failed"

		# bat/eza may not be in base EL8 repos; try EPEL/COPR lightly or skip (can use cargo)
		sudo dnf -y install bat eza 2>/dev/null || log "bat/eza not in repos (will try cargo if needed)"

		# gh (GitHub CLI) on EL8: often available via gh repo or EPEL in newer streams; try
		if ! command -v gh >/dev/null 2>&1; then
			log "Attempting to install GitHub CLI (gh)"
			sudo dnf -y config-manager --add-repo https://cli.github.com/packages/rpm/gh-cli.repo 2>/dev/null || true
			sudo dnf -y install gh 2>/dev/null || warn "gh install via repo failed (optional)"
		fi

		# yazi: not always in EL8 repos; skip here (can be installed via cargo/binary later)
		command -v yazi >/dev/null 2>&1 || log "yazi not found (optional; install via cargo or release if desired)"

		# Ensure fd binary name matches expectations (fd-find -> fd)
		if command -v fd-find >/dev/null 2>&1 && ! command -v fd >/dev/null 2>&1; then
			mkdir -p "$HOME/.local/bin"
			ln -sf "$(command -v fd-find)" "$HOME/.local/bin/fd"
			export PATH="$HOME/.local/bin:$PATH"
			log "linked fd-find -> $HOME/.local/bin/fd"
		fi

		# Nerd Fonts on Linux: SSH clients render fonts locally (remote just sends
		# codepoints), so this is optional — but harmless and useful for local
		# console/VNC, yazi image previews that rasterize server-side, etc.
		# macOS installs these via Brewfile casks; here we fetch the zip directly.
		if fc-list 2>/dev/null | grep -qi "JetBrainsMono Nerd Font"; then
			log "JetBrainsMono Nerd Font already installed"
		else
			log "Installing JetBrainsMono Nerd Font (Linux)"
			tmpdir="$(mktemp -d)"
			# shellcheck disable=SC2064
			trap "rm -rf '$tmpdir'" RETURN 2>/dev/null || trap "rm -rf $tmpdir" EXIT
			if curl -fsSL -o "$tmpdir/JetBrainsMono.zip" \
				"https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip" 2>/dev/null &&
				unzip -oq "$tmpdir/JetBrainsMono.zip" -d "$HOME/.local/share/fonts/JetBrainsMonoNerdFont" 2>/dev/null; then
				fc-cache -f "$HOME/.local/share/fonts" >/dev/null 2>&1 || true
				log "JetBrainsMono Nerd Font installed to ~/.local/share/fonts/JetBrainsMonoNerdFont"
			else
				warn "JetBrainsMono Nerd Font install failed (network/unzip); optional — re-run bootstrap to retry"
			fi
			rm -rf "$tmpdir"
			trap - RETURN 2>/dev/null || trap - EXIT 2>/dev/null || true
		fi

		# wezterm GUI cask only applies on macOS
		log "Skipping wezterm cask on Linux (install locally on macOS via Brewfile)"
	else
		warn "Unsupported OS '$OS' — treating as best-effort (no native pkg manager configured)"
	fi
fi

# 3 ── language packages -------------------------------------------------------
if [[ "$SKIP_UPDATES" == true ]]; then
	log "--no-updates: skipping language package installs"
else
	# Ensure cargo via rustup if missing (works cross-OS)
	if ! command -v cargo >/dev/null 2>&1; then
		if command -v rustup >/dev/null 2>&1; then
			log "rustup found; sourcing env"
			# shellcheck disable=SC1090
			source "$HOME/.cargo/env" 2>/dev/null || true
		else
			log "Installing rustup (Rust toolchain)"
			curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
			# shellcheck disable=SC1090
			source "$HOME/.cargo/env"
		fi
	fi
	# Install cargo tools (compiles from source, may take 5–10 minutes)
	if command -v cargo >/dev/null 2>&1; then
		log "cargo: shuck-cli, zoxide, tree-sitter-cli (compiling from source — this may take a while)"
		cargo install shuck-cli zoxide tree-sitter-cli || warn "some cargo packages failed (maybe already installed)"
	else
		warn "cargo not found; skipping cargo packages"
	fi

	GO_MIN="1.26.0"
	if command -v go >/dev/null 2>&1; then
		go_ver="$(go env GOVERSION | sed 's/^go//')"
		# Version is sufficient when GO_MIN sorts first (or equal) against the installed version
		if [[ "$(printf '%s\n%s\n' "$GO_MIN" "$go_ver" | sort -V | head -1)" == "$GO_MIN" ]]; then
			log "go: installing shfmt, goimports and golangci-lint"
			# Non-fatal so one failure doesn't abort bootstrap
			go install mvdan.cc/sh/v3/cmd/shfmt@latest || warn "go install shfmt failed"
			go install golang.org/x/tools/cmd/goimports@latest || warn "go install goimports failed"
			go install github.com/golangci/golangci-lint/v2/cmd/golangci-lint@latest || warn "go install golangci-lint failed"
		else
			warn "go $go_ver is older than required $GO_MIN; skipping shfmt and golangci-lint (upgrade Go and re-run)"
		fi
	else
		warn "go not found; skipping shfmt and golangci-lint"
	fi

	if command -v prettier >/dev/null 2>&1; then
		log "prettier already installed; skipping"
	elif command -v npm >/dev/null 2>&1; then
		log "npm: installing prettier"
		npm install -g prettier || warn "npm install prettier failed"
	else
		warn "npm not found; skipping prettier"
	fi

	# bun: runtime omp launches. macOS gets it from the Brewfile. On Linux, unpack the
	# official release zip directly: bun.sh/install edits ~/.zshrc and ~/.bashrc, which
	# are symlinks into this repo.
	if command -v bun >/dev/null 2>&1; then
		log "bun already installed; skipping"
	elif [[ "$OS" == "Linux" ]]; then
		case "$(uname -m)" in
		x86_64) bun_asset="bun-linux-x64" ;;
		aarch64) bun_asset="bun-linux-aarch64" ;;
		*) bun_asset="" ;;
		esac
		if [[ -z "$bun_asset" ]]; then
			warn "no bun release for $(uname -m); skipping bun"
		else
			log "Installing bun ($bun_asset) to $HOME/.bun/bin"
			bun_zip="$(mktemp)"
			mkdir -p "$HOME/.bun/bin"
			if curl -fsSL -o "$bun_zip" "https://github.com/oven-sh/bun/releases/latest/download/$bun_asset.zip" &&
				unzip -oqj "$bun_zip" "$bun_asset/bun" -d "$HOME/.bun/bin"; then
				chmod +x "$HOME/.bun/bin/bun"
			else
				warn "bun install failed"
			fi
			rm -f "$bun_zip"
			export PATH="$HOME/.bun/bin:$PATH"
		fi
	fi

	# omp (Oh My Pi coding agent, npm package provides the `omp` bin). Skip when any
	# omp is already on PATH so an existing install (e.g. `omp update`) isn't clobbered.
	if command -v omp >/dev/null 2>&1; then
		log "omp already installed ($(omp --version 2>/dev/null || echo unknown)); skipping"
	elif command -v npm >/dev/null 2>&1; then
		log "npm: installing omp (@oh-my-pi/pi-coding-agent)"
		npm install -g @oh-my-pi/pi-coding-agent || warn "npm install omp failed"
	else
		warn "npm not found; skipping omp"
	fi

	if command -v stylua >/dev/null 2>&1; then
		log "stylua already installed; skipping"
	elif command -v cargo >/dev/null 2>&1; then
		log "cargo: installing latest stylua"
		cargo install stylua || warn "cargo install stylua failed"
	else
		warn "cargo not found; skipping stylua"
	fi

	# uv
	if ! command -v uv >/dev/null 2>&1; then
		log "Installing uv"
		# UV_NO_MODIFY_PATH: keep uv's installer from appending to ~/.zshrc and ~/.bashrc,
		# which are symlinks into this repo.
		curl -LsSf https://astral.sh/uv/install.sh | UV_NO_MODIFY_PATH=1 sh
		export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$PATH"
	fi
	if command -v uv >/dev/null 2>&1; then
		for tool in basedpyright ruff cfn-lint tombi; do
			# uv errors when the executable already exists, so skip before calling it
			if command -v "$tool" >/dev/null 2>&1; then
				log "uv tool: $tool already installed; skipping"
				continue
			fi
			log "uv tool: $tool"
			uv tool install "$tool" || warn "uv tool install $tool failed"
		done
	else
		warn "uv not found; skipping uv tools"
	fi

	# Ensure common bin dirs in PATH for future shells
	mkdir -p "$HOME/.local/bin" "$HOME/.cargo/bin"
fi

# 4 ── symlinks (Option A) -----------------------------------------------------
link() { # link <target> <source>
	local target="$1" source="$2"
	mkdir -p "$(dirname "$target")"
	if [[ -L "$target" ]]; then
		if [[ "$(readlink "$target")" == "$source" ]]; then
			log "ok    $target"
			return 0
		fi
		warn "relinking $target"
		rm -f "$target"
	elif [[ -e "$target" ]]; then
		warn "moving existing $target -> $target.bak"
		mv "$target" "$target.bak"
	fi
	ln -s "$source" "$target"
	log "link  $target -> $source"
}

source_hint() {
	local target="$1" source="$2"
	if [[ -L "$target" ]]; then
		link "$target" "$source"
	elif [[ -e "$target" ]]; then
		if grep -qF "$source" "$target" 2>/dev/null; then
			log "ok    $target (dotfiles source present)"
		else
			warn "existing $target kept; add this line to it:"
			printf '  [ -f "%s" ] && . "%s"\n' "$source" "$source"
		fi
	else
		link "$target" "$source"
	fi
}

log "Creating symlinks"

# Whole-entry links (no runtime state in their config dir)
source_hint "$HOME/.zshrc" "$REPO/zsh/zshrc"
source_hint "$HOME/.bashrc" "$REPO/bash/bashrc"

# ~/.bash_profile: distros differ (RHEL/Fedora/Rocky ship one; Debian/Ubuntu
# don't). If one already exists, augment it in place so its content is kept;
# otherwise symlink our managed profile.
bash_profile="$HOME/.bash_profile"
bash_marker="# >>> dotfiles bashrc >>>"
if [[ -L "$bash_profile" && "$(readlink "$bash_profile")" == "$REPO/bash/bash_profile" ]]; then
	log "ok    $bash_profile"
elif [[ -e "$bash_profile" || -L "$bash_profile" ]]; then
	if grep -qF "$bash_marker" "$bash_profile" 2>/dev/null; then
		log "ok    $bash_profile (dotfiles block present)"
	else
		{
			printf '\n%s\n' "$bash_marker"
			printf '%s\n' '[ -n "${BASH_VERSION:-}" ] && [ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"'
			printf '%s\n' "# <<< dotfiles bashrc <<<"
		} >>"$bash_profile"
		log "edit  $bash_profile (added dotfiles bashrc block)"
	fi
else
	link "$bash_profile" "$REPO/bash/bash_profile"
fi

link "$CONFIG/nvim" "$REPO/config/nvim"
# wezterm config only useful on macOS/GUI; link if present in repo (safe)
if [[ -d "$REPO/config/wezterm" ]]; then
	link "$CONFIG/wezterm" "$REPO/config/wezterm"
fi

# opencode
if [[ -L "$CONFIG/opencode" ]]; then rm -f "$CONFIG/opencode"; fi
mkdir -p "$CONFIG/opencode"
if [[ -f "$REPO/config/opencode/service.json" ]]; then
	mv -f "$REPO/config/opencode/service.json" "$CONFIG/opencode/service.json" 2>/dev/null || true
fi
[[ -f "$REPO/config/opencode/cli.json" ]] && link "$CONFIG/opencode/cli.json" "$REPO/config/opencode/cli.json"
[[ -f "$REPO/config/opencode/tui.json" ]] && link "$CONFIG/opencode/tui.json" "$REPO/config/opencode/tui.json"
[[ -d "$REPO/config/opencode/commands" ]] && link "$CONFIG/opencode/commands" "$REPO/config/opencode/commands"

# Agent extensions: shared source, linked into both harnesses (pi + omp use .pi configDir).
# Keep legacy omp path for compat; link pi path so either install loads it.
mkdir -p "$HOME/.pi/agent" "$HOME/.omp/agent"
link "$HOME/.pi/agent/extensions" "$REPO/config/agent/extensions"
link "$HOME/.omp/agent/extensions" "$REPO/config/agent/extensions"

# herdr
mkdir -p "$CONFIG/herdr"
[[ -f "$REPO/config/herdr/config.toml" ]] && link "$CONFIG/herdr/config.toml" "$REPO/config/herdr/config.toml"

# OMP (Oh My Pi): only the hand-edited config + LSP config are tracked.
# Runtime state (sessions, DBs, caches, logs) and models.yml (generated
# by sync-ai-models.sh) stay as real files in ~/.omp/agent.
# Extensions are linked above (shared pi+omp).
mkdir -p "$HOME/.omp/agent"
link "$HOME/.omp/agent/config.yml" "$REPO/config/omp/config.yml"
link "$HOME/.omp/agent/lsp.json" "$REPO/config/omp/lsp.json"

# 5 ── misc --------------------------------------------------------------------
if command -v zsh >/dev/null 2>&1; then
	log "zsh installed; leaving login shell unchanged"
else
	warn "zsh not installed"
fi

# 6b ── MCP servers (Panacea gateway) -----------------------------------------
# config/mcp/panacea.json is the single source. It holds ${VAR} references only,
# so no secret is written to disk: each harness reads the values from the environment
# (JIRA_BASE_URL, JIRA_TOKEN, GITHUB_TOKEN, ...). Harnesses that read ~/.claude.json
# (Claude CLI, and Grok via its Claude compat source) are covered by that one file.
MCP_SRC="$REPO/config/mcp/panacea.json"
if [[ ! -f "$MCP_SRC" ]]; then
	warn "config/mcp/panacea.json missing; skipping MCP sync"
elif ! command -v jq >/dev/null 2>&1; then
	warn "jq not found; skipping MCP sync"
else
	# write_json <target> <jq filter> [$schema]
	# Merges mcpServers into an existing JSON file, keeping all other keys. Writes
	# with cat (not mv) so a symlinked target keeps its link.
	write_json() {
		local target="$1" filter="$2" schema="${3:-}" tmp
		mkdir -p "$(dirname "$target")"
		[[ -s "$target" ]] || printf '{}\n' >"$target"
		tmp="$(mktemp)"
		if jq --arg schema "$schema" --slurpfile src "$MCP_SRC" "$filter" "$target" >"$tmp"; then
			cat "$tmp" >"$target"
			log "mcp   $target"
		else
			warn "could not update $target (invalid JSON?)"
		fi
		rm -f "$tmp"
	}

	# Claude CLI user scope, and Grok (reads ~/.claude.json by default)
	write_json "$HOME/.claude.json" \
		'.mcpServers = ((.mcpServers // {}) + $src[0].mcpServers)'

	# Pi: ~/.pi/agent/mcp.json (expands ${VAR} in env/headers)
	# Panacea OAuth uses the Okta client and redirect that opencode uses (its
	# whitelisted callback path), so pi must send the same callbackUrl.
	write_json "$HOME/.pi/agent/mcp.json" \
		'.mcpServers = ((.mcpServers // {}) + ($src[0].mcpServers
			| with_entries(if .value.url then .value.oauth = {clientId: "0oa28e3w5k4RD4gE00h8", callbackPort: 19876, callbackUrl: "http://127.0.0.1:19876/mcp/oauth/callback"} else . end)))'

	# OMP: same shape, but it requires its $schema marker. Same Okta client and
	# whitelisted redirect as the pi and OpenCode entries.
	write_json "$HOME/.omp/agent/mcp.json" \
		'.mcpServers = ((.mcpServers // {}) + ($src[0].mcpServers
			| with_entries(if .value.url then .value |= (. + {type: "http", oauth: {clientId: "0oa28e3w5k4RD4gE00h8", callbackPort: 19876, redirectUri: "http://127.0.0.1:19876/mcp/oauth/callback"}}) else . end)))
		| if $schema != "" then .["$schema"] = $schema else . end' \
		"https://agent-plugins.org/schemas/1.0.0/mcp.schema.json"

	# OpenCode: "mcp" key, remote entries, and its own {env:VAR} syntax
	write_json "$CONFIG/opencode/opencode.json" \
		'.mcp = ((.mcp // {}) + (
			$src[0].mcpServers
			| walk(if type == "string" then gsub("\\$\\{(?<v>[A-Za-z_][A-Za-z0-9_]*)\\}"; "{env:\(.v)}") else . end)
			| with_entries(.value |= ({type: "remote", url: .url}
				+ (if .headers then {headers: .headers} else {} end)
				# Okta OAuth for the Panacea gateway (Panacea MCP guide v7.0). Public client
				# ID, not a secret. The callbackPort/redirectUri must match the Okta whitelist.
				+ {oauth: {clientId: "0oa28e3w5k4RD4gE00h8", callbackPort: 19876,
					redirectUri: "http://127.0.0.1:19876/mcp/oauth/callback",
					scopes: ["openid", "profile", "email"]}}))
		))'

	# Grok: [mcp_servers.<name>] tables in ~/.grok/config.toml. These override the
	# ~/.claude.json entries of the same name and add the Okta OAuth block that
	# Grok needs to sign in (fixed client ID and callback port). Only the MCP tables
	# are regenerated; every other section of config.toml is kept as is.
	GROK_CFG="$HOME/.grok/config.toml"
	GROK_OAUTH='clientId = "0oa28e3w5k4RD4gE00h8", callbackPort = 19876, redirectHost = "127.0.0.1", scopes = ["openid", "profile", "email"]'
	mkdir -p "$(dirname "$GROK_CFG")"
	[[ -f "$GROK_CFG" ]] || : >"$GROK_CFG"
	grok_keep="$(mktemp)"
	grok_tmp="$(mktemp)"
	# Drop existing [mcp_servers...] tables, keep everything else.
	# Trailing blank lines are stripped so repeated runs do not grow the file.
	awk '/^\[mcp_servers[].]/ {skip = 1; next} /^\[/ {skip = 0} !skip' "$GROK_CFG" |
		sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' >"$grok_keep"
	if jq -r --arg oauth "$GROK_OAUTH" '
		.mcpServers | to_entries[] | . as $e
		| "",
		  "[mcp_servers.\($e.key)]",
		  "url = \"\($e.value.url)\"",
		  "enabled = true",
		  "oauth = { \($oauth) }",
		  (if $e.value.headers then
		     "",
		     "[mcp_servers.\($e.key).headers]",
		     ($e.value.headers | to_entries[] | "\"\(.key)\" = \"\(.value)\"")
		   else empty end)
	' "$MCP_SRC" >>"$grok_keep.gen" && cat "$grok_keep" "$grok_keep.gen" >"$grok_tmp"; then
		cat "$grok_tmp" >"$GROK_CFG"
		log "mcp   $GROK_CFG"
	else
		warn "could not update $GROK_CFG"
	fi
	rm -f "$grok_keep" "$grok_keep.gen" "$grok_tmp"
fi

# 6 ── AI model configs (Pi + Opencode + Oh My Pi) — single source in config/ai/providers.json
if [[ -f "$REPO/config/ai/providers.json" ]]; then
	if [[ -x "$REPO/bin/sync-ai-models.sh" ]]; then
		log "Syncing AI model configs from config/ai/providers.json"
		# OPENAI_ENDPOINT etc live in zsh/local/ntnx-env.zsh (zsh-only); bootstrap runs under bash,
		# so source it here to resolve baseUrl literals (Pi/Opencode/OMP configs need real URLs).
		# set -u is off while sourcing: the zsh-only file references vars bash doesn't define.
		set +u
		[[ -f "$REPO/zsh/local/ntnx-env.zsh" ]] && set -a && source "$REPO/zsh/local/ntnx-env.zsh" 2>/dev/null || true
		set +a
		set -u
		"$REPO/bin/sync-ai-models.sh" || warn "sync-ai-models.sh failed"
	else
		warn "config/ai/providers.json exists but bin/sync-ai-models.sh not executable"
	fi
fi

# 7 ── Mason tools (nvim LSPs/formatters) + tooling check ----------------------
# Mason is the only installer for nvim-managed tools (e.g. marksman). Blocking
# sync so the check below sees them; already-installed packages are skipped.
if command -v nvim >/dev/null 2>&1; then
	log "nvim: syncing Mason tools (MasonToolsInstallSync)"
	nvim --headless "+MasonToolsInstallSync" +qa || warn "nvim MasonToolsInstallSync failed"
else
	warn "nvim not found; skipping Mason tool sync"
fi

if [[ -x "$REPO/bin/check-tooling" ]]; then
	log "Checking nvim/OMP LSP, formatter and linter tooling"
	"$REPO/bin/check-tooling" || warn "check-tooling reported problems (see above)"
else
	warn "bin/check-tooling missing or not executable"
fi

log "Done. Open a new terminal (or run: exec zsh)."
