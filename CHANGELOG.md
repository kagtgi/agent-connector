# Changelog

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
