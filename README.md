# agent-connector  `v2.3.0`

A [Claude Code](https://claude.com/claude-code) skill (Windows and macOS/Linux) that lets Claude hand heavy, parallel, or token-intensive work to other local AI coding CLIs, so you **save 60–80% Claude quota** while **keeping output quality high**: Antigravity `agy` (Gemini 4 Hydrogen / Carbon / Neon + Antigravity's separate Claude pool), OpenAI Codex, and OpenCode. If an agent hits a quota or rate limit, the router falls through to the next one.

![architecture](assets/architecture.png)

Claude stays the orchestrator (plan, decide, integrate, verify). Bulk reading, repo mapping, boilerplate, tests, multi-file refactors, and independent cross-model reviews go to the helpers.

**New in v2.3:** an optional **Orca backend**. When you ask for Orca workers (visible chats, a worktree per branch, task DAGs, `ask`/`reply`), Claude uses [Orca](https://github.com/stablyai/orca)'s `orchestration` skill and this skill adds what Orca lacks: `orca-plan.mjs` finds the Orca CLI (even off PATH), picks the Orca agent id per category **by live agy/codex quota** (`antigravity`, `codex`, `opencode`; never legacy `gemini`), writes role/strategy-based Task specs, and builds anonymised blind-critique specs. Headless `delegate`/`panel` stays the default for quick, read-only or scripted jobs. See [references/orca.md](skills/multi-agent-delegate/references/orca.md).

**New in v2.2:** precise **quota checks for agy and codex**. `quota.ps1` / `quota.sh` print live numbers (agy pools and windows from `agy usage --json` with raw fractions, codex 5h and weekly windows from `codex app-server`), the router and `panel` check before every step and skip an exhausted pool with the reason and reset time, a real runtime quota error starts a short cooldown, and Claude is told to plan around the numbers. Needs Node.js for exact figures (falls back to agy's rounded text without it).

**New in v2.1:** a parallel **`panel`** for team reasoning (independent proposers from different model families, **blind critique** with anonymised shuffled answers, **race** in one worktree per agent, a status `board.md`), built-in **roles** (proposer, skeptic, methodologist, replicator, librarian, synthesizer, explore, quick) injected into OpenCode inline without touching your config, **agy quota preflight** (skips a pool that is at 0%), Orca-2-style **solution strategies** (`-Strategy`), and a **scientific-research workflow** (evidence ledger, no fabricated references, replication by a different model family).

**New in v2:** pick a *category* instead of a model (explore / quick / build / deep / review), run every writer in its **own git worktree**, use bundled **Claude subagents** (`scout` Haiku, `builder` Sonnet, `critic` Sonnet), and add free-pool **OpenCode agents**. Ideas borrowed from [Orca](https://github.com/stablyai/orca) (worktree per agent) and [oh-my-openagent](https://github.com/code-yeongyu/oh-my-openagent) (category routing, plan -> delegate -> verify).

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

## Categories, pools, isolation (v2)

| Category | Primary | Fallbacks |
|---|---|---|
| `explore` (where is X, map, summarize) | subagent `scout` (Haiku) | `-Profile free`, `-Profile fast` |
| `quick` (boilerplate, known small fix) | `-Profile free` (OpenCode) | subagent `builder` |
| `build` (bounded change + tests) | subagent `builder` (Sonnet, own worktree) | `-Profile code` |
| `code-heavy` (multi-file refactor) | `-Profile code` (Codex) | agy Claude Sonnet, `builder` |
| `deep` (hard bug, architecture, security) | `-Profile deep` | `-Profile claude-agy`, Claude main session |
| `review` | subagent `critic` or `-Profile review` | the other model family than the writer |
| `writing` | `-Profile balanced` | `-Profile free` |

- **Paid pool:** Claude Code, Codex, `agy`. **Free pool:** OpenCode. Caps: 3 paid and 5 free helpers in flight, 1 writer per worktree.
- **One writer per worktree** (`agent/<cli>/<task>`, `<repo>.wt/<cli>-<task>`); readers share the checkout; two writers never own the same file; writer != reviewer family; no auto-merge, no push.
- Helpers cannot spawn helpers. A cheaper category that fails twice escalates one level.
- Details: [`references/routing.md`](skills/multi-agent-delegate/references/routing.md), [`references/isolation.md`](skills/multi-agent-delegate/references/isolation.md), OpenCode template [`references/opencode-agents.jsonc`](skills/multi-agent-delegate/references/opencode-agents.jsonc).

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
The installers also copy the Claude subagents (`scout`, `builder`, `critic`, `skeptic`, `methodologist`) to `~/.claude/agents/` and never overwrite files that already exist there.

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
pwsh -NoProfile -File ~/.claude/skills/multi-agent-delegate/scripts/delegate.ps1 -Profile code -Mode write -Isolate add-auth-tests -Dir "D:\project" -Prompt "Add unit tests for auth.py and run pytest"
```
```bash
# macOS / Linux
bash ~/.claude/skills/multi-agent-delegate/scripts/delegate.sh -P fast -m read -d ~/project -p "Map the architecture with path:line citations"
bash ~/.claude/skills/multi-agent-delegate/scripts/delegate.sh -P review -m read -d ~/project -p "Audit the uncommitted git diff for bugs"
bash ~/.claude/skills/multi-agent-delegate/scripts/delegate.sh -P code -m write -I add-auth-tests -d ~/project -p "Add unit tests for auth.py and run pytest"
```

| Mode | agy | codex | opencode |
|---|---|---|---|
| `read` (default) | `--mode plan` | `read-only` | default |
| `write` | `--mode accept-edits` | `workspace-write` | `--auto` |
| `turbo` | `--mode auto` | `--approve-for-me` | `--auto` |

Useful flags: `-ConversationId` / `-C <id>` (resume a specific `conv=<id>` safely during parallel runs), `-PromptFile` / `-f`, `-OutFile` / `-O` (save long output to disk and return a compact preview), `-MaxChars` / `-L` (auto-spill cap, default `16000`), `-Effort` / `-E` (`low|medium|high|xhigh`), `-Isolate <slug>` / `-I` (run any agent in its own git worktree; header shows `wt=<path>`), `-OcAgent <name>` / `-G` (named OpenCode agent), `-Worktree` / `-W` (legacy, Codex only), `-Timeout` / `-T`.

Worktree helper: `wt.ps1 new|list|diff|remove -Task <slug> -Cli <cli> -Repo <dir>` (bash: `wt.sh new|list|diff|remove <task> <cli> <repo>`); `diff -OutFile` writes the diff for a reviewer.

Exit codes: `0` ok, `2` bad args, `3` no agent answered, `4` blocked on a permission, `5` helper asked a question.

## Orca workers (optional)
```powershell
node ~/.claude/skills/multi-agent-delegate/scripts/orca-plan.mjs status                       # Orca CLI/app state, agent ids, best agent per category
node .../orca-plan.mjs pick --category review --exclude codex                                # quota-aware, writer != reviewer
node .../orca-plan.mjs spec --role quick --task-file t.md --out spec.md --edit "a.py" --test "pytest -q"
node .../orca-plan.mjs command --agent codex --spec-file spec.md --name fix-a                # prints the worker-start line
```
Orca starts agents with the launch command set in its own Settings (often `--dangerously-skip-permissions`), so a spec's "read-only" is advisory there: writers get their own `new-child` worktree, specs fence the editable paths, and nothing is merged or pushed automatically. Use the headless router when an enforced read-only mode matters.

## Quota (agy + codex)
```powershell
pwsh -File ~/.claude/skills/multi-agent-delegate/scripts/quota.ps1          # table; add -Json, or -Check agy:gemini-4-neon-high (exit 0 ok, 10 low, 11 exhausted, 12 unknown)
```
```text
agy    Gemini Models          weekly  0.16% left [exhausted]   resets 2026-12-13T08:36:54Z (in 2d 4h)
agy    Gemini Models          5h      100% left  [ok]
agy    Claude and GPT models  5h      disabled (weekly limit hit)
codex  plus                   5h      99% left   [ok]
codex  plus                   weekly  96% left   [ok]
```
Exhausted means under 3% left in any enabled window (`DELEGATE_MIN_REMAINING`), low means under 15% (`DELEGATE_LOW_REMAINING`). Results are cached for 2 minutes. No tokens or account ids are read or printed. opencode has no quota API, so it relies on runtime fallback.

## Panel: team reasoning, race, and research (v2.1)
```powershell
# 1) diverge: three independent proposers from three model families (parallel)
pwsh -File ~/.claude/skills/multi-agent-delegate/scripts/panel.ps1 -TaskFile task.md -Roles "proposer:agy,proposer:codex,proposer:opencode"
# 2) blind critique: critics see anonymised, shuffled answers (no authors, no reasoning trace)
pwsh -File .../panel.ps1 -Critique <rundir printed above> -Roles "skeptic:opencode,methodologist:codex"
# 3) race: same task, one git worktree per agent, compare the diffs, merge the winner yourself
pwsh -File .../panel.ps1 -TaskFile task.md -Mode write -Isolate feat -Dir <repo> -Roles "quick:codex,quick:opencode"
```
macOS/Linux: `panel.sh -f task.md -r "proposer:agy,proposer:codex"` (same ideas; flags are in the script header). Claude then adjudicates **with evidence** (open the cited file, run the test) and never by counting votes. Writer and reviewer are always different model families. Method: [team-reasoning](skills/multi-agent-delegate/references/team-reasoning.md); research workflow: [research](skills/multi-agent-delegate/references/research.md); OpenCode roles and safety notes: [opencode-orchestration](skills/multi-agent-delegate/references/opencode-orchestration.md).

Borrowed from Orca: fan one prompt to N agents in separate worktrees and compare (race), a status board, line-level follow-up through `-ConversationId`. From Orca-2: choose a solution strategy per task (`-Strategy direct|stepwise|recall-reason|extract|critique`) and verify blind (the critic never sees the author's reasoning).

## Turbo and approvals
"Turbo" is an Antigravity app preset; the CLI equivalent is `--mode auto` (it may be unavailable on some accounts, in which case agy warns and uses its default mode). Helpers run headless and cannot ask questions: when one is blocked (exit code 4) Claude shows you what was blocked and asks before escalating. `--dangerously-skip-permissions` / `--dangerously-bypass-approvals-and-sandbox` (`-SkipPermissions` / `-S`) is used only when you explicitly ask. Claude never approves its own permission prompts for you.

## The loop
Claude does not delegate once and stop. It runs a loop: delegate -> read -> verify (tests, targeted diff) -> decide (accept, send a short follow-up with only the delta via `-ConversationId` / `-C`, run a cross-model `-Profile review`, or take over) until every subtask is done. Limits: 6 rounds per subtask, about 12 helper calls per request; it stops and asks you when stuck or unclear.

## Progress and questions
Long jobs run in the background; Claude tells you in one line what was delegated and to whom, and relays status when done. Helpers never guess: if information is missing they return a question (exit code 5). Claude answers it from context when it safely can, otherwise it asks you in Claude Code Desktop (an `AskUserQuestion` prompt with the helper's options) and reruns the helper with your answer (`-Answers` / `-A`). Permission blocks are asked the same way.

## Platform notes
- Windows scripts were tested end to end on Windows 11 (all 4 quota pools, UTF-8, `-ConversationId` resume, `-PromptFile`/`-OutFile`, exit 0/3/5 checks, and false-positive guards). The macOS/Linux scripts were syntax-checked (`bash -n`) with Unix `LF` line endings; issues on real macOS/Linux are welcome.
- v2.2 quota checks were tested live on Windows 11 (agy pools exhausted and codex healthy: skip, warn, cooldown, forced thresholds, no-Node fallback, panel skip). v2.1 was tested live on Windows 11 (PowerShell 7 and Git Bash): `panel` diverge, blind critique and race (codex + opencode, worktree per entry, main checkout untouched), inline OpenCode roles, `-Role`/`-Strategy`, and the agy quota preflight (agy skipped while its pool was at 0%). Not exercised live: `agy` inside a panel (its quota was exhausted during testing), and everything on a real macOS/Linux machine. The Claude subagent files (`skeptic`, `methodologist`) were not run in a live session.
- OpenCode is always run as `opencode run --standalone` (private server). If your OpenCode CLI is V2 and Desktop is V1, avoid bare `opencode serve/models/attach` unless you know it is safe.
- The old standalone Gemini CLI is rejected by Google. The scripts find the real Antigravity CLI by executable/capability and skip the stale npm `agy.cmd` shim.
- Diagram source: `assets/src/architecture.py` (needs the paper-visualization skill's `figkit`; the PNG/SVG/PDF are committed).

## Credits
Inspired by [lunati228/CLI-Subagents](https://github.com/lunati228/CLI-Subagents) (`csa`), which adds multi-account pooling if you need it. MIT licensed. See [CHANGELOG](CHANGELOG.md).
