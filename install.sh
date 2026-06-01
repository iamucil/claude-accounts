#!/usr/bin/env bash
# install.sh — the "patch command" for claude-accounts.
#
# Idempotent. Run it on this machine (or any future one) to:
#   1. ensure the per-account config dirs exist        (~/.claude-personal, ~/.claude-enterprise)
#   2. SHARE your existing ~/.claude setup into them    (symlink agents/skills/plugins/hooks/…, copy settings.json)
#   3. seed the ENTERPRISE profile from your current Keychain login  (so you don't re-login to it)
#   4. patch ~/.oh-my-zsh/custom/aliases.zsh with a managed block that sources the engine + defines aliases
#   5. install zsh completion (loaded via the engine)
#
# Re-running is safe: it never clobbers existing creds, never duplicates the alias
# block, and never overwrites a settings.json you've already customized.
#
# Usage:  bash ~/.claude-accounts/install.sh [--no-seed] [--profiles "a b c"]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENGINE="${SCRIPT_DIR}/claude-accounts.zsh"
ZSH_CUSTOM_DIR="${ZSH_CUSTOM:-${HOME}/.oh-my-zsh/custom}"
ALIASES="${ZSH_CUSTOM_DIR}/aliases.zsh"
SRC_DEFAULT="${HOME}/.claude"                 # existing rich setup to share from
KC_SERVICE="Claude Code-credentials"
CREDS_BASENAME=".keychain-credentials.json"
BEGIN_MARK="# >>> claude-accounts >>>"
END_MARK="# <<< claude-accounts <<<"

# Dirs from ~/.claude that Claude Code loads relative to CLAUDE_CONFIG_DIR and that
# benefit from being shared across accounts (your tooling, not your data).
SHARE_DIRS=(agents commands skills plugins output-styles hooks rules themes get-shit-done carstensz-shit)

# Defaults — override with --profiles "personal enterprise foo"
PROFILES=(personal enterprise)
SEED_PROFILE="enterprise"   # which profile to seed from the current Keychain login
DO_SEED=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-seed)  DO_SEED=0; shift ;;
    --profiles) IFS=' ' read -r -a PROFILES <<< "$2"; shift 2 ;;
    -h|--help)  grep '^#' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

c_bold=$'\033[1m'; c_dim=$'\033[2m'; c_grn=$'\033[32m'; c_yel=$'\033[33m'; c_rst=$'\033[0m'
section() { printf '\n%s▸ %s%s\n' "$c_bold" "$*" "$c_rst"; }
log()     { printf '   %s\n' "$*"; }
ok()      { printf '   %s✓%s %s\n' "$c_grn" "$c_rst" "$*"; }
warn()    { printf '   %s!%s %s\n' "$c_yel" "$c_rst" "$*"; }

[[ -f "$ENGINE" ]] || { echo "engine not found: $ENGINE" >&2; exit 1; }

# ── 1 + 2. create dirs and share the existing setup ───────────────────────────
share_profile() {
  local dir="$1" sub
  mkdir -p "$dir"
  for sub in "${SHARE_DIRS[@]}"; do
    if [[ -e "${SRC_DEFAULT}/${sub}" && ! -e "${dir}/${sub}" && ! -L "${dir}/${sub}" ]]; then
      ln -s "${SRC_DEFAULT}/${sub}" "${dir}/${sub}"
      log "linked ${sub}/"
    fi
  done
  local f
  for f in settings.json settings.local.json CLAUDE.md; do
    if [[ -f "${SRC_DEFAULT}/${f}" && ! -e "${dir}/${f}" ]]; then
      cp "${SRC_DEFAULT}/${f}" "${dir}/${f}"
      log "copied ${f}"
    fi
  done
}

section "Config dirs + shared setup"
for p in "${PROFILES[@]}"; do
  log "${c_bold}${p}${c_rst}  →  ${HOME}/.claude-${p}"
  share_profile "${HOME}/.claude-${p}"
done
ok "profile dirs ready (agents/skills/plugins/hooks symlinked, settings copied)"

# ── 3. seed the enterprise profile from the current Keychain login ─────────────
kc_account() {
  local a
  a="$(security find-generic-password -s "$KC_SERVICE" 2>/dev/null \
        | sed -n 's/^[[:space:]]*"acct"<blob>="\(.*\)"$/\1/p' | head -1)"
  printf '%s' "${a:-$(whoami)}"
}

seed_profile() {
  local dir="${HOME}/.claude-${1}" creds
  creds="${dir}/${CREDS_BASENAME}"
  if [[ -f "$creds" ]]; then warn "creds already saved for '$1' — leaving untouched"; return 0; fi
  local acct token
  acct="$(kc_account)"
  token="$(security find-generic-password -s "$KC_SERVICE" -a "$acct" -w 2>/dev/null || true)"
  if [[ -z "$token" ]]; then
    warn "Keychain empty — '$1' will prompt /login on first launch"
    return 0
  fi
  ( umask 077; printf '%s' "$token" > "$creds" )
  chmod 600 "$creds"
  # Normalize the Keychain ACL to -A so future swaps don't trigger GUI prompts.
  security delete-generic-password -s "$KC_SERVICE" -a "$acct" >/dev/null 2>&1 || true
  security add-generic-password    -s "$KC_SERVICE" -a "$acct" -w "$token" -A >/dev/null 2>&1 || true
  ok "seeded '$1' from current Keychain login (account: ${acct})"
  warn "if your current 'claude' login is actually the personal account, run:"
  warn "    claude-acct-logout ${1}   then   cce   (and log in as enterprise)"
}

section "Seed credentials"
if [[ "$DO_SEED" -eq 1 ]]; then
  seed_profile "$SEED_PROFILE"
else
  log "skipped (--no-seed)"
fi

# ── 4. patch aliases.zsh (idempotent managed block) ────────────────────────────
section "Wire ~/.oh-my-zsh/custom/aliases.zsh"
mkdir -p "$ZSH_CUSTOM_DIR"
touch "$ALIASES"

tmp="$(mktemp)"
# Drop any previous managed block (between markers, inclusive).
awk -v b="$BEGIN_MARK" -v e="$END_MARK" '
  $0==b {skip=1}
  skip==0 {print}
  $0==e {skip=0; next}
' "$ALIASES" > "$tmp"
# Trim trailing blank lines so re-runs don't accumulate whitespace.
awk 'NF{p=NR} {a[NR]=$0} END{for(i=1;i<=p;i++) print a[i]}' "$tmp" > "${tmp}.trim" && mv "${tmp}.trim" "$tmp"

{
  printf '\n%s\n' "$BEGIN_MARK"
  printf '# Managed by claude-accounts (install.sh) — re-run to regenerate; do not edit by hand.\n'
  printf '# Engine: %s\n' "$ENGINE"
  printf '[[ -f "%s" ]] && source "%s"\n' "$ENGINE" "$ENGINE"
  printf "alias ccp='claude-acct personal'        # Claude Code — personal (pro) account\n"
  printf "alias cce='claude-acct enterprise'      # Claude Code — enterprise (team) account\n"
  printf "alias cc-personal='claude-acct personal'\n"
  printf "alias cc-enterprise='claude-acct enterprise'\n"
  printf "alias cc-which='claude-acct-current'    # which account owns the active token\n"
  printf "alias cc-accounts='claude-acct-list'    # list profiles + login status\n"
  printf '%s\n' "$END_MARK"
} >> "$tmp"

mv "$tmp" "$ALIASES"
ok "patched ${ALIASES}"

# ── 5. done ────────────────────────────────────────────────────────────────────
section "Done"
cat <<EOF
   Reload your shell to pick up the aliases:

       ${c_bold}source "${ALIASES}"${c_rst}     ${c_dim}# or open a new terminal${c_rst}

   Then:
       ${c_bold}cce${c_rst}            launch Claude on the enterprise account
       ${c_bold}ccp${c_rst}            launch Claude on the personal account (first run → /login as ecko.ucil@gmail.com)
       ${c_bold}cc-accounts${c_rst}    show login status of each profile
       ${c_bold}cc-which${c_rst}       which account currently owns the Keychain token

   Your plain ${c_bold}claude${c_rst} command is unchanged (still uses ~/.claude + the Keychain).
EOF
