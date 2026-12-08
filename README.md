# agent-connector  `v1.2.0`

A [Claude Code](https://claude.com/claude-code) skill (Windows and macOS) that lets Claude hand work to other local AI coding CLIs, so you **save Claude quota** and **finish tasks faster**: Antigravity `agy` (Gemini 4 Hydrogen / Neon), OpenAI Codex and OpenCode. If an agent hits a quota or rate limit, the router falls through to the next one.

![architecture](assets/architecture.png)

Claude stays the orchestrator (plan, decide, verify). Bulk reading, boilerplate, tests and second-opinion reviews go to the helpers.

## Agents

| Order | Agent | Default model | Good for |
|---|---|---|---|
| 1 | `agy` (Antigravity CLI >= 1.4) | `gemini-4-hydrogen-high` (cheap, fast), `gemini-4-neon-high` (strongest) | bulk reading, summaries, review |
| 2 | `codex` | `gpt-6-luna` | code, refactors, tests |
| 3 | `opencode` | `opencode/deepseek-v4.1-flash-free` | cheap drafts |

You need at least one of them installed and logged in. Check what your account can use: `agy models`, `opencode models`. Override defaults with `DELEGATE_AGY_MODEL`, `DELEGATE_CODEX_MODEL`, `DELEGATE_OPENCODE_MODEL`.

## Install

**Windows** (PowerShell 7):
```powershell
winget install Google.AntigravityCLI      # optional, then run `agy` once to log in
git clone https://github.com/kagtgi/agent-connector
pwsh -File agent-connector\install.ps1
```
**macOS / Linux:**
```bash
brew install --cask antigravity-cli       # or: curl -fsSL https://antigravity.google/cli/install.sh | bash
git clone https://github.com/kagtgi/agent-connector
bash agent-connector/install.sh
```
Open a new Claude Code session (desktop or CLI), then check which helpers work:
```
pwsh -File ~/.claude/skills/multi-agent-delegate/scripts/probe.ps1     # Windows
bash ~/.claude/skills/multi-agent-delegate/scripts/probe.sh            # macOS / Linux
```

## Use in Claude Code Desktop

Call it directly:
```
/multi-agent-delegate read the src folder and summarize the architecture
```
or just ask: "use hydrogen to scan the repo", "ask codex to write unit tests", "review this diff with neon, save quota", "run these two jobs in parallel with agy and codex".

Manual run:
```powershell
# Windows
pwsh -File ~/.claude/skills/multi-agent-delegate/scripts/delegate.ps1 -Agent auto -Mode read -Dir "D:\project" -Prompt "Summarize the architecture"
pwsh -File ~/.claude/skills/multi-agent-delegate/scripts/delegate.ps1 -Agent agy -Model gemini-4-neon-high -Prompt "Review this design"
```
```bash
# macOS / Linux
bash ~/.claude/skills/multi-agent-delegate/scripts/delegate.sh -a auto -m read -d ~/project -p "Summarize the architecture"
bash ~/.claude/skills/multi-agent-delegate/scripts/delegate.sh -a agy -M gemini-4-neon-high -p "Review this design"
```

| Mode | agy | codex | opencode |
|---|---|---|---|
| `read` (default) | `--mode plan` | `read-only` | default |
| `write` | `--mode accept-edits` | `workspace-write` | `--auto` |
| `turbo` | `--mode auto` | `--approve-for-me` | `--auto` |

Exit codes: `0` ok, `3` no agent answered, `4` blocked on a permission, `5` helper asked a question.

## Turbo and approvals
"Turbo" is an Antigravity app preset; the CLI equivalent is `--mode auto` (it may be unavailable on some accounts, in which case agy warns and uses its default mode). Helpers run headless and cannot ask questions: when one is blocked (exit code 4) Claude shows you what was blocked and asks before escalating. `--dangerously-skip-permissions` (`-SkipPermissions` / `-S`) is used only when you explicitly ask. Claude never approves its own permission prompts for you.

## The loop
Claude does not delegate once and stop. It runs a loop: delegate -> read -> verify (tests, diff) -> decide (accept, send a short follow-up with what is wrong, ask another agent to review, or take over) until every subtask is done. Follow-ups to agy keep context with `-Resume` / `-R`. Limits: 6 rounds per subtask, about 12 helper calls per request; it stops and asks you when stuck or unclear.

## Progress and questions
Long jobs run in the background; Claude tells you in one line what was delegated and to whom, and relays status when done. Helpers never guess: if information is missing they return a question (exit code 5). Claude answers it from context when it safely can, otherwise it asks you in Claude Code Desktop (an `AskUserQuestion` prompt with the helper's options) and reruns the helper with your answer (`-Answers` / `-A`). Permission blocks are asked the same way.

## Platform notes
- Windows scripts were tested end to end on Windows 11. The macOS/Linux script was tested on Windows under Git Bash (agy, codex, opencode routing, blocked-permission detection) and syntax-checked; it has not been run on a real Mac yet. Issues welcome.
- The old standalone Gemini CLI is rejected by Google. The scripts find the real Antigravity CLI by capability and skip a stale npm shim.
- Diagram source: `assets/src/architecture.py` (needs the paper-visualization skill's `figkit`; the PNG/SVG/PDF are committed).

## Credits
Inspired by [lunati228/CLI-Subagents](https://github.com/lunati228/CLI-Subagents) (`csa`), which adds multi-account pooling if you need it. MIT licensed. See [CHANGELOG](CHANGELOG.md).
