# cfarfan-mac-apps

Idempotent interactive macOS bootstrap, app installer, GitHub setup wizard, and update checker powered by [Charm `gum`](https://github.com/charmbracelet/gum).

Safe to re-run as many times as you want on a fresh or existing Mac (Apple Silicon or Intel): every component checks its installed version against upstream releases and skips work when already up to date (unless `--force` is passed).

## What It Installs & Manages

### Shell & Zsh
- **Oh My Zsh** (`~/.oh-my-zsh`)
- **`zsh-autosuggestions`** (`zsh-users/zsh-autosuggestions`)
- **`zsh-autocomplete`** (`marlonrichert/zsh-autocomplete`)
- **`~/.zshrc` managed block** (`# >>> cfarfan-mac-apps >>>` ... `# <<< cfarfan-mac-apps <<<`) for `PATH` (`~/.local/bin`, Android `platform-tools`, `/opt/podman/bin`, VS Code CLI) and Oh My Zsh plugins

### Developer Toolchains & Containers
- **Xcode (Full IDE)** — checks `/Applications/Xcode.app` vs latest stable release (`xcodereleases.com`), installs via `xcodes`/`mas` or opens Mac App Store, switches `xcode-select`, accepts license, and runs first-launch setup idempotently
- **Android Platform Tools (`adb` & `fastboot`)** — installs Google's official `platform-tools-latest-darwin.zip` to `~/.local/share/android/platform-tools`
- **Podman CLI & Machine** (`containers/podman`) — installs the official macOS `.pkg` and idempotently initializes & starts the default Podman Linux VM
- **Podman Desktop** (`podman-desktop/podman-desktop`) — GUI for managing Podman machines, containers, images, volumes, and Docker-compatible sockets

### CLIs & GitHub Setup
- **Charm `gum`** (`charmbracelet/gum`) — auto-bootstrapped into `~/.local/bin/gum`
- **GitHub CLI (`gh`)** (`cli/cli`)
- **Claude Code CLI (`claude`)**
- **Google Antigravity CLI (`agy`)**
- **GitHub Setup Wizard**: configures global `git` identity & defaults, installs/authenticates `gh`, generates & uploads an Ed25519 SSH key (checking if already registered on GitHub) with macOS Keychain support, and can publish this repository to GitHub

### Desktop Apps & Extensions
- **Visual Studio Code** + `code` CLI on `PATH`
- **VS Code Extensions**:
  - Google Antigravity (`google.google-antigravity`)
  - Claude Code (`anthropic.claude-code`)
- **Orca** (`stablyai/orca`)
- **KeepingYouAwake** (`newmarcel/KeepingYouAwake`)
- **Claude Desktop** (`Claude.app`)
- **WhatsApp Desktop** (`WhatsApp.app`)
- **Gemini Desktop** (`Gemini.app`)
- **Ghostty** (`Ghostty.app`) — terminal emulator

## Usage

```zsh
./cfarfan-mac-apps.sh                # Interactive gum TUI menu
./cfarfan-mac-apps.sh --check        # Check installed vs latest upstream versions
./cfarfan-mac-apps.sh --update       # Update all outdated installed components
./cfarfan-mac-apps.sh --install-all  # Idempotently install & configure everything
./cfarfan-mac-apps.sh --github       # Run GitHub setup wizard (git, gh, SSH, repo)
./cfarfan-mac-apps.sh --force        # Reinstall even if already up to date
./cfarfan-mac-apps.sh --help         # Show usage
```

### Fresh Mac One-Liner (after publishing to GitHub)

```zsh
git clone https://github.com/<your-username>/cfarfan-mac-apps.git ~/repositories/cfarfan-mac-apps
~/repositories/cfarfan-mac-apps/cfarfan-mac-apps.sh
```
