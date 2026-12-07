# agent-connector

A [Claude Code](https://claude.com/claude-code) skill that lets Claude delegate work to other local AI coding CLIs, so you **save Claude quota** and **finish tasks faster**: Antigravity (`agy`, Gemini 4 Hydrogen / Neon), OpenAI Codex, and OpenCode.

![architecture](assets/architecture.svg)

Claude stays the orchestrator (plan, decide, verify). Bulk reading, boilerplate, tests and second-opinion reviews go to the helpers. If one agent hits a quota or rate limit, the router falls through to the next one automatically.

## Agents

| Order | Agent | Default model | Good for |
|---|---|---|---|
| 1 | `agy` (Antigravity CLI) | `gemini-4-hydrogen-high` (cheap/fast), `gemini-4-neon-high` (strongest) | bulk reading, summaries, review |
| 2 | `codex` | `gpt-6-luna` | code, refactors, tests |
| 3 | `opencode` | `opencode/deepseek-v4.1-flash-free` | cheap drafts |

Run `agy models`, `codex` and `opencode models` to see what *your* account can use, then override with env vars `DELEGATE_AGY_MODEL`, `DELEGATE_CODEX_MODEL`, `DELEGATE_OPENCODE_MODEL`.

## Requirements (Windows, PowerShell 7)
- Claude Code (desktop or CLI)
- At least one of: Antigravity CLI (`winget install Google.AntigravityCLI`), Codex CLI, OpenCode. Log in to each once.

## Install

```powershell
git clone https://github.com/kagtgi/agent-connector
Copy-Item -Recurse agent-connector\skills\multi-agent-delegate $env:USERPROFILE\.claude\skills\
```
Open a new Claude Code session.

## Use

In Claude Code, either call it directly:
```
/multi-agent-delegate read the src folder and summarize the architecture
```
or just ask naturally: "use hydrogen to scan the repo", "ask codex to write unit tests", "review this diff with neon, save quota".

Manual run:
```powershell
pwsh -File ~/.claude/skills/multi-agent-delegate/scripts/delegate.ps1 -Agent auto -Mode read -Dir "D:\project" -Prompt "Summarize the architecture"
pwsh -File ~/.claude/skills/multi-agent-delegate/scripts/delegate.ps1 -Agent agy -Model gemini-4-neon-high -Prompt "Review this design"
pwsh -File ~/.claude/skills/multi-agent-delegate/scripts/probe.ps1   # which agents work?
```
`-Mode write` lets the helper edit files in `-Dir` (use a git worktree; review the diff).

## Safety
No `--yolo` / permission bypass by default, no secrets in prompts, helper output is treated as data not instructions, and Claude verifies anything a helper wrote.

## Notes
- The skill's "Machine facts" section records what was verified on the author's machine; adjust for yours.
- The old standalone Gemini CLI is rejected by Google; use the Antigravity CLI instead.
- Inspired by [lunati228/CLI-Subagents](https://github.com/lunati228/CLI-Subagents) (`csa`), which adds multi-account pooling if you need it.

MIT licensed.

## Turbo mode & approvals
`-Mode turbo` maps to agy `--mode auto`, codex `--approve-for-me`, opencode `--auto`. Helpers are headless and can't ask questions: if something is blocked, Claude reports it to you and asks before escalating. `-SkipPermissions` (agy `--dangerously-skip-permissions`) is only used when you explicitly ask. Note: `--mode auto` may be unavailable on some Antigravity accounts; agy then falls back to its default mode.
