#!/usr/bin/env bash
# ==============================================================================
# cfarfan-mac-apps.sh
# Idempotent macOS bootstrap, app installer, GitHub setup & update checker
# powered by Charm's `gum` (https://github.com/charmbracelet/gum).
#
# Designed to run safely any number of times on a fresh or existing macOS
# machine (Apple Silicon or Intel). Already-installed and up-to-date tools are
# skipped automatically unless --force is passed.
# ==============================================================================

set -euo pipefail

# ------------------------------------------------------------------------------
# Globals & Environment
# ------------------------------------------------------------------------------
SCRIPT_NAME="$(basename "$0")"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LOCAL_BIN="$HOME/.local/bin"
ANDROID_PLATFORM_TOOLS="$HOME/.local/share/android/platform-tools"
PODMAN_BIN="/opt/podman/bin"
VSCODE_APP="/Applications/Visual Studio Code.app"
VSCODE_BIN="$VSCODE_APP/Contents/Resources/app/bin"
XCODE_APP="/Applications/Xcode.app"
ORCA_APP="/Applications/Orca.app"
KYA_APP="/Applications/KeepingYouAwake.app"
PODMAN_DESKTOP_APP="/Applications/Podman Desktop.app"
CLAUDE_APP="/Applications/Claude.app"
WHATSAPP_APP="/Applications/WhatsApp.app"
GEMINI_APP="/Applications/Gemini.app"
GHOSTTY_APP="/Applications/Ghostty.app"
TAILSCALE_APP="/Applications/Tailscale.app"
PROTONVPN_APP="/Applications/ProtonVPN.app"
OMZ_DIR="${ZSH:-$HOME/.oh-my-zsh}"
ZSH_CUSTOM_DIR="${ZSH_CUSTOM:-$OMZ_DIR/custom}"
ZSHRC="$HOME/.zshrc"

# Ensure user-local, tool, and Homebrew bins are visible in this session
export PATH="$LOCAL_BIN:$ANDROID_PLATFORM_TOOLS:$PODMAN_BIN:$VSCODE_BIN:/opt/homebrew/bin:/usr/local/bin:$PATH"

ARCH="$(uname -m)"
if [[ "$ARCH" == "arm64" ]]; then
  VSCODE_OS="darwin-arm64"
  GUM_ARCH="Darwin_arm64"
  GH_ARCH="macOS_arm64"
  TMUX_ARCH="macos-arm64"
  ORCA_ARCH="arm64"
  PODMAN_PKG_ARCH="arm64"
  PODMAN_DESKTOP_ARCH="arm64"
else
  VSCODE_OS="darwin"
  GUM_ARCH="Darwin_x86_64"
  GH_ARCH="macOS_amd64"
  TMUX_ARCH="macos-x86_64"
  ORCA_ARCH="x64"
  PODMAN_PKG_ARCH="amd64"
  PODMAN_DESKTOP_ARCH="x64"
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/cfarfan-mac-apps.XXXXXX")"
MOUNTED_DMGS=""
AUTO_YES=0
FORCE=0
HAS_GUM=0
FAILED_COMPONENTS=""
ANY_FAILED=0

detach_dmgs() {
  if [[ -n "$MOUNTED_DMGS" ]]; then
    local mp
    for mp in $MOUNTED_DMGS; do
      if [[ -d "$mp" ]]; then
        hdiutil detach "$mp" -quiet 2>/dev/null || diskutil eject "$mp" >/dev/null 2>&1 || true
      fi
    done
  fi
}

cleanup() {
  detach_dmgs
  rm -rf "$TMP_DIR" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# ------------------------------------------------------------------------------
# UI Helpers (gum with graceful plain fallback)
# ------------------------------------------------------------------------------
refresh_gum_state() {
  if command -v gum >/dev/null 2>&1 && [[ -t 1 ]]; then
    HAS_GUM=1
  else
    HAS_GUM=0
  fi
}

ui_banner() {
  local title="cfarfan-mac-apps"
  local subtitle="Idempotent macOS Setup • GitHub • Update Manager ($ARCH)"
  if [[ "$HAS_GUM" -eq 1 ]]; then
    gum style \
      --border rounded \
      --border-foreground 212 \
      --padding "0 2" \
      --margin "1 0" \
      --align center \
      --bold \
      "$title" \
      "$subtitle"
  else
    printf "\n========================================================\n"
    printf "  %s — %s\n" "$title" "$subtitle"
    printf "========================================================\n\n"
  fi
}

ui_header() {
  local msg="$1"
  if [[ "$HAS_GUM" -eq 1 ]]; then
    gum style --foreground 212 --bold --margin "1 0 0 0" "▸ $msg"
  else
    printf "\n==> %s\n" "$msg"
  fi
}

ui_info() {
  local msg="$1"
  if [[ "$HAS_GUM" -eq 1 ]]; then
    gum style --foreground 81 "  • $msg"
  else
    printf "  • %s\n" "$msg"
  fi
}

ui_ok() {
  local msg="$1"
  if [[ "$HAS_GUM" -eq 1 ]]; then
    gum style --foreground 42 "  ✓ $msg"
  else
    printf "  [OK] %s\n" "$msg"
  fi
}

ui_skip() {
  local msg="$1"
  if [[ "$HAS_GUM" -eq 1 ]]; then
    gum style --foreground 245 "  = $msg"
  else
    printf "  [SKIP] %s\n" "$msg"
  fi
}

ui_warn() {
  local msg="$1"
  if [[ "$HAS_GUM" -eq 1 ]]; then
    gum style --foreground 214 "  ! $msg"
  else
    printf "  [WARN] %s\n" "$msg"
  fi
}

ui_err() {
  local msg="$1"
  if [[ "$HAS_GUM" -eq 1 ]]; then
    gum style --foreground 196 --bold "  ✗ $msg" >&2
  else
    printf "  [ERROR] %s\n" "$msg" >&2
  fi
}

ui_confirm() {
  local prompt="$1"
  if [[ "$AUTO_YES" -eq 1 ]]; then
    return 0
  fi
  if [[ "$HAS_GUM" -eq 1 ]]; then
    gum confirm "$prompt"
  else
    local reply
    read -r -p "$prompt [y/N]: " reply
    [[ "$reply" =~ ^[Yy]$ ]]
  fi
}

ui_input() {
  local prompt="$1"
  local placeholder="${2:-}"
  local default_val="${3:-}"
  if [[ "$HAS_GUM" -eq 1 ]]; then
    gum input --prompt "$prompt " --placeholder "$placeholder" --value "$default_val"
  else
    local reply
    if [[ -n "$default_val" ]]; then
      read -r -p "$prompt [$default_val]: " reply
      printf "%s\n" "${reply:-$default_val}"
    else
      read -r -p "$prompt: " reply
      printf "%s\n" "$reply"
    fi
  fi
}

# ------------------------------------------------------------------------------
# Network, Upstream Metadata & Version Helpers
# ------------------------------------------------------------------------------
github_token() {
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    printf "%s" "$GITHUB_TOKEN"
  elif command -v gh >/dev/null 2>&1; then
    gh auth token 2>/dev/null || true
  fi
}

gh_api_get() {
  local url="$1"
  local out="$2"
  local token
  token="$(github_token)"
  if [[ -n "$token" ]]; then
    curl -fsSL \
      -H "Accept: application/vnd.github+json" \
      -H "Authorization: Bearer $token" \
      "$url" -o "$out"
  else
    curl -fsSL \
      -H "Accept: application/vnd.github+json" \
      "$url" -o "$out"
  fi
}

# Returns cached GitHub latest release JSON path for owner/repo
gh_latest_release_json() {
  local repo="$1"
  local safe_name
  safe_name="$(printf "%s" "$repo" | tr '/' '_')"
  local cache_file="$TMP_DIR/gh_release_${safe_name}.json"
  if [[ ! -f "$cache_file" ]]; then
    gh_api_get "https://api.github.com/repos/${repo}/releases/latest" "$cache_file" || return 1
  fi
  printf "%s\n" "$cache_file"
}

gh_latest_tag() {
  local repo="$1"
  local json_file
  json_file="$(gh_latest_release_json "$repo")" || return 1
  python3 -c 'import json, sys; d=json.load(open(sys.argv[1])); print(d.get("tag_name", "").lstrip("v"))' "$json_file"
}

gh_asset_url() {
  local repo="$1"
  local pattern="$2"
  local json_file
  json_file="$(gh_latest_release_json "$repo")" || return 1
  python3 -c '
import json, re, sys
d = json.load(open(sys.argv[1]))
pat = re.compile(sys.argv[2])
for a in d.get("assets", []):
    if pat.search(a.get("name", "")):
        print(a["browser_download_url"])
        sys.exit(0)
sys.exit(1)
' "$json_file" "$pattern"
}

# Compare two semver-like strings: prints "older", "same", or "newer" (v1 vs v2)
compare_versions() {
  python3 -c '
import re, sys
def norm(v):
    v = v.strip().lstrip("v")
    parts = [int(x) for x in re.findall(r"\d+", v)]
    # A lone trailing letter is a patch release (tmux: 3.8 < 3.8a < 3.8b)
    m = re.fullmatch(r"\d+(?:\.\d+)*([a-z])", v)
    if m:
        parts.append(ord(m.group(1)) - ord("a") + 1)
    return parts or [0]
a, b = norm(sys.argv[1]), norm(sys.argv[2])
n = max(len(a), len(b))
a += [0] * (n - len(a))
b += [0] * (n - len(b))
if a < b:
    print("older")
elif a == b:
    print("same")
else:
    print("newer")
' "$1" "$2"
}

# Returns 0 if installed version is already >= latest (and --force is not set)
is_up_to_date() {
  local local_v="$1"
  local latest_v="$2"
  if [[ "$FORCE" -eq 1 || -z "$local_v" ]]; then
    return 1
  fi
  if [[ -z "$latest_v" || "$latest_v" == "?" || "$latest_v" == "offline" ]]; then
    return 0
  fi
  local cmp
  cmp="$(compare_versions "$local_v" "$latest_v")"
  [[ "$cmp" != "older" ]]
}

app_bundle_version() {
  local app_path="$1"
  if [[ -d "$app_path" ]]; then
    defaults read "$app_path/Contents/Info" CFBundleShortVersionString 2>/dev/null || echo "unknown"
  else
    echo ""
  fi
}

git_repo_status() {
  local repo_dir="$1"
  if [[ ! -d "$repo_dir/.git" ]]; then
    echo "missing||"
    return 0
  fi
  local local_sha remote_sha behind
  local_sha="$(git -C "$repo_dir" rev-parse --short HEAD 2>/dev/null || echo "unknown")"
  if git -C "$repo_dir" fetch --quiet --depth=1 2>/dev/null; then
    remote_sha="$(git -C "$repo_dir" rev-parse --short '@{u}' 2>/dev/null || echo "$local_sha")"
    behind="$(git -C "$repo_dir" rev-list --count 'HEAD..@{u}' 2>/dev/null || echo "0")"
    if [[ "$behind" -gt 0 ]]; then
      echo "outdated|$local_sha|$remote_sha ($behind behind)"
    else
      echo "current|$local_sha|$remote_sha"
    fi
  else
    echo "current|$local_sha|offline"
  fi
}

install_app_bundle() {
  local src_app="$1"
  local dest_app="$2"
  local backup_app="${dest_app}.bak.$$"

  if [[ -d "$dest_app" ]]; then
    mv "$dest_app" "$backup_app"
  fi
  if ditto "$src_app" "$dest_app"; then
    rm -rf "$backup_app" 2>/dev/null || true
  else
    if [[ -d "$backup_app" ]]; then
      mv "$backup_app" "$dest_app"
    fi
    return 1
  fi
}

# Upstream metadata helpers for non-GitHub tools
vscode_latest_version() {
  local cache_file="$TMP_DIR/vscode_latest.json"
  if [[ ! -f "$cache_file" ]]; then
    curl -fsSL "https://update.code.visualstudio.com/api/update/${VSCODE_OS}/stable/latest" -o "$cache_file" 2>/dev/null || return 1
  fi
  python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get("name", "?"))' "$cache_file" 2>/dev/null || echo "?"
}

adb_local_version() {
  if [[ -f "$ANDROID_PLATFORM_TOOLS/source.properties" ]]; then
    awk -F= '/^Pkg\.Revision=/{print $2}' "$ANDROID_PLATFORM_TOOLS/source.properties" | tr -d '[:space:]'
  elif command -v adb >/dev/null 2>&1; then
    adb --version 2>/dev/null | awk '/^Version /{print $2}' | cut -d'-' -f1
  else
    echo ""
  fi
}

adb_latest_version() {
  local cache_file="$TMP_DIR/android_repo.xml"
  if [[ ! -f "$cache_file" ]]; then
    curl -fsSL "https://dl.google.com/android/repository/repository2-3.xml" -o "$cache_file" 2>/dev/null \
      || curl -fsSL "https://dl.google.com/android/repository/repository2-1.xml" -o "$cache_file" 2>/dev/null \
      || return 1
  fi
  python3 - "$cache_file" <<'PYEOF'
import sys, xml.etree.ElementTree as ET
try:
    tree = ET.parse(sys.argv[1])
    root = tree.getroot()
    for pkg in root.iter():
        if pkg.tag.endswith("remotePackage") and pkg.attrib.get("path") == "platform-tools":
            for child in pkg:
                if child.tag.endswith("revision"):
                    parts = {}
                    for r in child:
                        tag = r.tag.split("}")[-1]
                        if r.text:
                            parts[tag] = r.text.strip()
                    nums = [parts[k] for k in ("major", "minor", "micro") if k in parts]
                    if nums:
                        print(".".join(nums))
                        sys.exit(0)
except Exception:
    pass
print("?")
PYEOF
}

xcode_latest_version() {
  local cache_file="$TMP_DIR/xcode_releases.json"
  if [[ ! -f "$cache_file" ]]; then
    curl -fsSL "https://xcodereleases.com/api/1/released.json" -o "$cache_file" 2>/dev/null \
      || curl -fsSL "https://xcodereleases.com/data.json" -o "$cache_file" 2>/dev/null \
      || return 1
  fi
  python3 - "$cache_file" <<'PYEOF'
import json, sys
try:
    data = json.load(open(sys.argv[1]))
    if isinstance(data, list):
        for item in data:
            ver = item.get("version", {})
            rel = ver.get("release", {})
            kind = item.get("releaseKind", "")
            if rel.get("release") is True or kind == "Release" or not rel:
                num = ver.get("number")
                if num:
                    print(str(num))
                    sys.exit(0)
except Exception:
    pass
print("?")
PYEOF
}

agy_latest_version() {
  local cache_file="$TMP_DIR/agy_releases.json"
  if [[ ! -f "$cache_file" ]]; then
    curl -fsSL "https://antigravity.google/api/releases.json" -o "$cache_file" 2>/dev/null || {
      echo "self-update"
      return 0
    }
  fi
  python3 - "$cache_file" <<'PYEOF'
import json, sys
try:
    d = json.load(open(sys.argv[1]))
    for k in ("cli", "agy", "antigravity-cli"):
        v = d.get(k)
        if isinstance(v, dict) and v.get("version"):
            print(str(v["version"]).lstrip("v"))
            sys.exit(0)
        elif isinstance(v, str) and v:
            print(v.lstrip("v"))
            sys.exit(0)
except Exception:
    pass
print("self-update")
PYEOF
}

gum_local_version() {
  if command -v gum >/dev/null 2>&1; then
    gum --version 2>/dev/null | sed -E 's/.*v([0-9]+\.[0-9]+\.[0-9]+).*/\1/' || true
  fi
}

brew_local_version() {
  if command -v brew >/dev/null 2>&1; then
    brew --version 2>/dev/null | awk 'NR == 1 {print $2}' || true
  fi
}

gh_local_version() {
  if command -v gh >/dev/null 2>&1; then
    gh --version 2>/dev/null | head -n 1 | awk '{print $3}' || true
  fi
}

tmux_local_version() {
  if command -v tmux >/dev/null 2>&1; then
    tmux -V 2>/dev/null | awk '{print $2}' || true
  fi
}

podman_local_version() {
  if command -v podman >/dev/null 2>&1; then
    podman --version 2>/dev/null | awk '{print $3}' || true
  fi
}

# Homebrew Cask public JSON API helpers (no Homebrew installation required)
cask_json() {
  local token="$1"
  local cache_file="$TMP_DIR/cask_${token}.json"
  if [[ ! -f "$cache_file" ]]; then
    curl -fsSL "https://formulae.brew.sh/api/cask/${token}.json" -o "$cache_file" 2>/dev/null || return 1
  fi
  printf "%s\n" "$cache_file"
}

cask_version() {
  local token="$1"
  local json_file
  json_file="$(cask_json "$token")" || return 1
  python3 -c 'import json, sys; v=str(json.load(open(sys.argv[1])).get("version", "")); print(v.split(",")[0].lstrip("v"))' "$json_file"
}

cask_url() {
  local token="$1"
  local json_file
  json_file="$(cask_json "$token")" || return 1
  python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get("url", ""))' "$json_file"
}

cask_sha256() {
  local token="$1"
  local json_file
  json_file="$(cask_json "$token")" || return 1
  python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get("sha256", "no_check"))' "$json_file"
}

verify_sha256() {
  local file="$1"
  local expected="$2"
  if [[ -z "$expected" || "$expected" == "no_check" ]]; then
    return 0
  fi
  local actual
  actual="$(shasum -a 256 "$file" | awk '{print $1}')"
  if [[ "$actual" != "$expected" ]]; then
    ui_err "SHA-256 mismatch for $(basename "$file") (expected $expected, got $actual)."
    return 1
  fi
}

# Generic idempotent installer for macOS .app distributed via Homebrew Cask JSON (.zip or .dmg)
install_cask_app() {
  local title="$1"
  local token="$2"
  local app_name="$3"
  local dest_app="$4"

  ui_header "$title"
  local local_v latest_v
  local_v="$(app_bundle_version "$dest_app")"
  latest_v="$(cask_version "$token" 2>/dev/null || echo "?")"

  # Normalize WhatsApp's "2.27.x.y" plist string against cask "27.x.y"
  local norm_local="$local_v"
  if [[ "$token" == "whatsapp" && "$norm_local" == 2.* && "$latest_v" != 2.* ]]; then
    norm_local="${norm_local#2.}"
  fi

  if is_up_to_date "$norm_local" "$latest_v"; then
    ui_skip "$title already up to date (v$local_v)."
    return 0
  fi

  local url sha
  url="$(cask_url "$token")"
  sha="$(cask_sha256 "$token")"
  if [[ -z "$url" ]]; then
    ui_err "Could not resolve download URL for $title."
    return 1
  fi

  local is_dmg=0
  if [[ "$url" == *.dmg* ]]; then
    is_dmg=1
  fi

  local dl_file="$TMP_DIR/${token}.download"
  ui_info "Downloading $title v$latest_v..."
  curl -fsSL "$url" -o "$dl_file"
  verify_sha256 "$dl_file" "$sha"

  if [[ "$is_dmg" -eq 1 ]]; then
    local mount_point="$TMP_DIR/${token}_mount"
    rm -rf "$mount_point" && mkdir -p "$mount_point"
    ui_info "Mounting disk image..."
    hdiutil attach -nobrowse -quiet -mountpoint "$mount_point" "$dl_file"
    MOUNTED_DMGS="$MOUNTED_DMGS $mount_point"
    local src_app="$mount_point/$app_name"
    if [[ ! -d "$src_app" ]]; then
      src_app="$(find "$mount_point" -maxdepth 2 -name '*.app' -type d | head -n 1)"
    fi
    install_app_bundle "$src_app" "$dest_app"
    hdiutil detach "$mount_point" -quiet 2>/dev/null || diskutil eject "$mount_point" >/dev/null 2>&1 || true
  else
    local extract_dir="$TMP_DIR/${token}_extract"
    rm -rf "$extract_dir" && mkdir -p "$extract_dir"
    ui_info "Extracting $title..."
    ditto -xk "$dl_file" "$extract_dir"
    local src_app="$extract_dir/$app_name"
    if [[ ! -d "$src_app" ]]; then
      src_app="$(find "$extract_dir" -maxdepth 2 -name '*.app' -type d | head -n 1)"
    fi
    install_app_bundle "$src_app" "$dest_app"
  fi

  ui_ok "$title installed (v$(app_bundle_version "$dest_app"))."
}

# ------------------------------------------------------------------------------
# Prerequisites & Gum Bootstrap
# ------------------------------------------------------------------------------
ensure_macos() {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    ui_err "This script is designed for macOS (Darwin)."
    exit 1
  fi
}

ensure_xcode_clt() {
  if xcode-select -p >/dev/null 2>&1 && git --version >/dev/null 2>&1; then
    return 0
  fi
  ui_warn "Xcode Command Line Tools (git, python3, etc.) are not installed yet."
  ui_info "Launching macOS Command Line Tools installer..."
  xcode-select --install 2>/dev/null || true
  printf "\nPlease click 'Install' in the macOS popup, wait for it to finish,\n"
  printf "and press Enter here to continue..."
  read -r _
  if ! xcode-select -p >/dev/null 2>&1; then
    ui_err "Xcode Command Line Tools still not detected. Re-run after installation finishes."
    exit 1
  fi
  ui_ok "Xcode Command Line Tools detected."
}

install_gum() {
  local local_v latest_v
  local_v="$(gum_local_version)"
  latest_v="$(gh_latest_tag "charmbracelet/gum" 2>/dev/null || echo "?")"
  if is_up_to_date "$local_v" "$latest_v"; then
    ui_skip "gum already up to date (v$local_v)."
    return 0
  fi

  mkdir -p "$LOCAL_BIN"
  local url
  url="$(gh_asset_url "charmbracelet/gum" "^gum_.*_${GUM_ARCH}\\.tar\\.gz$")"
  local archive="$TMP_DIR/gum.tar.gz"
  local extract_dir="$TMP_DIR/gum_extract"
  rm -rf "$extract_dir" && mkdir -p "$extract_dir"
  curl -fsSL "$url" -o "$archive"
  tar -xzf "$archive" -C "$extract_dir"
  local gum_bin
  gum_bin="$(find "$extract_dir" -type f -name gum -perm -u+x | head -n 1)"
  if [[ -z "$gum_bin" ]]; then
    ui_err "Could not find gum binary in downloaded archive."
    return 1
  fi
  cp "$gum_bin" "$LOCAL_BIN/gum"
  chmod +x "$LOCAL_BIN/gum"
  refresh_gum_state
  ui_ok "gum installed: $("$LOCAL_BIN/gum" --version)"
}

ensure_gum() {
  refresh_gum_state
  if command -v gum >/dev/null 2>&1; then
    return 0
  fi
  printf "==> Bootstrapping Charm gum into %s...\n" "$LOCAL_BIN/gum"
  install_gum
}

# ------------------------------------------------------------------------------
# Idempotent Install / Update Functions
# ------------------------------------------------------------------------------
install_homebrew() {
  ui_header "Homebrew (brew)"
  local local_v latest_v
  local_v="$(brew_local_version)"
  latest_v="$(gh_latest_tag "Homebrew/brew" 2>/dev/null || echo "?")"
  if is_up_to_date "$local_v" "$latest_v"; then
    ui_skip "Homebrew already up to date (v$local_v)."
    return 0
  fi

  if [[ -n "$local_v" ]]; then
    ui_info "Updating Homebrew (v$local_v -> v$latest_v)..."
    brew update
    ui_ok "Homebrew updated (v$(brew_local_version))."
    return 0
  fi

  if [[ "$ARCH" != "arm64" ]]; then
    ui_warn "Homebrew's installer only supports Apple Silicon Macs — skipping."
    return 0
  fi

  local installer="$TMP_DIR/install-homebrew.sh"
  curl -fsSL "https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh" -o "$installer"
  ui_info "Running official Homebrew installer (requires sudo)..."
  # Non-interactive mode never asks for a password, so get sudo access first.
  sudo -v
  NONINTERACTIVE=1 /bin/bash "$installer"
  ui_ok "Homebrew installed (v$(brew_local_version))."
}

install_gh() {
  ui_header "GitHub CLI (gh)"
  local local_v latest_v
  local_v="$(gh_local_version)"
  latest_v="$(gh_latest_tag "cli/cli" 2>/dev/null || echo "?")"
  if is_up_to_date "$local_v" "$latest_v"; then
    ui_skip "GitHub CLI already up to date (v$local_v)."
    return 0
  fi

  mkdir -p "$LOCAL_BIN"
  local url
  url="$(gh_asset_url "cli/cli" "^gh_.*_${GH_ARCH}\\.zip$")"
  local archive="$TMP_DIR/gh.zip"
  local extract_dir="$TMP_DIR/gh_extract"
  rm -rf "$extract_dir" && mkdir -p "$extract_dir"
  ui_info "Downloading GitHub CLI v$latest_v ($GH_ARCH)..."
  curl -fsSL "$url" -o "$archive"
  ditto -xk "$archive" "$extract_dir"
  local gh_bin
  gh_bin="$(find "$extract_dir" -type f -path '*/bin/gh' | head -n 1)"
  if [[ -z "$gh_bin" ]]; then
    ui_err "Could not locate gh binary in archive."
    return 1
  fi
  cp "$gh_bin" "$LOCAL_BIN/gh"
  chmod +x "$LOCAL_BIN/gh"
  ui_ok "GitHub CLI ready: $("$LOCAL_BIN/gh" --version | head -n 1)"
}

install_tmux() {
  ui_header "tmux"
  local local_v latest_v
  local_v="$(tmux_local_version)"
  latest_v="$(gh_latest_tag "tmux/tmux-builds" 2>/dev/null || echo "?")"
  if is_up_to_date "$local_v" "$latest_v"; then
    ui_skip "tmux already up to date (v$local_v)."
    return 0
  fi

  mkdir -p "$LOCAL_BIN"
  local url
  url="$(gh_asset_url "tmux/tmux-builds" "^tmux-.*-${TMUX_ARCH}\\.tar\\.gz$")"
  local archive="$TMP_DIR/tmux.tar.gz"
  local extract_dir="$TMP_DIR/tmux_extract"
  rm -rf "$extract_dir" && mkdir -p "$extract_dir"
  ui_info "Downloading tmux v$latest_v ($TMUX_ARCH)..."
  curl -fsSL "$url" -o "$archive"
  tar -xzf "$archive" -C "$extract_dir"
  local tmux_bin
  tmux_bin="$(find "$extract_dir" -type f -name tmux -perm -u+x | head -n 1)"
  if [[ -z "$tmux_bin" ]]; then
    ui_err "Could not find tmux binary in downloaded archive."
    return 1
  fi
  # Swap the file with mv: overwriting it in place could crash a running tmux server.
  cp "$tmux_bin" "$LOCAL_BIN/tmux.new"
  chmod +x "$LOCAL_BIN/tmux.new"
  mv -f "$LOCAL_BIN/tmux.new" "$LOCAL_BIN/tmux"
  ui_ok "tmux ready: $("$LOCAL_BIN/tmux" -V)"
}

install_oh_my_zsh() {
  ui_header "Oh My Zsh"
  if [[ -d "$OMZ_DIR/.git" ]]; then
    local st local_sha remote_sha
    IFS='|' read -r st local_sha remote_sha <<<"$(git_repo_status "$OMZ_DIR")"
    if [[ "$st" == "current" && "$FORCE" -eq 0 ]]; then
      ui_skip "Oh My Zsh already up to date ($local_sha)."
      return 0
    fi
    ui_info "Updating Oh My Zsh ($local_sha -> $remote_sha)..."
    git -C "$OMZ_DIR" pull --ff-only --quiet
    ui_ok "Oh My Zsh updated ($(git -C "$OMZ_DIR" rev-parse --short HEAD))."
  else
    local installer="$TMP_DIR/install-ohmyzsh.sh"
    ui_info "Downloading and running Oh My Zsh installer (unattended)..."
    curl -fsSL "https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh" -o "$installer"
    sh "$installer" --unattended
    ui_ok "Oh My Zsh installed to $OMZ_DIR."
  fi
}

install_zsh_plugin_repo() {
  local name="$1"
  local repo_url="$2"
  local target_dir="$ZSH_CUSTOM_DIR/plugins/$name"

  ui_header "$name"
  if [[ ! -d "$OMZ_DIR" ]]; then
    ui_warn "Oh My Zsh not installed yet — installing Oh My Zsh first..."
    install_oh_my_zsh
  fi
  mkdir -p "$ZSH_CUSTOM_DIR/plugins"

  if [[ -d "$target_dir/.git" ]]; then
    local st local_sha remote_sha
    IFS='|' read -r st local_sha remote_sha <<<"$(git_repo_status "$target_dir")"
    if [[ "$st" == "current" && "$FORCE" -eq 0 ]]; then
      ui_skip "$name already up to date ($local_sha)."
      return 0
    fi
    ui_info "Updating $name ($local_sha -> $remote_sha)..."
    git -C "$target_dir" pull --ff-only --quiet
    ui_ok "$name updated ($(git -C "$target_dir" rev-parse --short HEAD))."
  else
    ui_info "Cloning $name..."
    git clone --depth 1 "$repo_url" "$target_dir"
    ui_ok "$name installed."
  fi
}

install_zsh_autosuggestions() {
  install_zsh_plugin_repo "zsh-autosuggestions" "https://github.com/zsh-users/zsh-autosuggestions.git"
}

install_zsh_autocomplete() {
  install_zsh_plugin_repo "zsh-autocomplete" "https://github.com/marlonrichert/zsh-autocomplete.git"
}

configure_zsh_profile() {
  ui_header "Zsh PATH & Plugins Config (~/.zshrc)"
  touch "$ZSHRC"

  local changed
  changed="$(python3 - "$ZSHRC" <<'PYEOF'
import re, sys
from pathlib import Path

zshrc = Path(sys.argv[1])
original = zshrc.read_text(encoding="utf-8")
content = original

start_marker = "# >>> cfarfan-mac-apps >>>"
end_marker = "# <<< cfarfan-mac-apps <<<"

managed_block = "\n".join([
    start_marker,
    "# Homebrew environment, then managed PATH entries, which take precedence over it",
    '[[ -x /opt/homebrew/bin/brew ]] && eval "$(/opt/homebrew/bin/brew shellenv)"',
    'export PATH="$HOME/.local/bin:$HOME/.local/share/android/platform-tools:/opt/podman/bin:/Applications/Visual Studio Code.app/Contents/Resources/app/bin:$PATH"',
    end_marker,
]) + "\n"

block_re = re.compile(
    re.escape(start_marker) + r".*?" + re.escape(end_marker) + r"\n?",
    re.DOTALL,
)
omz_placeholder = re.compile(
    r"# If you come from bash you might have to change your \$PATH\.\n# export PATH=.*\n"
)
legacy_line = re.compile(
    r"# Include ~/\.local/bin.*\nexport PATH=.*\n"
)

if block_re.search(content):
    content = block_re.sub(managed_block, content, count=1)
elif legacy_line.search(content):
    content = legacy_line.sub(managed_block, content, count=1)
elif omz_placeholder.search(content):
    content = omz_placeholder.sub(managed_block, content, count=1)
else:
    content = managed_block + "\n" + content

# Ensure desired plugins are present in plugins=(...) without duplicating
required_plugins = ["git", "zsh-autosuggestions", "zsh-autocomplete"]
plugins_re = re.compile(r"^plugins=\(([^)]*)\)", re.MULTILINE | re.DOTALL)
m = plugins_re.search(content)
if m:
    current = m.group(1).split()
    for p in required_plugins:
        if p not in current:
            current.append(p)
    new_plugins_block = "plugins=(" + " ".join(current) + ")"
    content = content[:m.start()] + new_plugins_block + content[m.end():]

if content != original:
    zshrc.write_text(content, encoding="utf-8")
    print("changed")
else:
    print("unchanged")
PYEOF
)"

  if [[ "$changed" == "changed" ]]; then
    ui_ok "Updated $ZSHRC (managed PATH block & Oh My Zsh plugins)."
  else
    ui_skip "$ZSHRC already configured — no changes needed."
  fi
}

install_claude() {
  local run_update="${1:-0}"
  ui_header "Claude Code CLI (claude)"
  if command -v claude >/dev/null 2>&1; then
    if [[ "$run_update" -eq 1 || "$FORCE" -eq 1 ]]; then
      ui_info "Checking for Claude Code updates..."
      claude update || true
      ui_ok "Claude Code ready: $(claude --version 2>/dev/null || echo 'installed')"
    else
      ui_skip "Claude Code already installed ($(claude --version 2>/dev/null || echo 'installed'))."
    fi
  else
    ui_info "Running official Claude Code installer..."
    curl -fsSL https://claude.ai/install.sh | bash
    ui_ok "Claude Code installed: $("$LOCAL_BIN/claude" --version 2>/dev/null || echo 'installed')"
  fi
}

install_agy() {
  local run_update="${1:-0}"
  ui_header "Google Antigravity CLI (agy)"
  if command -v agy >/dev/null 2>&1; then
    local local_v latest_v
    local_v="$(agy --version 2>/dev/null | head -n 1 | awk '{print $1}' || true)"
    latest_v="$(agy_latest_version)"
    if [[ "$run_update" -eq 0 && "$FORCE" -eq 0 ]] && is_up_to_date "$local_v" "$latest_v"; then
      ui_skip "Antigravity CLI already installed (v$local_v)."
      return 0
    fi
    ui_info "Running agy update..."
    agy update || true
    ui_ok "Antigravity CLI ready: $(agy --version 2>/dev/null || echo 'installed')"
  else
    ui_info "Running official Antigravity CLI installer..."
    curl -fsSL https://antigravity.google/cli/install.sh | bash
    ui_ok "Antigravity CLI installed: $("$LOCAL_BIN/agy" --version 2>/dev/null || echo 'installed')"
  fi
}

install_vscode() {
  ui_header "Visual Studio Code ($VSCODE_OS)"
  local local_v latest_v
  local_v="$(app_bundle_version "$VSCODE_APP")"
  latest_v="$(vscode_latest_version 2>/dev/null || echo "?")"
  if is_up_to_date "$local_v" "$latest_v"; then
    ui_skip "Visual Studio Code already up to date (v$local_v)."
    return 0
  fi

  local archive="$TMP_DIR/vscode.zip"
  local extract_dir="$TMP_DIR/vscode_extract"
  rm -rf "$extract_dir" && mkdir -p "$extract_dir"
  ui_info "Downloading Visual Studio Code v$latest_v..."
  curl -fsSL "https://update.code.visualstudio.com/latest/${VSCODE_OS}/stable" -o "$archive"
  ui_info "Extracting Visual Studio Code..."
  ditto -xk "$archive" "$extract_dir"
  install_app_bundle "$extract_dir/Visual Studio Code.app" "$VSCODE_APP"
  ui_ok "Visual Studio Code installed (v$(app_bundle_version "$VSCODE_APP"))."
}

vscode_ext_installed() {
  local ext_id="$1"
  [[ -d "$HOME/.vscode/extensions" ]] && ls -1 "$HOME/.vscode/extensions" 2>/dev/null | grep -qi "^${ext_id}-"
}

install_vscode_extensions() {
  local run_update="${1:-0}"
  ui_header "VS Code Extensions (Antigravity + Claude Code)"
  if [[ ! -x "$VSCODE_BIN/code" ]]; then
    ui_warn "Visual Studio Code not installed yet — installing VS Code first..."
    install_vscode
  fi

  local ext to_install=""
  for ext in google.google-antigravity anthropic.claude-code; do
    if [[ "$run_update" -eq 1 || "$FORCE" -eq 1 ]] || ! vscode_ext_installed "$ext"; then
      to_install="$to_install $ext"
    else
      ui_skip "Extension '$ext' already installed."
    fi
  done

  if [[ -z "${to_install// /}" ]]; then
    return 0
  fi

  local args=""
  for ext in $to_install; do
    ui_info "Installing/updating $ext..."
    if [[ "$run_update" -eq 1 || "$FORCE" -eq 1 ]]; then
      "$VSCODE_BIN/code" --install-extension "$ext" --force
    else
      "$VSCODE_BIN/code" --install-extension "$ext"
    fi
  done
  ui_ok "VS Code extensions ready."
}

install_orca() {
  ui_header "Orca by StablyAI ($ORCA_ARCH)"
  local local_v latest_v
  local_v="$(app_bundle_version "$ORCA_APP")"
  latest_v="$(gh_latest_tag "stablyai/orca" 2>/dev/null || echo "?")"
  if is_up_to_date "$local_v" "$latest_v"; then
    ui_skip "Orca already up to date (v$local_v)."
    return 0
  fi

  local pattern
  if [[ "$ORCA_ARCH" == "arm64" ]]; then
    pattern="^Orca-.*-arm64-mac\\.zip$"
  else
    pattern="^Orca-[0-9].*-mac\\.zip$"
  fi
  local url
  url="$(gh_asset_url "stablyai/orca" "$pattern")"
  local archive="$TMP_DIR/orca.zip"
  local extract_dir="$TMP_DIR/orca_extract"
  rm -rf "$extract_dir" && mkdir -p "$extract_dir"
  ui_info "Downloading Orca v$latest_v..."
  curl -fsSL "$url" -o "$archive"
  ditto -xk "$archive" "$extract_dir"
  install_app_bundle "$extract_dir/Orca.app" "$ORCA_APP"
  ui_ok "Orca installed (v$(app_bundle_version "$ORCA_APP"))."
}

install_keepingyouawake() {
  ui_header "KeepingYouAwake"
  local local_v latest_v
  local_v="$(app_bundle_version "$KYA_APP")"
  latest_v="$(gh_latest_tag "newmarcel/KeepingYouAwake" 2>/dev/null || echo "?")"
  if is_up_to_date "$local_v" "$latest_v"; then
    ui_skip "KeepingYouAwake already up to date (v$local_v)."
    return 0
  fi

  local url
  url="$(gh_asset_url "newmarcel/KeepingYouAwake" "^KeepingYouAwake-.*\\.zip$")"
  local archive="$TMP_DIR/keepingyouawake.zip"
  local extract_dir="$TMP_DIR/kya_extract"
  rm -rf "$extract_dir" && mkdir -p "$extract_dir"
  ui_info "Downloading KeepingYouAwake v$latest_v..."
  curl -fsSL "$url" -o "$archive"
  ditto -xk "$archive" "$extract_dir"
  install_app_bundle "$extract_dir/KeepingYouAwake.app" "$KYA_APP"
  ui_ok "KeepingYouAwake installed (v$(app_bundle_version "$KYA_APP"))."
}

install_adb() {
  ui_header "Android Platform Tools (adb & fastboot)"
  local local_v latest_v
  local_v="$(adb_local_version)"
  latest_v="$(adb_latest_version 2>/dev/null || echo "?")"
  if is_up_to_date "$local_v" "$latest_v"; then
    ui_skip "Android Platform Tools (adb) already up to date (v$local_v)."
    return 0
  fi

  local archive="$TMP_DIR/platform-tools.zip"
  local extract_dir="$TMP_DIR/platform_tools_extract"
  rm -rf "$extract_dir" && mkdir -p "$extract_dir"
  ui_info "Downloading Android SDK Platform Tools (latest: v$latest_v)..."
  curl -fsSL "https://dl.google.com/android/repository/platform-tools-latest-darwin.zip" -o "$archive"
  ditto -xk "$archive" "$extract_dir"

  mkdir -p "$(dirname "$ANDROID_PLATFORM_TOOLS")"
  local backup_dir="${ANDROID_PLATFORM_TOOLS}.bak.$$"
  if [[ -d "$ANDROID_PLATFORM_TOOLS" ]]; then
    mv "$ANDROID_PLATFORM_TOOLS" "$backup_dir"
  fi
  if mv "$extract_dir/platform-tools" "$ANDROID_PLATFORM_TOOLS"; then
    rm -rf "$backup_dir" 2>/dev/null || true
  else
    if [[ -d "$backup_dir" ]]; then
      mv "$backup_dir" "$ANDROID_PLATFORM_TOOLS"
    fi
    return 1
  fi
  ui_ok "Android Platform Tools installed to $ANDROID_PLATFORM_TOOLS (v$(adb_local_version))."
}

install_xcode() {
  ui_header "Xcode (Full IDE & Developer Tools)"
  local local_v latest_v
  local_v="$(app_bundle_version "$XCODE_APP")"
  latest_v="$(xcode_latest_version 2>/dev/null || echo "?")"

  if [[ ! -d "$XCODE_APP" ]]; then
    if command -v xcodes >/dev/null 2>&1; then
      ui_info "Installing latest Xcode via xcodes..."
      xcodes install --latest
    elif command -v mas >/dev/null 2>&1; then
      ui_info "Installing Xcode from Mac App Store via mas..."
      mas install 497799835
    else
      ui_warn "Xcode must be downloaded from the Mac App Store (or Apple Developer Portal)."
      ui_info "Opening Xcode in the Mac App Store..."
      open "macappstore://apps.apple.com/app/id497799835" 2>/dev/null \
        || open "https://apps.apple.com/app/xcode/id497799835" 2>/dev/null || true
      ui_info "Once Xcode finishes installing into /Applications/Xcode.app, re-run this script to accept the license and configure xcode-select."
      return 0
    fi
    local_v="$(app_bundle_version "$XCODE_APP")"
  else
    if is_up_to_date "$local_v" "$latest_v"; then
      ui_skip "Xcode already up to date (v$local_v)."
    else
      ui_warn "Xcode v$local_v installed (latest stable is v$latest_v) — update via Mac App Store."
      if ui_confirm "Open Xcode in the Mac App Store to update?"; then
        open "macappstore://apps.apple.com/app/id497799835" 2>/dev/null || true
      fi
    fi
  fi

  # Idempotent post-install configuration when Xcode.app exists
  if [[ -d "$XCODE_APP" ]]; then
    local active_dev
    active_dev="$(xcode-select -p 2>/dev/null || true)"
    if [[ "$active_dev" != "$XCODE_APP/Contents/Developer" ]]; then
      ui_info "Switching active developer directory to $XCODE_APP/Contents/Developer (requires sudo)..."
      sudo xcode-select --switch "$XCODE_APP/Contents/Developer"
      ui_ok "Active developer directory set to Xcode.app."
    else
      ui_skip "xcode-select already points to $XCODE_APP/Contents/Developer."
    fi

    if xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
      ui_skip "Xcode license and first-launch components already configured."
    else
      ui_info "Accepting Xcode license and running first-launch setup (requires sudo)..."
      sudo xcodebuild -license accept
      sudo xcodebuild -runFirstLaunch
      ui_ok "Xcode license accepted and components initialized."
    fi
  fi
}

install_podman() {
  ui_header "Podman CLI & Machine ($PODMAN_PKG_ARCH)"
  local local_v latest_v
  local_v="$(podman_local_version)"
  latest_v="$(gh_latest_tag "containers/podman" 2>/dev/null || echo "?")"

  if is_up_to_date "$local_v" "$latest_v"; then
    ui_skip "Podman CLI already up to date (v$local_v)."
  else
    local url
    url="$(gh_asset_url "containers/podman" "^podman-installer-macos-${PODMAN_PKG_ARCH}\\.pkg$")"
    local pkg="$TMP_DIR/podman.pkg"
    ui_info "Downloading Podman v$latest_v ($PODMAN_PKG_ARCH)..."
    curl -fsSL "$url" -o "$pkg"
    ui_info "Installing Podman package (requires sudo)..."
    sudo installer -pkg "$pkg" -target /
    export PATH="$PODMAN_BIN:$PATH"
    ui_ok "Podman installed (v$(podman_local_version))."
  fi

  # Idempotently ensure a Podman VM exists and is running for container dev
  if command -v podman >/dev/null 2>&1; then
    local machines
    machines="$(podman machine list --format '{{.Name}}' 2>/dev/null || true)"
    if [[ -z "$machines" ]]; then
      if ui_confirm "Initialize default Podman machine VM now?"; then
        podman machine init
        ui_ok "Default Podman machine initialized."
      fi
    else
      ui_skip "Podman machine already initialized."
    fi

    local running
    running="$(podman machine list --format '{{.Running}}' 2>/dev/null | grep -i true || true)"
    if [[ -z "$running" ]] && [[ -n "$(podman machine list --format '{{.Name}}' 2>/dev/null || true)" ]]; then
      if ui_confirm "Start default Podman machine now?"; then
        podman machine start
        ui_ok "Podman machine is running."
      fi
    elif [[ -n "$running" ]]; then
      ui_skip "Podman machine already running."
    fi
  fi
}

install_podman_desktop() {
  ui_header "Podman Desktop ($PODMAN_DESKTOP_ARCH)"
  local local_v latest_v
  local_v="$(app_bundle_version "$PODMAN_DESKTOP_APP")"
  latest_v="$(gh_latest_tag "podman-desktop/podman-desktop" 2>/dev/null || echo "?")"
  if is_up_to_date "$local_v" "$latest_v"; then
    ui_skip "Podman Desktop already up to date (v$local_v)."
    return 0
  fi

  local url
  url="$(gh_asset_url "podman-desktop/podman-desktop" "^podman-desktop-.*-${PODMAN_DESKTOP_ARCH}\\.dmg$" \
    || gh_asset_url "podman-desktop/podman-desktop" "^podman-desktop-.*-universal\\.dmg$")"
  local dmg="$TMP_DIR/podman-desktop.dmg"
  local mount_point="$TMP_DIR/pd_mount"
  rm -rf "$mount_point" && mkdir -p "$mount_point"
  ui_info "Downloading Podman Desktop v$latest_v..."
  curl -fsSL "$url" -o "$dmg"
  ui_info "Mounting disk image..."
  hdiutil attach -nobrowse -quiet -mountpoint "$mount_point" "$dmg"
  MOUNTED_DMGS="$MOUNTED_DMGS $mount_point"
  install_app_bundle "$mount_point/Podman Desktop.app" "$PODMAN_DESKTOP_APP"
  hdiutil detach "$mount_point" -quiet 2>/dev/null || diskutil eject "$mount_point" >/dev/null 2>&1 || true
  ui_ok "Podman Desktop installed (v$(app_bundle_version "$PODMAN_DESKTOP_APP"))."
}

install_claude_desktop() {
  install_cask_app "Claude Desktop" "claude" "Claude.app" "$CLAUDE_APP"
}

install_whatsapp() {
  install_cask_app "WhatsApp Desktop" "whatsapp" "WhatsApp.app" "$WHATSAPP_APP"
}

install_gemini_desktop() {
  install_cask_app "Gemini Desktop" "google-gemini" "Gemini.app" "$GEMINI_APP"
}

install_ghostty() {
  install_cask_app "Ghostty" "ghostty" "Ghostty.app" "$GHOSTTY_APP"
}

keyboard_layout_enabled() {
  local sources
  sources="$(defaults read com.apple.HIToolbox AppleEnabledInputSources 2>/dev/null || true)"
  [[ "$sources" == *'"USInternational-PC"'* ]]
}

# Enables and selects "U.S. International – PC", keeping the layouts already enabled.
# Once enabled it is left alone, so switching to another layout is not undone on re-runs.
configure_keyboard() {
  ui_header "Keyboard Layout (U.S. International – PC)"
  if [[ "$FORCE" -eq 0 ]] && keyboard_layout_enabled; then
    ui_skip "U.S. International – PC is already enabled."
    return 0
  fi

  local swift_file="$TMP_DIR/keyboard.swift"
  cat >"$swift_file" <<'SWIFTEOF'
import Carbon
let filter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.USInternational-PC"] as CFDictionary
guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
      let layout = list.first,
      TISEnableInputSource(layout) == noErr,
      TISSelectInputSource(layout) == noErr
else { exit(1) }
SWIFTEOF
  if ! swift "$swift_file"; then
    ui_err "Could not enable the layout. Add it in System Settings > Keyboard > Input Sources."
    return 1
  fi
  ui_ok "U.S. International – PC enabled and selected (other layouts kept)."
}

install_protonvpn() {
  install_cask_app "Proton VPN" "protonvpn" "ProtonVPN.app" "$PROTONVPN_APP"
}

# Tailscale ships as a .pkg (it includes a system extension), so install_cask_app does not apply.
install_tailscale() {
  ui_header "Tailscale"
  if [[ -d "$TAILSCALE_APP/Contents/_MASReceipt" ]]; then
    ui_skip "Tailscale was installed from the Mac App Store, which keeps it updated."
    return 0
  fi

  local local_v latest_v
  local_v="$(app_bundle_version "$TAILSCALE_APP")"
  latest_v="$(cask_version "tailscale-app" 2>/dev/null || echo "?")"
  if is_up_to_date "$local_v" "$latest_v"; then
    ui_skip "Tailscale already up to date (v$local_v)."
    return 0
  fi

  local url sha
  url="$(cask_url "tailscale-app")"
  sha="$(cask_sha256 "tailscale-app")"
  local pkg="$TMP_DIR/tailscale.pkg"
  ui_info "Downloading Tailscale v$latest_v..."
  curl -fsSL "$url" -o "$pkg"
  verify_sha256 "$pkg" "$sha"
  ui_info "Installing Tailscale package (requires sudo)..."
  sudo installer -pkg "$pkg" -target /
  ui_ok "Tailscale installed (v$(app_bundle_version "$TAILSCALE_APP"))."
}

# ------------------------------------------------------------------------------
# GitHub Setup Wizard (Idempotent)
# ------------------------------------------------------------------------------
setup_github() {
  ui_header "GitHub & Git Setup"

  # 1. Global Git identity
  local cur_name cur_email new_name new_email
  cur_name="$(git config --global user.name 2>/dev/null || true)"
  cur_email="$(git config --global user.email 2>/dev/null || true)"

  if [[ -n "$cur_name" && -n "$cur_email" ]]; then
    ui_skip "Git identity already configured: $cur_name <$cur_email>"
    if ui_confirm "Update global git name/email?"; then
      new_name="$(ui_input "Git user.name:" "Your Name" "$cur_name")"
      new_email="$(ui_input "Git user.email:" "you@example.com" "$cur_email")"
      [[ -n "$new_name" ]] && git config --global user.name "$new_name"
      [[ -n "$new_email" ]] && git config --global user.email "$new_email"
    fi
  else
    new_name="$(ui_input "Git user.name:" "Your Name" "")"
    new_email="$(ui_input "Git user.email:" "you@example.com" "")"
    [[ -n "$new_name" ]] && git config --global user.name "$new_name"
    [[ -n "$new_email" ]] && git config --global user.email "$new_email"
  fi

  if [[ "$(git config --global init.defaultBranch 2>/dev/null || true)" != "main" ]]; then
    git config --global init.defaultBranch main
  fi
  if [[ "$(git config --global pull.rebase 2>/dev/null || true)" != "false" ]]; then
    git config --global pull.rebase false
  fi
  ui_ok "Git defaults ensured (init.defaultBranch=main, pull.rebase=false)."

  # 2. GitHub CLI (gh)
  install_gh

  # 3. GitHub Authentication
  if gh auth status >/dev/null 2>&1; then
    ui_skip "Already authenticated with GitHub via gh."
  else
    if ui_confirm "Log in to GitHub now via 'gh auth login'?"; then
      gh auth login -p https -w
    fi
  fi

  # 4. SSH Key setup for GitHub
  local ssh_key="$HOME/.ssh/id_ed25519"
  if [[ -f "${ssh_key}.pub" ]]; then
    ui_skip "SSH key already exists at ${ssh_key}.pub"
  else
    if ui_confirm "Generate a new Ed25519 SSH key for GitHub?"; then
      mkdir -p "$HOME/.ssh"
      chmod 700 "$HOME/.ssh"
      local key_email
      key_email="$(git config --global user.email 2>/dev/null || echo "${USER}@$(hostname)")"
      ssh-keygen -t ed25519 -C "$key_email" -f "$ssh_key"
    fi
  fi

  if [[ -f "${ssh_key}.pub" ]]; then
    eval "$(ssh-agent -s)" >/dev/null 2>&1 || true
    if [[ ! -f "$HOME/.ssh/config" ]] || ! grep -q "Host github.com" "$HOME/.ssh/config"; then
      mkdir -p "$HOME/.ssh"
      chmod 700 "$HOME/.ssh"
      cat >>"$HOME/.ssh/config" <<'EOF'

Host github.com
  AddKeysToAgent yes
  UseKeychain yes
  IdentityFile ~/.ssh/id_ed25519
EOF
      chmod 600 "$HOME/.ssh/config"
      ui_ok "Added Host github.com block to ~/.ssh/config."
    fi
    ssh-add --apple-use-keychain "$ssh_key" 2>/dev/null || ssh-add "$ssh_key" 2>/dev/null || true

    if gh auth status >/dev/null 2>&1; then
      local pub_body
      pub_body="$(awk '{print $2}' "${ssh_key}.pub")"
      if gh ssh-key list 2>/dev/null | grep -q "$pub_body"; then
        ui_skip "SSH public key is already registered on GitHub."
      elif ui_confirm "Upload this SSH key to your GitHub account via gh?"; then
        local key_title
        key_title="$(scutil --get ComputerName 2>/dev/null || hostname)"
        gh ssh-key add "${ssh_key}.pub" --title "$key_title"
        ui_ok "SSH key uploaded to GitHub as '$key_title'."
      fi
    fi
  fi

  # 5. Offer to create/push this script's repository on GitHub if no remote yet
  if [[ -d "$SCRIPT_DIR/.git" ]] && ! git -C "$SCRIPT_DIR" remote get-url origin >/dev/null 2>&1; then
    if gh auth status >/dev/null 2>&1 && ui_confirm "Publish this repo ($(basename "$SCRIPT_DIR")) to your GitHub account?"; then
      local visibility="public"
      if [[ "$HAS_GUM" -eq 1 ]]; then
        visibility="$(gum choose --header "Repository visibility:" "public" "private")"
      fi
      gh repo create "$(basename "$SCRIPT_DIR")" "--${visibility}" --source="$SCRIPT_DIR" --remote=origin --push
      ui_ok "Repository published and pushed to GitHub!"
    fi
  fi
}

# ------------------------------------------------------------------------------
# Status & Update Checker
# ------------------------------------------------------------------------------
# Emits "component|label|status|local_ver|latest_ver" lines into a file
collect_update_report() {
  local report_file="$1"
  : >"$report_file"

  local local_v latest_v cmp st

  # 1. Self repo (if remote configured)
  if [[ -d "$SCRIPT_DIR/.git" ]] && git -C "$SCRIPT_DIR" remote get-url origin >/dev/null 2>&1; then
    IFS='|' read -r st local_v latest_v <<<"$(git_repo_status "$SCRIPT_DIR")"
    printf "self|cfarfan-mac-apps (repo)|%s|%s|%s\n" "$st" "$local_v" "$latest_v" >>"$report_file"
  fi

  # 2. gum
  local_v="$(gum_local_version)"
  latest_v="$(gh_latest_tag "charmbracelet/gum" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "gum|Charm gum|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 3. GitHub CLI (gh)
  local_v="$(gh_local_version)"
  latest_v="$(gh_latest_tag "cli/cli" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "gh|GitHub CLI (gh)|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 4. Oh My Zsh
  IFS='|' read -r st local_v latest_v <<<"$(git_repo_status "$OMZ_DIR")"
  printf "oh-my-zsh|Oh My Zsh|%s|%s|%s\n" "$st" "${local_v:--}" "${latest_v:--}" >>"$report_file"

  # 5. zsh-autosuggestions
  IFS='|' read -r st local_v latest_v <<<"$(git_repo_status "$ZSH_CUSTOM_DIR/plugins/zsh-autosuggestions")"
  printf "zsh-autosuggestions|zsh-autosuggestions|%s|%s|%s\n" "$st" "${local_v:--}" "${latest_v:--}" >>"$report_file"

  # 6. zsh-autocomplete
  IFS='|' read -r st local_v latest_v <<<"$(git_repo_status "$ZSH_CUSTOM_DIR/plugins/zsh-autocomplete")"
  printf "zsh-autocomplete|zsh-autocomplete|%s|%s|%s\n" "$st" "${local_v:--}" "${latest_v:--}" >>"$report_file"

  # 7. Zsh PATH & Plugins config
  if [[ -f "$ZSHRC" ]] \
    && grep -q '# >>> cfarfan-mac-apps >>>' "$ZSHRC" \
    && grep -q 'zsh-autosuggestions' "$ZSHRC" \
    && grep -q 'zsh-autocomplete' "$ZSHRC"; then
    printf "zsh-config|Zsh PATH & Plugins|current|configured|configured\n" >>"$report_file"
  else
    printf "zsh-config|Zsh PATH & Plugins|missing|needs sync|configured\n" >>"$report_file"
  fi

  # 8. Claude Code CLI
  local_v=""
  if command -v claude >/dev/null 2>&1; then
    local_v="$(claude --version 2>/dev/null | awk '{print $1}' || true)"
  fi
  if [[ -z "$local_v" ]]; then
    printf "claude|Claude Code CLI|missing|-|self-update\n" >>"$report_file"
  else
    printf "claude|Claude Code CLI|current|%s|self-update\n" "$local_v" >>"$report_file"
  fi

  # 9. Antigravity CLI
  local_v=""
  if command -v agy >/dev/null 2>&1; then
    local_v="$(agy --version 2>/dev/null | head -n 1 | awk '{print $1}' || true)"
  fi
  latest_v="$(agy_latest_version)"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif [[ "$latest_v" == "self-update" || "$latest_v" == "?" ]]; then
    st="current"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "agy|Antigravity CLI (agy)|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 10. Visual Studio Code
  local_v="$(app_bundle_version "$VSCODE_APP")"
  latest_v="$(vscode_latest_version 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "vscode|Visual Studio Code|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 11. VS Code Extensions
  local ext_count=0
  vscode_ext_installed "google.google-antigravity" && ext_count=$((ext_count + 1))
  vscode_ext_installed "anthropic.claude-code" && ext_count=$((ext_count + 1))
  if [[ "$ext_count" -eq 2 ]]; then
    printf "vscode-extensions|VS Code AGY+Claude Exts|current|2/2|marketplace\n" >>"$report_file"
  else
    printf "vscode-extensions|VS Code AGY+Claude Exts|missing|%d/2|2/2\n" "$ext_count" >>"$report_file"
  fi

  # 12. Xcode
  local_v="$(app_bundle_version "$XCODE_APP")"
  latest_v="$(xcode_latest_version 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "xcode|Xcode (IDE)|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 13. Android Platform Tools (adb)
  local_v="$(adb_local_version)"
  latest_v="$(adb_latest_version 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "adb|Android Tools (adb)|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 14. Podman CLI
  local_v="$(podman_local_version)"
  latest_v="$(gh_latest_tag "containers/podman" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "podman|Podman CLI|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 15. Podman Desktop
  local_v="$(app_bundle_version "$PODMAN_DESKTOP_APP")"
  latest_v="$(gh_latest_tag "podman-desktop/podman-desktop" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "podman-desktop|Podman Desktop|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 16. Orca
  local_v="$(app_bundle_version "$ORCA_APP")"
  latest_v="$(gh_latest_tag "stablyai/orca" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "orca|Orca (StablyAI)|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 17. KeepingYouAwake
  local_v="$(app_bundle_version "$KYA_APP")"
  latest_v="$(gh_latest_tag "newmarcel/KeepingYouAwake" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "keepingyouawake|KeepingYouAwake|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 18. Claude Desktop
  local_v="$(app_bundle_version "$CLAUDE_APP")"
  latest_v="$(cask_version "claude" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "claude-desktop|Claude Desktop|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 19. WhatsApp Desktop
  local_v="$(app_bundle_version "$WHATSAPP_APP")"
  latest_v="$(cask_version "whatsapp" 2>/dev/null || echo "?")"
  local wa_norm="$local_v"
  if [[ "$wa_norm" == 2.* && "$latest_v" != 2.* ]]; then
    wa_norm="${wa_norm#2.}"
  fi
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$wa_norm" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "whatsapp|WhatsApp Desktop|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 20. Gemini Desktop
  local_v="$(app_bundle_version "$GEMINI_APP")"
  latest_v="$(cask_version "google-gemini" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "gemini-desktop|Gemini Desktop|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 21. Ghostty
  local_v="$(app_bundle_version "$GHOSTTY_APP")"
  latest_v="$(cask_version "ghostty" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "ghostty|Ghostty (terminal)|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 22. tmux
  local_v="$(tmux_local_version)"
  latest_v="$(gh_latest_tag "tmux/tmux-builds" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "tmux|tmux|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 23. Homebrew
  local_v="$(brew_local_version)"
  latest_v="$(gh_latest_tag "Homebrew/brew" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "homebrew|Homebrew (brew)|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 24. Tailscale
  local_v="$(app_bundle_version "$TAILSCALE_APP")"
  latest_v="$(cask_version "tailscale-app" 2>/dev/null || echo "?")"
  if [[ -d "$TAILSCALE_APP/Contents/_MASReceipt" ]]; then
    st="current"
    latest_v="App Store"
  elif [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "tailscale|Tailscale|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 25. Proton VPN
  local_v="$(app_bundle_version "$PROTONVPN_APP")"
  latest_v="$(cask_version "protonvpn" 2>/dev/null || echo "?")"
  if [[ -z "$local_v" ]]; then
    st="missing"
  elif is_up_to_date "$local_v" "$latest_v"; then
    st="current"
  else
    st="outdated"
  fi
  printf "protonvpn|Proton VPN|%s|%s|%s\n" "$st" "${local_v:--}" "$latest_v" >>"$report_file"

  # 26. Keyboard layout
  if keyboard_layout_enabled; then
    printf "keyboard|Keyboard (US Intl – PC)|current|configured|configured\n" >>"$report_file"
  else
    printf "keyboard|Keyboard (US Intl – PC)|missing|-|configured\n" >>"$report_file"
  fi
}

print_update_report() {
  local report_file="$1"
  python3 - "$report_file" <<'PYEOF'
import sys

badges = {
    "current": "✓ Up to date",
    "outdated": "↑ Update avail",
    "missing": "○ Not installed",
}

print()
print(f"{'COMPONENT':<26} {'STATUS':<17} {'INSTALLED':<14} {'LATEST':<18}")
print(f"{'-'*26} {'-'*17} {'-'*14} {'-'*18}")
with open(sys.argv[1], encoding="utf-8") as f:
    for line in f:
        line = line.rstrip("\n")
        if not line:
            continue
        parts = line.split("|")
        if len(parts) < 5:
            continue
        _, label, st, local_v, latest_v = parts[:5]
        badge = badges.get(st, st)
        print(f"{label:<26} {badge:<17} {local_v:<14} {latest_v:<18}")
print()
PYEOF
}

run_component() {
  local comp="$1"
  local update_mode="${2:-0}"
  case "$comp" in
    self)
      ui_header "Updating cfarfan-mac-apps repo"
      git -C "$SCRIPT_DIR" pull --ff-only
      ui_ok "cfarfan-mac-apps repo updated."
      ;;
    gum)                 install_gum ;;
    homebrew)            install_homebrew ;;
    gh)                  install_gh ;;
    oh-my-zsh)           install_oh_my_zsh ;;
    zsh-autosuggestions) install_zsh_autosuggestions ;;
    zsh-autocomplete)    install_zsh_autocomplete ;;
    zsh-config)          configure_zsh_profile ;;
    claude)              install_claude "$update_mode" ;;
    agy)                 install_agy "$update_mode" ;;
    vscode)              install_vscode ;;
    vscode-extensions)   install_vscode_extensions "$update_mode" ;;
    xcode)               install_xcode ;;
    adb)                 install_adb ;;
    podman)              install_podman ;;
    podman-desktop)      install_podman_desktop ;;
    orca)                install_orca ;;
    keepingyouawake)     install_keepingyouawake ;;
    claude-desktop)      install_claude_desktop ;;
    whatsapp)            install_whatsapp ;;
    gemini-desktop)      install_gemini_desktop ;;
    ghostty)             install_ghostty ;;
    tmux)                install_tmux ;;
    tailscale)           install_tailscale ;;
    protonvpn)           install_protonvpn ;;
    keyboard)            configure_keyboard ;;
    github-setup)        setup_github ;;
    *)
      ui_warn "Unknown component: $comp"
      ;;
  esac
}

# Runs one component so that a failure is reported and the remaining ones still run.
# The subshell keeps `set -e` active inside the component; do not call this from an
# `if`, `||` or `!`, which would disable it.
run_step() {
  local comp="$1" rc
  set +e
  (
    trap detach_dmgs EXIT
    set -e
    run_component "$@"
  )
  rc=$?
  set -e
  if [[ "$rc" -eq 130 || "$rc" -eq 143 ]]; then
    exit "$rc"
  fi
  if [[ "$rc" -ne 0 ]]; then
    ui_err "$comp failed (exit $rc). Continuing with the next component."
    FAILED_COMPONENTS="$FAILED_COMPONENTS $comp"
  fi
  refresh_gum_state
}

# Prints the success message, or the components that failed since the last summary.
finish_steps() {
  if [[ -n "$FAILED_COMPONENTS" ]]; then
    ui_warn "Finished, but these failed:$FAILED_COMPONENTS. Re-run the script to retry them."
    ANY_FAILED=1
    FAILED_COMPONENTS=""
  else
    ui_ok "$1"
  fi
}

action_check_updates() {
  local auto_offer="${1:-1}"
  local report_file="$TMP_DIR/update_report.txt"

  ui_header "Checking installed apps & upstream versions..."
  collect_update_report "$report_file"
  print_update_report "$report_file"

  local outdated_list=""
  local comp label st local_v latest_v
  while IFS='|' read -r comp label st local_v latest_v; do
    if [[ "$st" == "outdated" ]]; then
      outdated_list="$outdated_list $comp"
    fi
  done <"$report_file"

  if [[ -z "${outdated_list// /}" ]]; then
    ui_ok "Everything installed is up to date!"
    return 0
  fi

  ui_warn "Updates available for:$outdated_list"
  if [[ "$auto_offer" -eq 1 ]] && ui_confirm "Update all outdated components now?"; then
    for comp in $outdated_list; do
      run_step "$comp" 1
    done
    finish_steps "All outdated components updated!"
  fi
}

action_update_all() {
  local report_file="$TMP_DIR/update_report.txt"
  ui_header "Checking installed components for updates..."
  collect_update_report "$report_file"
  print_update_report "$report_file"

  local comp label st local_v latest_v updated=0
  # Read the list on fd 3: components prompt on stdin and would swallow the rest of it.
  while IFS='|' read -r comp label st local_v latest_v <&3; do
    if [[ "$st" == "outdated" ]]; then
      run_step "$comp" 1 3<&-
      updated=$((updated + 1))
    fi
  done 3<"$report_file"

  # Also refresh self-updating CLIs and VS Code extensions if installed
  if command -v claude >/dev/null 2>&1; then
    run_step claude 1
  fi
  if command -v agy >/dev/null 2>&1; then
    run_step agy 1
  fi
  if [[ -x "$VSCODE_BIN/code" ]]; then
    run_step vscode-extensions 1
  fi

  if [[ "$updated" -eq 0 ]]; then
    finish_steps "All versioned components were already up to date (CLIs & extensions refreshed)."
  else
    finish_steps "Updated $updated component(s)."
  fi
}

action_install_all() {
  local components="gum homebrew gh oh-my-zsh zsh-autosuggestions zsh-autocomplete zsh-config claude agy vscode vscode-extensions xcode adb podman podman-desktop orca keepingyouawake claude-desktop whatsapp gemini-desktop ghostty tmux tailscale protonvpn keyboard"
  local comp
  for comp in $components; do
    run_step "$comp" 0
  done
  finish_steps "Full Mac setup complete! Restart your terminal or run: exec zsh"
}

action_interactive_select() {
  local choices
  choices="$(gum choose --no-limit --height 28 \
    --header "Select components to install or sync (Space to toggle, Enter to confirm):" \
    --selected="oh-my-zsh,zsh-autosuggestions,zsh-autocomplete,zsh-config,homebrew,gh,claude,agy,vscode,vscode-extensions,xcode,adb,podman,podman-desktop,orca,keepingyouawake,claude-desktop,whatsapp,gemini-desktop,ghostty,tmux,tailscale,protonvpn,keyboard" \
    "oh-my-zsh" \
    "zsh-autosuggestions" \
    "zsh-autocomplete" \
    "zsh-config" \
    "homebrew" \
    "gh" \
    "claude" \
    "agy" \
    "vscode" \
    "vscode-extensions" \
    "xcode" \
    "adb" \
    "podman" \
    "podman-desktop" \
    "orca" \
    "keepingyouawake" \
    "claude-desktop" \
    "whatsapp" \
    "gemini-desktop" \
    "ghostty" \
    "tmux" \
    "tailscale" \
    "protonvpn" \
    "keyboard" \
    "github-setup" || true)"

  if [[ -z "$choices" ]]; then
    ui_info "Nothing selected."
    return 0
  fi

  local item
  # Read the list on fd 3: components prompt on stdin and would swallow the rest of it.
  while IFS= read -r item <&3; do
    if [[ -n "$item" ]]; then
      run_step "$item" 0 3<&-
    fi
  done 3<<<"$choices"

  finish_steps "Selected tasks finished! Run 'exec zsh' if shell config changed."
}

interactive_menu() {
  while true; do
    ui_banner
    local action
    action="$(gum choose --header "What would you like to do?" \
      "Install / Select Apps & Tools" \
      "Check for Updates" \
      "Update Everything Installed" \
      "GitHub Setup (git, gh CLI, SSH key & repo)" \
      "Install Everything (Fresh Mac)" \
      "Exit" || echo "Exit")"

    case "$action" in
      "Install / Select Apps & Tools")
        action_interactive_select
        ;;
      "Check for Updates")
        action_check_updates 1
        ;;
      "Update Everything Installed")
        action_update_all
        ;;
      "GitHub Setup (git, gh CLI, SSH key & repo)")
        setup_github
        ;;
      "Install Everything (Fresh Mac)")
        if ui_confirm "Install and configure all apps, zsh plugins, CLIs, Xcode, adb, Podman, and VS Code extensions?"; then
          action_install_all
          if ui_confirm "Run GitHub setup wizard next?"; then
            setup_github
          fi
        fi
        ;;
      "Exit"|"")
        ui_info "Bye!"
        break
        ;;
    esac

    printf "\n"
    if ! ui_confirm "Return to main menu?"; then
      break
    fi
  done
}

usage() {
  cat <<EOF
Usage: $SCRIPT_NAME [OPTIONS]

Idempotent macOS bootstrap, GitHub setup, and update checker powered by gum.

Options:
  (no args)        Launch interactive gum menu
  --check          Check installed versions vs latest upstream releases
  --update         Update all installed outdated apps, plugins, CLIs & extensions
  --install-all    Idempotently install/configure all apps, zsh, CLIs, Xcode, adb & Podman
  --github         Run the GitHub setup wizard (git config, gh CLI, SSH key, repo)
  --force          Force reinstall even when a component is already up to date
  -y, --yes        Skip confirmation prompts
  -h, --help       Show this help message
EOF
}

# ------------------------------------------------------------------------------
# Main Entrypoint
# ------------------------------------------------------------------------------
main() {
  local mode="menu"

  while [[ $# -gt 0 ]]; do
    case "$1" in
      --check)       mode="check" ;;
      --update)      mode="update" ;;
      --install-all) mode="install-all" ;;
      --github)      mode="github" ;;
      --force)       FORCE=1 ;;
      -y|--yes)      AUTO_YES=1 ;;
      -h|--help)     usage; exit 0 ;;
      *)
        ui_err "Unknown option: $1"
        usage
        exit 1
        ;;
    esac
    shift
  done

  ensure_macos
  ensure_xcode_clt

  case "$mode" in
    check)
      refresh_gum_state
      action_check_updates 0
      ;;
    update)
      ensure_gum
      action_update_all
      ;;
    install-all)
      ensure_gum
      action_install_all
      ;;
    github)
      ensure_gum
      setup_github
      ;;
    menu)
      ensure_gum
      interactive_menu
      return 0
      ;;
  esac

  if [[ "$ANY_FAILED" -eq 1 ]]; then
    exit 1
  fi
}

main "$@"
