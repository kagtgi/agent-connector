#!/usr/bin/env bash
# agent-connector router for macOS / Linux (Windows: use delegate.ps1).
# Usage: delegate.sh [-a auto|agy|codex|opencode] [-m read|write|turbo] [-d DIR] [-M MODEL] [-S] -p "PROMPT"
#   -S  adds --dangerously-skip-permissions to agy. ONLY when the user explicitly asked for it.
# Exit: 0 ok | 3 no agent answered | 4 blocked on a permission | 5 helper asked a QUESTION (answer it, rerun with -A "answers").
set +u  # macOS bash 3.2: empty arrays break under set -u
AGENT=auto MODE=read DIR=$PWD MODEL="" SKIP=0 PROMPT=""
ANSWERS="" RESUME=0
while getopts "a:m:d:M:p:A:SR" o; do
  case $o in a) AGENT=$OPTARG;; m) MODE=$OPTARG;; d) DIR=$OPTARG;; M) MODEL=$OPTARG;; p) PROMPT=$OPTARG;; A) ANSWERS=$OPTARG;; S) SKIP=1;; R) RESUME=1;; *) exit 2;; esac
done
[ -n "$PROMPT" ] || { echo "missing -p PROMPT" >&2; exit 2; }
case $MODE in read|write|turbo) ;; *) echo "bad mode" >&2; exit 2;; esac

AGY_MODEL=${DELEGATE_AGY_MODEL:-gemini-4-hydrogen-high}
CODEX_MODEL=${DELEGATE_CODEX_MODEL:-gpt-6-luna}
OPENCODE_MODEL=${DELEGATE_OPENCODE_MODEL:-opencode/deepseek-v4.1-flash-free}
QUOTA_RX='quota|rate.?limit|429|resource.?exhausted|usage limit|too many requests|not logged in|unauthorized|login required|credit|at capacity|ECONNRESET'
PROTO=$(cat "$(dirname "$0")/protocol.txt")
PROMPT="$PROTO"$'\n'"$PROMPT"
[ -n "$ANSWERS" ] && PROMPT="$PROMPT"$'\n\nClarifications (authoritative answers to your earlier questions):\n'"$ANSWERS"
say() { echo "[progress] $*" >&2; }

# Find the REAL Antigravity CLI (>=1.4). The old npm "agy" shim just wraps the dead Gemini CLI.
find_agy() {
  local c
  for c in "$(command -v agy 2>/dev/null)" "$HOME/.local/bin/agy" /opt/homebrew/bin/agy /usr/local/bin/agy "$LOCALAPPDATA"/Microsoft/WinGet/Packages/Google.AntigravityCLI*/agy.exe; do
    [ -n "$c" ] && [ -x "$c" ] || continue
    "$c" --help 2>&1 | grep -q -- '--print' && "$c" --help 2>&1 | grep -q -- '--mode' && { echo "$c"; return 0; }
  done
  return 1
}

run_agy() {
  local exe m=${MODEL:-$AGY_MODEL} mode
  exe=$(find_agy) || { echo "[agy] real Antigravity CLI not installed (curl -fsSL https://antigravity.google/cli/install.sh | bash, or brew install --cask antigravity-cli)" >&2; return 127; }
  case $MODE in write) mode=accept-edits;; turbo) mode=auto;; *) mode=plan;; esac
  local args=(--model "$m" --mode "$mode" --print-timeout 600s)
  [ "$SKIP" = 1 ] && args+=(--dangerously-skip-permissions)
  [ "$RESUME" = 1 ] && args+=(--continue)
  ( cd "$DIR" && "$exe" "${args[@]}" -p "$PROMPT" ) 2>&1
}
run_codex() {
  command -v codex >/dev/null || return 127
  local m=${MODEL:-$CODEX_MODEL} out sb=workspace-write extra=() tmp
  [ "$MODE" = read ] && sb=read-only
  [ "$MODE" = turbo ] && extra=(--approve-for-me)
  tmp=$(mktemp)
  printf '%s' "$PROMPT" | codex exec -m "$m" -s "$sb" -C "$DIR" --skip-git-repo-check --ephemeral -o "$tmp" "${extra[@]}" - >"$tmp.log" 2>&1
  local rc=$?
  if [ $rc -eq 0 ] && [ -s "$tmp" ]; then cat "$tmp"; rm -f "$tmp" "$tmp.log"; return 0; fi
  cat "$tmp.log"; rm -f "$tmp" "$tmp.log"; return 1
}
run_opencode() {
  command -v opencode >/dev/null || return 127
  local m=${MODEL:-$OPENCODE_MODEL} out
  local args=(run --standalone -m "$m")
  [ "$MODE" != read ] && args+=(--auto)
  out=$(cd "$DIR" && printf '%s' "$PROMPT" | opencode "${args[@]}" 2>&1)
  if [ -n "$out" ] && ! printf '%s' "$out" | grep -q 'Error:'; then printf '%s\n' "$out"; return 0; fi
  printf '%s\n' "$out"; return 1
}

case $AGENT in auto) ORDER="agy codex opencode";; agy|codex|opencode) ORDER=$AGENT;; *) echo "bad agent" >&2; exit 2;; esac
for ag in $ORDER; do
  say "$ag started (mode=$MODE)"; t0=$(date +%s)
  out=$(run_$ag); rc=$?
  say "$ag finished in $(( $(date +%s) - t0 ))s (exit $rc)"
  if printf '%s' "$out" | grep -q '<<<QUESTION>>>'; then
    echo "[agent=$ag] QUESTION: the helper needs an answer. Answer it from context or ask the user, then rerun with -A." >&2
    printf '%s\n' "$out" | sed -n '/<<<QUESTION>>>/,/<<<END>>>/p'; exit 5
  fi
  if [ $rc -eq 0 ] && printf '%s' "$out" | grep -Eqi 'auto-denied|cannot prompt for|requires? (the )?.*permission'; then
    echo "[agent=$ag] BLOCKED: needs approval. Show the user and ask before escalating (never add -S yourself)." >&2
    printf '%s\n' "$out"; exit 4
  fi
  if [ $rc -eq 0 ]; then echo "[agent=$ag]"; printf '%s\n' "$out"; exit 0; fi
  if [ $rc -eq 127 ]; then echo "[$ag] not installed" >&2
  elif printf '%s' "$out" | grep -Eqi "$QUOTA_RX"; then echo "[$ag] quota/auth/network problem, trying next" >&2
  else echo "[$ag] failed: $(printf '%s' "$out" | tail -c 400)" >&2; fi
done
exit 3
