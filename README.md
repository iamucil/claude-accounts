# claude-accounts

Seamless multi-account switching for **Claude Code on macOS**.

## Quick install

```sh
# curl
sh -c "$(curl -fsSL https://raw.githubusercontent.com/iamucil/claude-accounts/main/bootstrap.sh)"

# or wget
sh -c "$(wget -qO- https://raw.githubusercontent.com/iamucil/claude-accounts/main/bootstrap.sh)"
```

Then reload your shell (`source ~/.oh-my-zsh/custom/aliases.zsh` or open a new terminal).

The bootstrap clones this repo into `~/.claude-accounts` (or updates it if already
present) and runs `install.sh`. Override targets with env vars:
`CLAUDE_ACCOUNTS_REPO`, `CLAUDE_ACCOUNTS_HOME`, `CLAUDE_ACCOUNTS_BRANCH`.

### Prerequisites

| Tool | Why | Check |
|------|-----|-------|
| **Zsh** | the engine + aliases are zsh | `zsh --version` |
| **Git** | clone/update the repo | `git --version` |
| **curl** *or* **wget** | download the bootstrap | `curl --version` / `wget --version` |
| macOS + Claude Code | the tool wraps `claude` | `claude --version` |

The bootstrap checks all of these and stops with a clear message if any are missing.

## The problem this solves

`CLAUDE_CONFIG_DIR` cleanly isolates **everything except credentials**: settings,
history, projects, `.claude.json`, agents, skills, plugins. But on macOS the OAuth
token lives in the **shared login Keychain** (service `Claude Code-credentials`),
*not* inside the config dir. So two config dirs would overwrite each other's login —
only one account could be signed in at a time.

`claude-accounts` works around this. Each profile keeps its own token as a `0600`
file inside its config dir. On launch the engine restores that profile's token into
the Keychain; on exit it saves the (possibly refreshed) token back. Both accounts
stay logged in; switching is instant.

## Layout

| Path | Purpose |
|------|---------|
| `~/.claude-accounts/claude-accounts.zsh` | engine (functions + Keychain swap + completion) |
| `~/.claude-accounts/install.sh` | idempotent installer / "patch command" |
| `~/.claude-personal/` | personal-account config dir (`ecko.ucil@gmail.com`) |
| `~/.claude-enterprise/` | enterprise-account config dir (`eko.susilo@privy.id`) |
| `~/.claude-<profile>/.keychain-credentials.json` | that profile's saved token (`0600`) |
| `~/.oh-my-zsh/custom/aliases.zsh` | managed block: sources the engine + defines aliases |

Inside each profile dir, `agents/ commands/ skills/ plugins/ hooks/ output-styles/
rules/ themes/ get-shit-done/` are **symlinks** into `~/.claude` (shared tooling),
while `settings.json` is **copied** and `history.jsonl / projects/ .claude.json /
.keychain-credentials.json` are **per-account**.

## Commands

```
cce            launch Claude — enterprise account     (alias: cc-enterprise)
ccp            launch Claude — personal account        (alias: cc-personal)
cc-accounts    list profiles + login status            (= claude-acct-list)
cc-which       which profile owns the active token     (= claude-acct-current)

claude-acct <profile> [args...]   generic launcher (passes args through to claude)
claude-acct-login  <profile>      force a fresh /login for a profile
claude-acct-logout <profile>      drop a profile's saved token
claude-accounts install           re-run the installer (safe, idempotent)
claude-accounts help              full help
```

Tab-completion is provided for profile names and subcommands.

## Install / re-install (the "patch command")

```bash
bash ~/.claude-accounts/install.sh      # or:  claude-accounts install
source ~/.oh-my-zsh/custom/aliases.zsh  # or open a new terminal
```

On a new machine: use the [Quick install](#quick-install) one-liner, or clone manually:

```sh
git clone https://github.com/iamucil/claude-accounts.git ~/.claude-accounts
bash ~/.claude-accounts/install.sh
```

To update later: `git -C ~/.claude-accounts pull && claude-accounts install`.

## First-time login

The installer seeds `enterprise` from your current Keychain login, so `cce` just
works. The first `ccp` has no saved token → Claude prompts `/login`; sign in as the
personal account. After that both switch instantly.

## Notes & caveats

- **Keychain access prompt:** the very first read of the existing Keychain item may
  show a macOS "allow access" dialog (the item was created by Claude.app). Click
  *Always Allow*. The engine then rewrites the item with an open ACL (`-A`) so future
  swaps are silent.
- **Tokens on disk:** saved tokens are `0600` files — the same posture Claude Code
  itself uses on Linux/Windows (`.credentials.json`). Treat them like any secret.
- **Don't run two *different* accounts simultaneously.** Save-on-exit makes sequential
  switching reliable; two live sessions on different accounts share one Keychain slot
  and can clobber each other's refreshed token.
- **Plain `claude` is untouched** — it still uses `~/.claude` and the Keychain
  directly.

## Uninstall

```bash
# 1. remove the managed block from aliases.zsh
sed -i '' '/# >>> claude-accounts >>>/,/# <<< claude-accounts <<</d' ~/.oh-my-zsh/custom/aliases.zsh
# 2. (optional) drop the tooling + per-account dirs
rm -rf ~/.claude-accounts ~/.claude-personal ~/.claude-enterprise
# 3. log back into your everyday account so the Keychain holds its token
claude   # then /login
```
