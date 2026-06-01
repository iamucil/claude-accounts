#!/usr/bin/env sh
# bootstrap.sh — one-line installer for claude-accounts.
#
#   curl -fsSL https://raw.githubusercontent.com/iamucil/claude-accounts/main/bootstrap.sh | sh
#   wget -qO-  https://raw.githubusercontent.com/iamucil/claude-accounts/main/bootstrap.sh | sh
#
# It checks prerequisites, clones (or updates) the repo into ~/.claude-accounts,
# and runs install.sh. POSIX sh — safe to pipe from curl/wget.
#
# Overridable via env:
#   CLAUDE_ACCOUNTS_REPO    git URL to clone           (default: GitHub iamucil/claude-accounts)
#   CLAUDE_ACCOUNTS_HOME    install dir                (default: ~/.claude-accounts)
#   CLAUDE_ACCOUNTS_BRANCH  branch to track            (default: main)

set -eu

REPO_URL="${CLAUDE_ACCOUNTS_REPO:-https://github.com/iamucil/claude-accounts.git}"
DEST="${CLAUDE_ACCOUNTS_HOME:-${HOME}/.claude-accounts}"
BRANCH="${CLAUDE_ACCOUNTS_BRANCH:-main}"

if [ -t 1 ]; then
  B="$(printf '\033[1m')"; G="$(printf '\033[32m')"; Y="$(printf '\033[33m')"; R="$(printf '\033[31m')"; Z="$(printf '\033[0m')"
else
  B=''; G=''; Y=''; R=''; Z=''
fi
say()  { printf '%s\n' "$*"; }
ok()   { printf '   %s✓%s %s\n' "$G" "$Z" "$*"; }
warn() { printf '   %s!%s %s\n' "$Y" "$Z" "$*"; }
die()  { printf '%s✗ %s%s\n' "$R" "$*" "$Z" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

say ""
say "${B}claude-accounts · bootstrap${Z}"

# ── prerequisites ─────────────────────────────────────────────────────────────
say ""
say "${B}▸ Checking prerequisites${Z}"

have zsh || die "zsh is required (install it, then re-run).  check: zsh --version"
ok "zsh    $(zsh --version 2>/dev/null | head -1)"

have git || die "git is required (install it, then re-run).  check: git --version"
ok "git    $(git --version 2>/dev/null | head -1)"

if have curl; then ok "curl   present"
elif have wget; then ok "wget   present"
else die "need curl or wget to download (install one, then re-run)."
fi

have bash || die "bash is required to run the installer."

# ── fetch ─────────────────────────────────────────────────────────────────────
say ""
say "${B}▸ Fetching claude-accounts${Z}"
say "   repo:   ${REPO_URL}"
say "   branch: ${BRANCH}"
say "   dest:   ${DEST}"

if [ -d "${DEST}/.git" ]; then
  ok "existing checkout found — updating"
  git -C "${DEST}" fetch --quiet origin "${BRANCH}" || warn "fetch failed (offline?) — using local copy"
  git -C "${DEST}" checkout --quiet "${BRANCH}" 2>/dev/null || true
  git -C "${DEST}" pull --ff-only --quiet origin "${BRANCH}" 2>/dev/null || warn "could not fast-forward — using local copy"
elif [ -e "${DEST}" ]; then
  # Dir exists but isn't a git repo (e.g. a manual install). Preserve any saved
  # tokens, back the rest up, then clone fresh.
  backup="${DEST}.backup.$$"
  warn "${DEST} exists and is not a git repo — moving it to ${backup}"
  mv "${DEST}" "${backup}"
  git clone --quiet --branch "${BRANCH}" "${REPO_URL}" "${DEST}" || die "git clone failed"
  ok "cloned (your previous copy is at ${backup})"
else
  git clone --quiet --branch "${BRANCH}" "${REPO_URL}" "${DEST}" || die "git clone failed"
  ok "cloned"
fi

# ── install ───────────────────────────────────────────────────────────────────
say ""
say "${B}▸ Running installer${Z}"
[ -f "${DEST}/install.sh" ] || die "install.sh not found in ${DEST}"
chmod +x "${DEST}/install.sh" 2>/dev/null || true
bash "${DEST}/install.sh"

say ""
ok "bootstrap complete"
