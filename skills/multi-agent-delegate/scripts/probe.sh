#!/usr/bin/env bash
# Real availability check for each helper (macOS/Linux).
d=$(cd "$(dirname "$0")" && pwd)
for a in agy codex opencode; do
  if out=$("$d/delegate.sh" -a "$a" -p 'Reply with exactly: PONG' 2>&1) && printf '%s' "$out" | grep -q '^\[agent='; then echo "$a : AVAILABLE"
  else echo "$a : UNAVAILABLE -> $(printf '%s' "$out" | head -c 200)"; fi
done
command -v csa >/dev/null && echo "csa installed" || echo "csa not installed (optional)"
