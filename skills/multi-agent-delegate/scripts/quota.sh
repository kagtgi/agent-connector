#!/usr/bin/env bash
# Live quota for agy and codex. Usage: quota.sh [--json] [--check agy:gemini-4-hydrogen-high] [--no-cache]
here=$(cd "$(dirname "$0")" && pwd)
if ! command -v node >/dev/null 2>&1; then
  echo 'node not found: exact quota needs Node.js. Falling back to `agy usage` (rounded) only.'
  command -v agy >/dev/null 2>&1 && agy usage || echo 'agy: not found'
  echo 'codex: unknown without node (run /status inside codex).'
  exit 12
fi
exec node "$here/quota.mjs" "$@"
