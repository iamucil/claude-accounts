#!/usr/bin/env zsh
# claude-accounts.zsh — seamless multi-account launcher for Claude Code on macOS.
#
# WHY THIS EXISTS
#   On macOS, Claude Code stores its OAuth token in the shared login Keychain
#   (service "Claude Code-credentials"), NOT inside CLAUDE_CONFIG_DIR. So setting
#   CLAUDE_CONFIG_DIR alone isolates settings/history/projects/agents but NOT the
#   logged-in account — both config dirs would fight over one Keychain slot.
#
#   This engine works around that: each profile keeps its own token as a 0600 file
#   in its config dir. On launch we restore that profile's token into the Keychain;
#   on exit we save the (possibly refreshed) token back. Result: both accounts stay
#   logged in and switching is instant.
#
# Engine file — sourced from ~/.oh-my-zsh/custom/aliases.zsh (managed block).
# Re-generate the wiring any time with:  claude-accounts install
# Docs: ~/.claude-accounts/README.md

# ── config ──────────────────────────────────────────────────────────────────
: ${CLAUDE_ACCOUNTS_HOME:="${HOME}/.claude-accounts"}
_ca_kc_service="Claude Code-credentials"
_ca_creds_basename=".keychain-credentials.json"

# ── keychain helpers ──────────────────────────────────────────────────────────

# Resolve the Keychain account name Claude Code uses (defaults to the login name).
_ca_kc_account() {
  local acct
  acct="$(security find-generic-password -s "$_ca_kc_service" 2>/dev/null \
            | sed -n 's/^[[:space:]]*"acct"<blob>="\(.*\)"$/\1/p' | head -1)"
  print -r -- "${acct:-${USER:-$(whoami)}}"
}

# Read the current token JSON from the Keychain (empty if none).
_ca_kc_read() {
  security find-generic-password -s "$_ca_kc_service" -a "$1" -w 2>/dev/null
}

# Write a token JSON into the Keychain. Delete+add with -A so both `security` and
# Claude.app can read it without a GUI "allow access" prompt on every swap.
_ca_kc_write() {
  local acct="$1" token="$2"
  [[ -z "$token" ]] && return 1
  security delete-generic-password -s "$_ca_kc_service" -a "$acct" >/dev/null 2>&1
  security add-generic-password    -s "$_ca_kc_service" -a "$acct" -w "$token" -A >/dev/null 2>&1
}

# Remove the Keychain entry entirely (forces a fresh /login on next launch).
_ca_kc_clear() {
  security delete-generic-password -s "$_ca_kc_service" -a "$1" >/dev/null 2>&1
}

# ── path helpers ────────────────────────────────────────────────────────────
_ca_dir()   { print -r -- "${HOME}/.claude-${1}"; }
_ca_creds() { print -r -- "$(_ca_dir "$1")/${_ca_creds_basename}"; }

# List known profiles: dirs matching ~/.claude-<name>, excluding the engine home.
_ca_profiles() {
  local d name
  for d in ${HOME}/.claude-*(N/); do
    name="${d:t}"; name="${name#.claude-}"
    [[ "$name" == "accounts" ]] && continue
    print -r -- "$name"
  done
}

# ── main launcher ─────────────────────────────────────────────────────────────
# Usage: claude-acct <profile> [claude args...]
claude-acct() {
  emulate -L zsh

  local profile="${1:-}"
  if [[ -z "$profile" || "$profile" == "-h" || "$profile" == "--help" ]]; then
    print "usage: claude-acct <profile> [claude args...]"
    print "profiles: $(_ca_profiles | paste -sd' ' -)"
    return 2
  fi
  shift

  local dir; dir="$(_ca_dir "$profile")"
  if [[ ! -d "$dir" ]]; then
    print "claude-acct: no config dir for profile '$profile' ($dir)"
    print "create it with:  mkdir -p \"$dir\" && claude-accounts install"
    return 1
  fi

  local creds; creds="$(_ca_creds "$profile")"
  local acct;  acct="$(_ca_kc_account)"

  # 1. Restore this profile's saved token into the shared Keychain.
  if [[ -f "$creds" ]]; then
    _ca_kc_write "$acct" "$(cat "$creds")" \
      || print "claude-acct: warning — could not write Keychain; you may be asked to /login"
  else
    _ca_kc_clear "$acct"
    print "claude-acct: no saved login for '$profile' — Claude will prompt you to /login."
  fi

  # 2. Launch Claude with an isolated config dir. `command` bypasses any alias.
  CLAUDE_CONFIG_DIR="$dir" command claude "$@"
  local rc=$?

  # 3. Persist the (possibly refreshed) token back to this profile.
  local token; token="$(_ca_kc_read "$acct")"
  if [[ -n "$token" ]]; then
    ( umask 077; printf '%s' "$token" > "$creds" )
    chmod 600 "$creds" 2>/dev/null
  fi

  return $rc
}

# ── status / management ───────────────────────────────────────────────────────

# Which profile currently owns the Keychain token (by comparing saved tokens)?
claude-acct-current() {
  emulate -L zsh
  local acct token p creds
  acct="$(_ca_kc_account)"
  token="$(_ca_kc_read "$acct")"
  [[ -z "$token" ]] && { print "none (keychain empty)"; return 0; }
  for p in $(_ca_profiles); do
    creds="$(_ca_creds "$p")"
    [[ -f "$creds" ]] || continue
    if [[ "$(cat "$creds")" == "$token" ]]; then print "$p"; return 0; fi
  done
  print "unknown (active keychain token doesn't match any saved profile)"
}

claude-acct-list() {
  emulate -L zsh
  local p creds current state
  current="$(claude-acct-current 2>/dev/null)"
  print "Claude Code accounts  (config: ~/.claude-<profile>)"
  print "active keychain login: ${current}"
  print ""
  for p in $(_ca_profiles); do
    creds="$(_ca_creds "$p")"
    if [[ -f "$creds" ]]; then state="● logged in"; else state="○ not logged in"; fi
    [[ "$p" == "$current" ]] && state="${state}  (active)"
    printf "  %-12s %s\n" "$p" "$state"
  done
}

# Force a fresh login for a profile on its next launch.
claude-acct-login() {
  emulate -L zsh
  local p="${1:-}"
  [[ -z "$p" ]] && { print "usage: claude-acct-login <profile>"; return 2; }
  rm -f "$(_ca_creds "$p")"
  print "Cleared saved login for '$p'. Launching — log in with the right account…"
  claude-acct "$p"
}

# Drop a profile's saved token (and clear the Keychain if it's the active one).
claude-acct-logout() {
  emulate -L zsh
  local p="${1:-}"
  [[ -z "$p" ]] && { print "usage: claude-acct-logout <profile>"; return 2; }
  local creds; creds="$(_ca_creds "$p")"
  if [[ "$(claude-acct-current 2>/dev/null)" == "$p" ]]; then
    _ca_kc_clear "$(_ca_kc_account)"
  fi
  rm -f "$creds"
  print "Removed saved login for '$p'. Next launch will prompt /login."
}

# ── dispatcher ────────────────────────────────────────────────────────────────
claude-accounts() {
  emulate -L zsh
  local cmd="${1:-help}"
  (( $# > 0 )) && shift
  case "$cmd" in
    install)       command bash "${CLAUDE_ACCOUNTS_HOME}/install.sh" "$@" ;;
    list|ls)       claude-acct-list ;;
    current|which) claude-acct-current ;;
    run)           claude-acct "$@" ;;
    login)         claude-acct-login "$@" ;;
    logout)        claude-acct-logout "$@" ;;
    help|-h|--help)
      cat <<'EOF'
claude-accounts — manage multiple Claude Code logins on macOS

  claude-accounts install          (re)wire aliases, share setup, install completion
  claude-accounts list             show profiles and which one is logged in
  claude-accounts current          print the profile that owns the active token
  claude-accounts run <profile>    launch Claude for <profile>  (= claude-acct)
  claude-accounts login <profile>  force a fresh /login for <profile>
  claude-accounts logout <profile> drop a profile's saved token

aliases (from ~/.oh-my-zsh/custom/aliases.zsh):
  ccp / cc-personal      → personal account
  cce / cc-enterprise    → enterprise account
  cc-which               → active profile
  cc-accounts            → list profiles
EOF
      ;;
    *) print "unknown subcommand: $cmd"; claude-accounts help; return 2 ;;
  esac
}

# ── zsh completion ────────────────────────────────────────────────────────────
if (( $+functions[compdef] )); then
  _claude_acct_profiles() {
    local -a profiles
    profiles=(${(f)"$(_ca_profiles)"})
    _describe -t profiles 'profile' profiles
  }
  compdef _claude_acct_profiles claude-acct claude-acct-login claude-acct-logout

  _claude_accounts_cmd() {
    if (( CURRENT == 2 )); then
      local -a subs
      subs=(install list current run login logout help)
      _describe -t commands 'command' subs
    else
      _claude_acct_profiles
    fi
  }
  compdef _claude_accounts_cmd claude-accounts
fi
