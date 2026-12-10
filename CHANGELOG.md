# Changelog

## 2.0.0 - 2026-12-10
Unified orchestration: category routing across paid and free pools, one git worktree per writer, Claude subagents, and OpenCode agents.
- **Worktree isolation (Orca-style):** `scripts/wt.ps1` / `wt.sh` (`new | list | diff | remove`) give each writer its own worktree (`agent/<cli>/<task>`, path `<repo>.wt/<cli>-<task>`). New `-Isolate <slug>` (`-I` in bash) runs ANY agent inside such a worktree and adds `wt=<path>` to the response header. Replaces the codex-only `-Worktree` flag (kept for compatibility).
- **Category routing (oh-my-openagent-style):** `references/routing.md` maps explore / quick / build / code-heavy / deep / review / writing to paid pool (Claude Code, Codex, agy) or free pool (OpenCode), with concurrency caps, escalation rules, "workers cannot re-delegate", and writer != reviewer family.
- **Claude Code subagents:** `agents/scout.md` (Haiku, read-only), `agents/builder.md` (Sonnet, `isolation: worktree`), `agents/critic.md` (Sonnet, read-only). Installers copy them to `~/.claude/agents/` without overwriting existing files.
- **OpenCode agents:** `-OcAgent <name>` (`-G` in bash) runs a named OpenCode agent; `references/opencode-agents.jsonc` is a ready-to-merge template (`explore`, `quick`, `deep`) in V1 syntax. Not applied automatically.
- **Isolation rules:** `references/isolation.md` (ownership of paths, task ledger, lifecycle new -> dispatch -> diff -> review -> merge -> remove, manual continuation rule).
- Safety note: OpenCode is always run as `opencode run --standalone` (private server) so a V2 CLI does not touch a V1 Desktop's background service.
- README architecture figure redrawn for v2 (`assets/`, source `assets/src/architecture.py`).
- Tested: `wt.ps1` and `wt.sh` (new/diff/list/remove, bad-slug and dirty-tree refusals), `-Isolate` / `-I` path with an unavailable agent (exit 3), `delegate.sh` syntax (`bash -n`). Not exercised live in this release: `-OcAgent`, subagent files, and real paid-agent runs with `-Isolate`.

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
