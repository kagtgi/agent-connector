#!/usr/bin/env bash
# Installs the skill and the 3 Claude subagents (macOS / Linux).
set -e
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.claude/skills" "$HOME/.claude/agents"
rm -rf "$HOME/.claude/skills/multi-agent-delegate"
cp -R "$here/skills/multi-agent-delegate" "$HOME/.claude/skills/"
chmod +x "$HOME/.claude/skills/multi-agent-delegate/scripts/"*.sh
for f in "$here"/agents/*.md; do
  t="$HOME/.claude/agents/$(basename "$f")"
  if [ -e "$t" ]; then echo "Kept existing agent: $t"; else cp "$f" "$t"; echo "Installed agent: $t"; fi
done
echo "Installed to ~/.claude/skills/multi-agent-delegate. Open a new Claude Code session, then try: /multi-agent-delegate"
echo "Check helpers: bash ~/.claude/skills/multi-agent-delegate/scripts/probe.sh"
