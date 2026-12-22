#!/usr/bin/env bash
set -euo pipefail
# codex-preflight.sh — one-shot ENVIRONMENT-INTEGRITY check for the codex advisor provider
# (Sol / Terra / Luna). Run once per session before spending a real consult.
#
# Implements the Fable amendments, READ-ONLY:
#   A3  resolve a deliberate codex binary (CODEX_BIN env → PATH → warn on the ~/.codex cache
#       copy → FAIL if none). Reports `codex --version` (a LOCAL call — no model, no sub spend).
#   A4  compare the version to the registry's [providers.codex] version_pin; mismatch → FAIL.
#   A5  warn unless the ChatGPT training opt-out has been attested (a one-time human action).
#   A7  warn if an API key still sits in ~/.codex/auth.json (sub-only is then a *preference*,
#       not forced); FAIL if the ChatGPT sub tokens are absent (not logged in).
#
# NEVER runs a model consult and NEVER mutates auth.json / config.toml. Exit 0 = OK to
# consult; exit 1 = FAIL (do not consult). WARN lines are advisory and do not fail.

LIB="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/advisors-lib.sh"
# shellcheck source=plugins/advisors/scripts/advisors-lib.sh disable=SC1091
. "$LIB"

FAIL=0
WARN=0
say()  { printf '%s\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m⚠\033[0m %s\n' "$*"; WARN=$((WARN + 1)); }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$*"; FAIL=$((FAIL + 1)); }
# First semver-shaped token (MAJOR.MINOR[.PATCH][-pre|+build]) in a string; empty if none.
# The pin is compared on this EXACT token — never a substring (a pin of "0.14" must not
# pass codex 0.144.1), and an unreadable version never passes.
semver_token() {
  printf '%s\n' "$1" | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?([-+][0-9A-Za-z.+-]*)?' | head -1 || true
}

CODEX_HOME_DIR="${CODEX_HOME:-$HOME/.codex}"
AUTH_JSON="$CODEX_HOME_DIR/auth.json"
CACHE_BIN="$CODEX_HOME_DIR/.sandbox-bin/codex.exe"

say "codex preflight (advisor provider)"
say "──────────────────────────────────"

# ── A3: resolve the codex binary ─────────────────────────────────────────────────────────
CODEX=""
if [[ -n "${CODEX_BIN:-}" ]]; then
  if [[ -x "$CODEX_BIN" ]] || command -v "$CODEX_BIN" >/dev/null 2>&1; then
    CODEX="$CODEX_BIN"; ok "A3 binary: CODEX_BIN → $CODEX"
  else
    bad "A3 binary: CODEX_BIN set but not executable: $CODEX_BIN"
  fi
elif command -v codex >/dev/null 2>&1; then
  CODEX="$(command -v codex)"; ok "A3 binary: codex on PATH → $CODEX"
elif [[ -x "$CACHE_BIN" ]]; then
  CODEX="$CACHE_BIN"
  warn "A3 binary: only the ~/.codex cache copy found ($CACHE_BIN). This is a SMELL — likely a"
  warn "   helper/cache artifact, not a deliberate install, and a codex housekeeping pass may"
  warn "   delete it. Do a real install (npm/winget) and set CODEX_BIN to the resolved path."
else
  bad "A3 binary: no codex found (CODEX_BIN unset, not on PATH, no cache copy). Install codex + set CODEX_BIN."
fi

# ── A4: version + pin (LOCAL --version call only) ────────────────────────────────────────
VERSION=""
if [[ -n "$CODEX" ]]; then
  if VERSION="$("$CODEX" --version 2>/dev/null | head -1 | tr -d '\r')" && [[ -n "$VERSION" ]]; then
    ok "A4 version: $VERSION"
  else
    VERSION=""
    bad "A4 version: '$CODEX --version' failed — binary present but not runnable."
  fi
  MIN="$(semver_token "$(registry_get providers.codex min_version || true)")"
  VER_NOW="$(semver_token "$VERSION")"
  if [[ -n "$MIN" && -n "$VER_NOW" ]] \
     && [[ "$(printf '%s\n%s\n' "$MIN" "$VER_NOW" | sort -V | head -n 1)" != "$MIN" ]]; then
    bad "A4 version: codex $VER_NOW is older than $MIN, which the pinned models need. Run: codex update"
  fi
  # The registry belongs to the user, so an old model id is reported, never rewritten.
  for a in sol terra luna; do
    m="$(registry_get "advisors.$a" model || true)"
    case "$m" in gpt-5*) warn "models: $a is still set to $m, a legacy model. Current ids are in the plugin's advisors.template.toml; edit $(advisors_registry_path)." ;; esac
  done
  PIN="$(registry_get providers.codex version_pin || true)"
  if [[ -z "$PIN" ]]; then
    warn "A4 pin: [providers.codex] version_pin is BLANK. Record '$VERSION' in $(advisors_registry_path)"
    warn "   once you have proven a consult, so the verifier can fail-closed on future drift."
  elif [[ -z "$VERSION" ]]; then
    bad "A4 pin: no codex version could be read, so the pin '$PIN' cannot be checked."
  else
    VER_TOK="$(semver_token "$VERSION")"
    PIN_TOK="$(semver_token "$PIN")"
    if [[ -z "$PIN_TOK" ]]; then
      bad "A4 pin: version_pin '$PIN' holds no MAJOR.MINOR[.PATCH] version — fix it in $(advisors_registry_path)."
    elif [[ "$VER_TOK" != "$PIN_TOK" ]]; then
      bad "A4 pin: version '$VERSION' (${VER_TOK:-unparseable}) != pinned '$PIN_TOK' — codex drifted. Re-run the smoke test + re-pin before trusting a consult."
    else
      ok "A4 pin: matches version_pin ($PIN_TOK)"
    fi
  fi
fi

# ── Hard-kill wrapper for codex-run.sh (GNU timeout, or gtimeout on Homebrew macOS) ──────
if command -v timeout >/dev/null 2>&1 || command -v gtimeout >/dev/null 2>&1; then
  ok "timeout: $(command -v timeout 2>/dev/null || command -v gtimeout)"
else
  warn "timeout: neither 'timeout' nor 'gtimeout' on PATH — advisory consults (codex-run.sh) will"
  warn "   refuse to run unbounded. macOS: brew install coreutils. (Image generation is unaffected.)"
fi

# ── Windows sandbox (native Windows only) ────────────────────────────────────────────────
# codex blocks every shell command ("blocked by policy") until windows.sandbox is set. The
# advisor + image runners pass it per-invocation; direct / doer codex use needs it in config.
case "$(uname -s 2>/dev/null || true)" in
  MINGW*|MSYS*|CYGWIN*)
    if awk '/^[[:space:]]*\[/{sec=$0} sec ~ /^[[:space:]]*\[windows\]/ && /^[[:space:]]*sandbox[[:space:]]*=/{f=1} /^[[:space:]]*windows\.sandbox[[:space:]]*=/{f=1} END{exit !f}' "$CODEX_HOME_DIR/config.toml" 2>/dev/null; then
      ok "windows sandbox: set in $CODEX_HOME_DIR/config.toml"
    else
      warn "windows sandbox: not set in $CODEX_HOME_DIR/config.toml — native-Windows codex blocks every"
      warn "   shell command until it is. The advisors/image runners pass -c windows.sandbox=\"unelevated\""
      warn "   per run; for direct codex use add:  [windows]  sandbox = \"unelevated\""
    fi ;;
esac

# ── A7: auth is the ChatGPT sub, not the API key ─────────────────────────────────────────
if [[ -f "$AUTH_JSON" ]]; then
  if grep -Eq '"(access_token|id_token|refresh_token|account_id)"[[:space:]]*:[[:space:]]*"[^"]' "$AUTH_JSON"; then
    ok "A7 auth: ChatGPT sub tokens present (OAuth)."
  else
    bad "A7 auth: no ChatGPT sub tokens in auth.json — not logged in. Run 'codex login' (ChatGPT), do NOT use an API key."
  fi
  if grep -Eq '"OPENAI_API_KEY"[[:space:]]*:[[:space:]]*"[^"]' "$AUTH_JSON"; then
    warn "A7 auth: an OPENAI_API_KEY is STILL in auth.json → sub-only is a preference, not forced. If codex's"
    warn "   OAuth refresh fails mid-run it can silently bill the API. Strip the key (owner action) for a hard guarantee."
  else
    ok "A7 auth: no API key in auth.json — sub is the only representable auth (forced)."
  fi
else
  bad "A7 auth: no auth.json at $AUTH_JSON — codex is not authenticated. Run 'codex login'."
fi

# ── A5: ChatGPT training opt-out attestation (one-time human action) ─────────────────────
OPTOUT_MARK="$(advisors_optout_marker)"
if [[ -f "$OPTOUT_MARK" ]]; then
  ok "A5 data-governance: training opt-out attested ($(basename "$OPTOUT_MARK"))."
else
  PROJ_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
  warn "A5 data-governance: a consumer ChatGPT sub may TRAIN on your traffic, and consults stage repo"
  warn "   internals. Verify the account's data-controls opt-out at chatgpt.com, then attest once:"
  warn "   mkdir -p '$PROJ_ROOT/.claude' && touch '$PROJ_ROOT/.claude/.codex-training-optout-confirmed' (this repo)"
  warn "   or: mkdir -p ~/.claude && touch ~/.claude/.codex-training-optout-confirmed (all repos)"
fi

say "──────────────────────────────────"
if [[ "$FAIL" -gt 0 ]]; then
  say "codex preflight: FAIL ($FAIL blocking, $WARN warning) — do NOT run a consult until resolved."
  exit 1
fi
if [[ "$WARN" -gt 0 ]]; then
  say "codex preflight: OK with $WARN warning(s) — consults can run, but address the warnings."
else
  say "codex preflight: OK — environment integrity verified."
fi
exit 0
