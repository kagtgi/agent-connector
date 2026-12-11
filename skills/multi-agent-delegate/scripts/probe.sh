#!/usr/bin/env bash
# Parallel availability + quota probe for helper CLIs (macOS/Linux).
# Usage: probe.sh [--quick]
d=$(cd "$(dirname "$0")" && pwd)

find_agy() {
  local c
  for c in "$(command -v agy 2>/dev/null)" "$HOME/.local/bin/agy" /opt/homebrew/bin/agy /usr/local/bin/agy; do
    [ -n "$c" ] && [ -x "$c" ] || continue
    "$c" --help 2>&1 | grep -q -- '--print' && "$c" --help 2>&1 | grep -q -- '--mode' && { echo "$c"; return 0; }
  done
  return 1
}

AGY_EXE=$(find_agy)
echo "=== quota (agy pools + codex windows) ==="
bash "$(dirname "$0")/quota.sh" --no-cache 2>&1 || echo "(unavailable)"

if [ "$1" = "--quick" ]; then
  echo "=== binaries ==="
  echo "agy      : ${AGY_EXE:-MISSING}"
  echo "codex    : $(command -v codex || echo MISSING)"
  echo "opencode : $(command -v opencode || echo MISSING)"
  exit 0
fi

echo "=== live probe (parallel) ==="
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT

probe_one() {
  local idx="$1" label="$2" agent="$3" model="$4" eff="$5"
  local t0=$(date +%s) extra=() out rc
  [ -n "$eff" ] && extra=(-E "$eff")
  out=$("$d/delegate.sh" -a "$agent" -M "$model" "${extra[@]}" -X -T 60 -p 'Reply with exactly: PONG' 2>&1)
  rc=$?
  local secs=$(( $(date +%s) - t0 ))
  if [ $rc -eq 0 ] && printf '%s' "$out" | grep -q '^\[agent='; then
    printf '%-14s : AVAILABLE   (%s, %ss)\n' "$label" "$model" "$secs" > "$tmp_dir/$idx"
  else
    local msg
    msg=$(printf '%s' "$out" | tr '\r\n' ' ' | head -c 180)
    printf '%-14s : UNAVAILABLE (%s, %ss) -> %s\n' "$label" "$model" "$secs" "$msg" > "$tmp_dir/$idx"
  fi
}

CODEX_M=${DELEGATE_CODEX_MODEL:-gpt-6-luna}
OC_M=${DELEGATE_OPENCODE_MODEL:-opencode/deepseek-v4.1-flash-free}

probe_one 1 "agy (gemini)" agy      gemini-4-hydrogen-low "" &
probe_one 2 "agy (claude)" agy      claude-sonnet-5-5-low "" &
probe_one 3 "codex"        codex    "$CODEX_M"            low &
probe_one 4 "opencode"     opencode "$OC_M"               "" &
wait

for i in 1 2 3 4; do cat "$tmp_dir/$i" 2>/dev/null; done
