# cfarfan-mac-apps

Interactive macOS bootstrap, app installer, GitHub setup wizard, and update checker powered by [Charm `gum`](https://github.com/charmbracelet/gum).

Works on a fresh Mac (Apple Silicon or Intel) without requiring Homebrew or `sudo` — it automatically checks for Xcode Command Line Tools and bootstraps `gum` into `~/.local/bin/gum` on first run.

## What It Installs & Manages

### Shell & Zsh
- **Oh My Zsh** (`~/.oh-my-zsh`)
- **`zsh-autosuggestions`** (`zsh-users/zsh-autosuggestions`)
- **`zsh-autocomplete`** (`marlonrichert/zsh-autocomplete`)
- **`~/.zshrc` configuration** (`PATH` for `~/.local/bin` & VS Code CLI + enabled plugins)

### CLIs & GitHub Setup
- **Charm `gum`** (`charmbracelet/gum`)
- **GitHub CLI (`gh`)** (`cli/cli`)
- **Claude Code CLI (`claude`)**
- **Google Antigravity CLI (`agy`)**
- **GitHub Setup Wizard**: configures global `git` identity & defaults, installs/authenticates `gh`, generates & uploads an Ed25519 SSH key with macOS Keychain support, and can publish this repository to GitHub.

### Desktop Apps & Extensions
- **Visual Studio Code** + `code` CLI on `PATH`
- **VS Code Extensions**:
  - Google Antigravity (`google.google-antigravity`)
  - Claude Code (`anthropic.claude-code`)
- **Orca** (`stablyai/orca`)
- **KeepingYouAwake** (`newmarcel/KeepingYouAwake`)
- **BetterDisplay** (`waydabber/BetterDisplay`)

## Usage

```zsh
./cfarfan-mac-apps.sh              # Interactive gum TUI menu
./cfarfan-mac-apps.sh --check      # Check installed vs latest upstream versions
./cfarfan-mac-apps.sh --update     # Update all outdated installed components
./cfarfan-mac-apps.sh --install-all # Install & configure everything
./cfarfan-mac-apps.sh --github     # Run GitHub setup wizard (git, gh, SSH, repo)
./cfarfan-mac-apps.sh --help       # Show usage
```

### Fresh Mac One-Liner (after publishing to GitHub)

```zsh
git clone https://github.com/<your-username>/cfarfan-mac-apps.git ~/repositories/cfarfan-mac-apps
~/repositories/cfarfan-mac-apps/cfarfan-mac-apps.sh
```
