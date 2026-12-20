# Orca backend: visible, supervised workers (optional)

[Orca](https://github.com/stablyai/orca) runs agents as supervised **workers**: each in its own chat or terminal, optionally in its own
git worktree, with task DAGs, `ask`/`reply`, decision gates and a wake-up when a worker reports (`worker_done`). agent-connector
treats it as a **second backend** next to the headless router (`delegate`, `panel`). It adds what Orca does not know: quota-aware
agent choice, role/strategy briefs, and blind critique material.

## Which backend
| Situation | Use |
|---|---|
| User says "Orca worker", "dispatch", "supervise", "task DAG", "split across worktrees/branches" | **Orca** (never substitute a headless call or a Claude subagent for an explicit Orca request) |
| Long or stateful job the user wants to watch, steer or continue in a chat | Orca (`--keep-open`) |
| Parallel code changes in separate worktrees/branches, with dependencies between tasks | Orca (new-child worktrees, `--deps`) |
| One-shot read-only analysis, quick fixes, bulk reading, blind panels, anything where a **real read-only mode** matters | Headless `delegate` / `panel` |
| Orca is not running | Headless. Say so. Never run `orca open` unprompted |

## Before any Orca command
1. Load the Orca `orchestration` skill (Skill tool) and follow it: resolve the CLI, fetch `ORCA skills get orchestration`, **end your turn after starting workers** (Orca wakes you), never poll, never read or steer through a worker's terminal, no heredocs, specs through `--spec-file`.
2. `node scripts/orca-plan.mjs status`: finds the Orca CLI even when it is not on PATH (Windows install dir, macOS app bundle; on Linux only `orca-ide`, never the GNOME screen reader `orca`), shows app state, installed agent ids, and the best agent per category.
3. `node scripts/orca-plan.mjs pick --category <explore|quick|build|code-heavy|deep|review|writing|research> [--exclude <agent,...>]` for **every** start. It checks live agy/codex quota (`quota.mjs`), skips exhausted pools, drops excluded families (writer != reviewer) and agents Orca does not list. Exit 3 means nothing is usable: do it yourself or wait for the reset.
4. `node scripts/orca-plan.mjs spec --role <role> --task-file t.md --out spec.md [--strategy ...] [--edit paths | --readonly] [--test "cmd"]` writes a self-contained Task spec (role prompt, strategy, scope, constraints, deliverable). `command` prints the exact `worker-start` line. Our `<<<QUESTION>>>` protocol is for headless runs only; Orca workers use native `ask`.

## Agent ids (Orca) vs this skill
| Orca `--agent` | CLI | Notes |
|---|---|---|
| `antigravity` | `agy` | Gemini 4 Hydrogen/Carbon/Neon and the Claude/GPT pool. `--model` takes the same ids as `agy models`; if Orca rejects one, retry without `--model` |
| `codex` | `codex` | Use `gpt-6-luna` on this account |
| `opencode` / `opencode2` | `opencode` | Free pool. Default `opencode`; set `DELEGATE_ORCA_OPENCODE=opencode2` if that entry is the one that works for you |
| `gemini` | legacy Gemini CLI | **Do not use**: Google rejects it on many accounts; use `antigravity` |
| `claude` | Claude Code | Spends Claude Code quota, the thing we are saving. Only on explicit request |
Model and effort flags: only when needed (`--model`, `--effort` requires `--model`). `ORCA agent models` lists what is installed.

## Permissions and safety (read this once per session and tell the user)
- Orca starts each agent with the launch command configured in **Orca Settings > Agents**. If those include `--dangerously-skip-permissions` / `--dangerously-bypass-approvals-and-sandbox` (they do on this machine), a worker can do anything its process can do and will never show a permission prompt. A "read-only" instruction in a spec is advisory, not enforced.
- So: writers always get their own worktree (`--worktree new-child --name <slug>`), never `current` unless the user says so; each writer owns disjoint paths; the spec lists the editable paths and forbids push, destructive commands and secrets; you review `git diff` and merge, nothing is auto-merged or pushed.
- Never put secrets or private data in a spec. Do not point workers at repos that hold credentials you would not hand to an unattended agent.
- When an enforced read-only mode matters (untrusted code, sensitive repos), use the headless router (agy `plan`, codex `read-only`) instead.
- Recommend (do not change) Orca's **Worker nesting limit = 1** so only the coordinator starts workers, matching "helpers never spawn helpers". Finished workers auto-close after the configured delay; use `--keep-open` when the user wants to inspect or continue.

## Patterns
- **Fan-out + merge:** one `pick` per task, one `spec` per task, start up to about 4 independent workers in one shell command (Orca `references/parallel-start.md`), end the turn, then verify each report (diff, tests) when woken.
- **Race:** same task to 2-3 workers (different agents) in separate new-child worktrees; compare the diffs and tests; merge one branch yourself.
- **Blind critique through Orca:** run proposers (spec files, `--readonly` stated), collect their reports into `*.out.md` files, then `spec --role skeptic --answers-dir <dir> --readonly`. The spec anonymises and shuffles the answers; the key is written outside the spec folder. Critics must be a different family from the proposers they judge.
- **Follow-up to the same worker:** `orchestration send --to dispatch:<id>` with only the delta (failing test and error line), as in the headless loop.
- **Failure or lost worker:** follow Orca's recovery reference; silence alone never proves a worker exited.
