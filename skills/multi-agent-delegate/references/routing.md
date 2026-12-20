# Routing: categories -> pools (OmO-style, adapted)

Idea borrowed from oh-my-openagent: the orchestrator names a **category** (what kind of work), not a model.
This file maps category -> pool -> tool. Change the mapping here, not in prompts.

## Pools
| Pool | Members | Spend on |
|---|---|---|
| **Paid** | Claude Code (main session + Claude subagents), `codex`, `agy` | architecture, hard reasoning, multi-file code, final review |
| **Free** | `opencode` (DeepSeek free model via `delegate`, Gemini API key if added) | exploration, bulk reading, drafts, boilerplate, first-pass checks |

Run `probe.ps1 -Quick` first. The router already skips a pool that is **exhausted** (under 3% in any enabled window) and warns when it is **low** (under 15%); see SKILL.md section 3a. `quota.ps1` shows the exact numbers, and the router also falls back on runtime quota errors.

## Category table
| Category | Typical work | Primary | Fallbacks | How to call |
|---|---|---|---|---|
| `explore` | where is X, map a module, summarize logs | Claude subagent `scout` (haiku) | `-Profile free`, `-Profile fast` | Agent tool, `subagent_type: scout` |
| `quick` | boilerplate, small known fix, rename | `-Profile free` (opencode) | `builder` (sonnet) | `delegate -Profile free -Mode write -Isolate <slug>` |
| `build` | bounded implementation + tests | Claude subagent `builder` (sonnet, own worktree) | `-Profile code` (codex) | Agent tool, `subagent_type: builder` |
| `code-heavy` | multi-file refactor, new subsystem | `-Profile code` (codex) | agy claude-sonnet, builder | `delegate -Profile code -Mode write -Isolate <slug>` |
| `deep` | hard bug, architecture trade-off, security audit | `-Profile deep` | `-Profile claude-agy`; else Claude main session | `delegate -Profile deep` |
| `review` | independent review of a diff | `critic` (sonnet) or `-Profile review` | the *other* model family than the writer | `wt diff -OutFile` then critic/review |
| `writing` | docs, summaries, reports | `-Profile balanced` | `-Profile free`, Claude main session | `delegate -Profile balanced` |

Rule of thumb for writer/reviewer pairing: codex wrote -> review with `critic` or agy/opencode; sonnet `builder` wrote -> review with `-Profile review` (Gemini/codex). Never the same family reviewing its own diff on anything that matters.

## Hard rules (from OmO)
1. **Category workers cannot re-delegate.** Only the orchestrator (the Claude Code main session) spawns helpers. `builder`/`scout`/`critic` have no `Agent` tool; tell CLI helpers in the brief not to launch other agents.
2. **Readers are free, writers are scarce.** Run as many read-only helpers as useful; run writers only on disjoint files, one worktree each (see `isolation.md`).
3. **Plan -> delegate -> verify.** The orchestrator writes a short plan (task table), dispatches, then verifies with `git diff --stat`, targeted hunks, and a real test run. Helper summaries are claims, not evidence.
4. **Concurrency caps** (OmO's `providerConcurrency`): keep at most **3 paid** (agy, codex) helpers and **5 free** (opencode) helpers in flight at once (panel itself only caps the total at 5, so size a panel by hand); at most **1 writer per worktree**, at most **1 `agy`** job at a time unless `probe` shows headroom. Raise only if `probe` shows quota headroom and the user asks.
5. **Escalate, don't loop.** If a cheaper category fails twice on the same subtask, escalate one level (`quick` -> `build` -> `code-heavy` -> `deep`) or take it over yourself. Max 6 rounds per subtask.
6. **Fallback on quota/rate errors only** (the router already does this). A wrong answer is not a reason to silently retry the same model: change the brief or the category.

## Claude subagent models
`scout` = haiku, `builder` = sonnet, `critic` = sonnet (files in `~/.claude/agents/`). Use the main session (opus-class) only for planning, ambiguous scoping, security-critical edits, and final integration. A per-call `model` override on the Agent tool beats the file's `model`.
