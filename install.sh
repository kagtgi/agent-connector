#!/usr/bin/env bash
# Installs the skill into ~/.claude/skills (macOS / Linux).
set -e
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.claude/skills"
rm -rf "$HOME/.claude/skills/multi-agent-delegate"
cp -R "$here/skills/multi-agent-delegate" "$HOME/.claude/skills/"
chmod +x "$HOME/.claude/skills/multi-agent-delegate/scripts/"*.sh
echo "Installed to ~/.claude/skills/multi-agent-delegate. Open a new Claude Code session, then try: /multi-agent-delegate"
echo "Check helpers: bash ~/.claude/skills/multi-agent-delegate/scripts/probe.sh"
