# Changelog

## 1.3.0 - 2026-12-08
- Semantic routing profiles (`-Profile` / `-P`): `fast`, `balanced`, `code`, `deep`, `review`, `claude-agy`, and `free` across 4 separate quota pools (Antigravity Gemini, Antigravity Claude/GPT, OpenAI Codex, and OpenCode free models).
- Clean JSON parsing for `agy` (`--output-format json --disable-slash-commands`) and `opencode` (`--format json`), separating stderr from stdout and fixing false-positive `Error:` failures in OpenCode.
- Safe parallel session resume via `-ConversationId` / `-C <id>` (printed as `conv=<id>` in the response header), plus `-Worktree` / `-W` for isolated Codex writes, `-Effort` / `-E`, `-PromptFile` / `-f`, `-OutFile` / `-O`, `-MaxChars` / `-L` auto-spill, and `-Timeout` / `-T`.
- Quota-saving protocol and skill overhaul: tighter `SKILL.md` (~20% fewer tokens), delegate-before-reading discipline, 4-line brief template, cross-model review workflow, and high-density `path:line`-cited output in `protocol.txt`.
- Parallel `probe.ps1` / `probe.sh` with live `agy usage` quota telemetry and `-Quick` / `--quick` 0-token check.
- Bug fixes: fixed PowerShell `-Agent agy` falling through to `codex`/`opencode`, narrowed `BLOCKED` (exit 4) regex to avoid false positives on code-review prose, fixed Windows UTF-8 pipe encoding and >24k prompt auto-file handoff, suppressed headless Codex desktop notifications (`-c notify=[]`), and wired `-SkipPermissions` for Codex.

## 1.2.0 - 2026-12-08
- Delegation loop: Claude now drives multiple rounds (delegate -> read -> verify -> decide -> follow-up) with shapes (implement-test-fix, draft-review-revise, scan-narrow-deep-dive, fan-out-merge), round limits and stop rules.
- `-Resume` / `-R`: continue the same agy conversation across rounds (verified).

## 1.1.0 - 2026-12-07
- Progress updates: `[progress]` lines (start, finish, duration, fallback) and a rule for Claude to relay one-line status for background and parallel jobs.
- Helper questions: all prompts carry `scripts/protocol.txt`; a helper that needs missing info returns a `<<<QUESTION>>>` block and the router exits with code 5. Claude answers it from context, or asks you with `AskUserQuestion` in Claude Code Desktop when unsure, then reruns with `-Answers` / `-A`. Permission blocks (exit 4) are asked the same way. Max 3 rounds.

## 1.0.0 - 2026-12-07
- Skill `multi-agent-delegate`: delegates to Antigravity `agy` (Gemini 4 Hydrogen/Neon), Codex and OpenCode with automatic fallback on quota/rate-limit/network errors.
- Windows (`delegate.ps1`, `probe.ps1`) and macOS/Linux (`delegate.sh`, `probe.sh`) routers; installers `install.ps1` / `install.sh`.
- Modes `read`, `write`, `turbo`; exit code 4 when a headless agent is blocked on a permission, so Claude asks you instead of escalating.
- Real Antigravity CLI detection by capability (skips the dead npm Gemini CLI shim).
- Architecture diagram drawn with the paper-visualization figkit (`assets/`, source in `assets/src/architecture.py`).
