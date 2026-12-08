# agent-connector  `v1.3.0`

A [Claude Code](https://claude.com/claude-code) skill (Windows and macOS/Linux) that lets Claude hand heavy, parallel, or token-intensive work to other local AI coding CLIs, so you **save 60–80% Claude quota** while **keeping output quality high**: Antigravity `agy` (Gemini 4 Hydrogen / Carbon / Neon + Antigravity's separate Claude pool), OpenAI Codex, and OpenCode. If an agent hits a quota or rate limit, the router falls through to the next one.

![architecture](assets/architecture.png)

Claude stays the orchestrator (plan, decide, integrate, verify). Bulk reading, repo mapping, boilerplate, tests, multi-file refactors, and independent cross-model reviews go to the helpers.

## Routing profiles & agents

| Profile (`-Profile` / `-P`) | Primary -> Fallback Chain | Best for |
|---|---|---|
| `fast` | `agy` (`gemini-4-hydrogen-high`) -> `opencode` -> `codex` (low) | Repo mapping, bulk file/log reading, summaries, boilerplate |
| `balanced` | `agy` (`gemini-4-carbon-high`) -> `hydrogen` -> `codex` (med) | Medium code analysis, docs, localized edits |
| `code` | `codex` (`gpt-6-luna`, high) -> `agy` (`claude-sonnet-5-5-high`) -> `neon` | Multi-file implementation, refactors, test suites |
| `deep` | `agy` (`gemini-4-neon-high`) -> `agy` (`claude-opus-5-5-high`) -> `codex` | Hard bugs, architecture trade-offs, security audits |
| `review` | `agy` (`gemini-4-neon-high`) -> `codex` (high) -> `agy` (`claude-opus-5-5-high`) | Independent cross-model code review (Writer != Reviewer) |
| `claude-agy` | `agy` (`claude-sonnet-5-5-high`) -> `agy` (`claude-opus-5-5-high`) -> `neon` | Claude-grade tasks on Antigravity's separate Claude pool |
| `free` | `opencode` (`deepseek-v4.1-flash-free`) -> `agy` (`hydrogen-low`) | Zero-cost drafts when paid pools are tight |

You need at least one CLI installed and logged in. Check what your account can use: `agy models`, `agy usage`, `opencode models`. Override defaults with `DELEGATE_AGY_MODEL`, `DELEGATE_CODEX_MODEL`, `DELEGATE_OPENCODE_MODEL`.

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
Open a new Claude Code session (desktop or CLI), then check live helper availability and quota pools in parallel:
```powershell
pwsh -NoProfile -File ~/.claude/skills/multi-agent-delegate/scripts/probe.ps1          # Windows (add -Quick for 0-token check)
bash ~/.claude/skills/multi-agent-delegate/scripts/probe.sh                            # macOS / Linux (add --quick for 0-token check)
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
pwsh -NoProfile -File ~/.claude/skills/multi-agent-delegate/scripts/delegate.ps1 -Profile fast -Mode read -Dir "D:\project" -Prompt "Map the architecture with path:line citations"
pwsh -NoProfile -File ~/.claude/skills/multi-agent-delegate/scripts/delegate.ps1 -Profile review -Mode read -Dir "D:\project" -Prompt "Audit the uncommitted git diff for bugs"
pwsh -NoProfile -File ~/.claude/skills/multi-agent-delegate/scripts/delegate.ps1 -Profile code -Mode write -Worktree -Dir "D:\project" -Prompt "Add unit tests for auth.py and run pytest"
```
```bash
# macOS / Linux
bash ~/.claude/skills/multi-agent-delegate/scripts/delegate.sh -P fast -m read -d ~/project -p "Map the architecture with path:line citations"
bash ~/.claude/skills/multi-agent-delegate/scripts/delegate.sh -P review -m read -d ~/project -p "Audit the uncommitted git diff for bugs"
bash ~/.claude/skills/multi-agent-delegate/scripts/delegate.sh -P code -m write -W -d ~/project -p "Add unit tests for auth.py and run pytest"
```

| Mode | agy | codex | opencode |
|---|---|---|---|
| `read` (default) | `--mode plan` | `read-only` | default |
| `write` | `--mode accept-edits` | `workspace-write` | `--auto` |
| `turbo` | `--mode auto` | `--approve-for-me` | `--auto` |

Useful flags: `-ConversationId` / `-C <id>` (resume a specific `conv=<id>` safely during parallel runs), `-PromptFile` / `-f`, `-OutFile` / `-O` (save long output to disk and return a compact preview), `-MaxChars` / `-L` (auto-spill cap, default `16000`), `-Effort` / `-E` (`low|medium|high|xhigh`), `-Worktree` / `-W` (Codex isolated Git worktree), `-Timeout` / `-T`.

Exit codes: `0` ok, `2` bad args, `3` no agent answered, `4` blocked on a permission, `5` helper asked a question.

## Turbo and approvals
"Turbo" is an Antigravity app preset; the CLI equivalent is `--mode auto` (it may be unavailable on some accounts, in which case agy warns and uses its default mode). Helpers run headless and cannot ask questions: when one is blocked (exit code 4) Claude shows you what was blocked and asks before escalating. `--dangerously-skip-permissions` / `--dangerously-bypass-approvals-and-sandbox` (`-SkipPermissions` / `-S`) is used only when you explicitly ask. Claude never approves its own permission prompts for you.

## The loop
Claude does not delegate once and stop. It runs a loop: delegate -> read -> verify (tests, targeted diff) -> decide (accept, send a short follow-up with only the delta via `-ConversationId` / `-C`, run a cross-model `-Profile review`, or take over) until every subtask is done. Limits: 6 rounds per subtask, about 12 helper calls per request; it stops and asks you when stuck or unclear.

## Progress and questions
Long jobs run in the background; Claude tells you in one line what was delegated and to whom, and relays status when done. Helpers never guess: if information is missing they return a question (exit code 5). Claude answers it from context when it safely can, otherwise it asks you in Claude Code Desktop (an `AskUserQuestion` prompt with the helper's options) and reruns the helper with your answer (`-Answers` / `-A`). Permission blocks are asked the same way.

## Platform notes
- Windows scripts were tested end to end on Windows 11 (all 4 quota pools, UTF-8, `-ConversationId` resume, `-PromptFile`/`-OutFile`, exit 0/3/5 checks, and false-positive guards). The macOS/Linux scripts were syntax-checked (`bash -n`) with Unix `LF` line endings; issues on real macOS/Linux are welcome.
- The old standalone Gemini CLI is rejected by Google. The scripts find the real Antigravity CLI by executable/capability and skip the stale npm `agy.cmd` shim.
- Diagram source: `assets/src/architecture.py` (needs the paper-visualization skill's `figkit`; the PNG/SVG/PDF are committed).

## Credits
Inspired by [lunati228/CLI-Subagents](https://github.com/lunati228/CLI-Subagents) (`csa`), which adds multi-account pooling if you need it. MIT licensed. See [CHANGELOG](CHANGELOG.md).
