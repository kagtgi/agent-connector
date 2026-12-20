# Changelog

## 2.4.0 - 2026-12-21
Review hardening release. The optional Orca backend added in 2.3.0 is removed (this skill is for Claude Code users and drives the local CLIs directly); Orca stays credited as an inspiration for worktree-per-writer isolation.
- **Removed:** `orca-plan.mjs`, `references/orca.md`, SKILL.md section 9.
- **Fixed (found by a three-reviewer deep review, each verified in code):**
  - A failed codex run could exit 5 with a false QUESTION (the protocol template matched) or put codex on a 15 min quota cooldown (the echoed prompt contained the word "quota"). QUESTION is now honoured only from a successful run with a real `Q:` line, runtime-quota detection ignores the echoed prompt, and `protocol.txt` no longer says "quota".
  - `wt diff` and the panel board lost work the writer had committed: the base commit is now recorded at `wt new` and used for diff and stat.
  - `panel.ps1` broke on paths with spaces (arguments are now quoted) and did not forward `-NoPreflight`; run directories are unique per process; role names must match `^[a-z0-9_-]+$` (no path traversal); `-Role`/`-Strategy` are validated before a worktree is created, so a usage error no longer leaks a worktree.
  - agy: a parsed JSON reply with an empty response is a failure (falls through to the next agent) instead of a success; long prompts go to a dedicated per-run folder instead of exposing the whole TEMP directory, and the threshold dropped from 24000 to 8000 characters (Windows command-line limit).
  - `quota.mjs`: the `codex app-server` child is killed synchronously (it could be orphaned), a missing or crashed codex resolves at once instead of after 20 s, EPIPE no longer crashes it, cache/cooldown files are written atomically with 0600 permissions in a per-user directory, and the `agy` binary is verified (`--print` and `--mode`) before it is run.
  - `delegate.sh`: BSD-compatible `mktemp` for the output spill file; `panel.sh`: `printf` instead of `echo` for task text.
- **Docs:** `agents/*.md` descriptions are now quoted (the unquoted `: ` made the frontmatter invalid strict YAML); `-Timeout` is documented as agy-only; turbo requires an explicit user request and every writer workflow uses `-Isolate`; the worktree `<cli>` naming rule and bash `-G` meaning are explained; stale 0%-threshold text now matches the real <3% / <15% rule; the 60-80% savings claim (never measured) and the "tested end to end" claim are reworded to what was verified.
- Known limits (not changed): `-Timeout` is enforced only for agy (codex/opencode can hang; panel has no overall deadline); `delegate.sh` `json_str` relies on awk escaping (mawk may mis-escape backslashes in a role body used with `-G`); the blocked-permission regex scans the whole answer; opencode readers in a panel rely on opencode's non-interactive defaults for read-only; the runtime quota cooldown applies to agy and codex only (opencode has no quota API, so a free-tier 429 is retried); the legacy `-Agent gemini` path still exists but is dead on this account.
- Tested live on Windows (PowerShell and Git Bash): codex/opencode routing, quota states, role traversal rejection, preflight, panel; not tested on macOS/Linux.

## 2.3.0 - 2026-12-21
Optional Orca backend and a tighter skill description.
- **`scripts/orca-plan.mjs`:** `status` (locates the Orca CLI via `ORCA_CLI_COMMAND`, PATH, the Windows install dir or the macOS app bundle; on Linux only `orca-ide`, never the GNOME screen reader; reports app state, installed agent ids, best agent per category), `pick --category ... [--exclude ...]` (live agy/codex quota via `quota.mjs`, maps to Orca ids `antigravity` / `codex` / `opencode`, skips exhausted, excluded and uninstalled agents, never suggests legacy `gemini` or `claude` workers), `spec` (role + strategy + scope + constraints + deliverable; `--answers-dir` writes anonymised, shuffled blind-critique material and keeps the key outside the spec folder), `command` (prints the `worker-start` line).
- **`references/orca.md`:** when to use Orca vs the headless router, rules from Orca's own orchestration guide (end the turn, never poll, spec files), agent id table, permissions caveat (Orca launches agents with the flags set in its Settings, e.g. skip-permissions, so read-only specs are advisory: isolated worktrees, fenced paths, no auto-merge/push, headless router when enforcement matters), nesting-limit recommendation, race / fan-out / blind-critique patterns.
- **SKILL.md section 9** and a shorter description (1618 -> 783 chars) with the important triggers first so they survive truncation in skill listings.
- Tested live: `status` with Orca stopped, `pick` (quota-aware, exclusion, ranking), `spec` (role, strategy, scope, blind answers), `command`, error paths. **Not tested:** an actual `worker-start`, because Orca was not running during this release and starting workers would launch skip-permissions agents in your own workspaces; `orca agent installed` output was captured earlier from a running Orca (7 agents).

## 2.2.0 - 2026-12-11
Precise quota checks for agy and codex.
- **`scripts/quota.mjs`** (+ `quota.ps1` / `quota.sh` wrappers): live quota for both CLIs. agy: `agy usage --json` (raw `remaining_fraction`, because the text output rounds 0.16% left to "0%"; disabled windows ignored; pools mapped by model: Gemini vs Claude/GPT). codex: `account/rateLimits/read` over `codex app-server` (5h and weekly windows, reached flags, credits). No credentials, account ids or credit ids are read into output. `--check agent:model` exits 0 ok / 10 low / 11 exhausted / 12 unknown; `--json`; 2 min cache.
- **Router preflight now covers codex too** (before: agy only, and from rounded text). exhausted (< 3% in any enabled window) -> step skipped with reason and reset time; low (< 15%) -> warning; unknown -> continue. Thresholds `DELEGATE_MIN_REMAINING` / `DELEGATE_LOW_REMAINING`. When every candidate is skipped, exit 3 prints "skipped for quota: ...".
- **Runtime cooldown:** a real quota or rate-limit error from a helper (429, usage limit, resource exhausted, limit reached) puts that pool on a 15 min cooldown (`DELEGATE_COOLDOWN_MIN`), so later steps and panel entries skip it at once. Auth, network and overload errors do not.
- **`panel`:** explicit agy/codex entries are checked before launch and appear as `QUOTA-SKIP` with the reason on the board; `-NoPreflight` / `-N` disables.
- **`probe`** now prints the shared quota table. **SKILL.md section 3a** tells Claude to run `quota` at session start, tell the user the numbers in one line, plan around exhausted/low pools and never retry with `-NoPreflight` unprompted.
- Without Node: agy falls back to the rounded text check, codex is "unknown" (runs normally).
- Tested live: table, checks for each state, forced low/exhausted thresholds, cooldown skip, router (PowerShell and bash) skipping exhausted agy and using codex, exit 3 summary, panel skip, no-Node fallback. Not tested: macOS/Linux machines.

## 2.1.0 - 2026-12-11
Team reasoning, scientific research support, better OpenCode orchestration, and Orca-style racing.
- **`panel.ps1` / `panel.sh`:** run role-based helpers in parallel (cap 5, default 3) and get a run directory with `board.md` (agent, model, status, time, worktree, diff stat) and per-entry outputs. Modes: *diverge* (independent proposers), *blind critique* (answers anonymised and shuffled, `anon-map.json` kept for the orchestrator only), *race* (same task, one git worktree per entry, diff stats on the board, you merge the winner), *merge* (synthesizer). A guard warns when the main checkout changed during isolated runs.
- **Roles** in `roles/*.md`: explore, quick, proposer, skeptic, methodologist, replicator, librarian, synthesizer. `-Role` / `-r` prepends one for any agent; `-OcAgent` / `-G` injects it into OpenCode inline through `OPENCODE_CONFIG_CONTENT` (edit-deny and a git-read-only bash allowlist in read mode), so the user's `opencode.jsonc` is never touched.
- **Strategies** (`strategies.txt`, `-Strategy` / `-s`): Orca-2-style per-task solution strategy (direct, stepwise, recall-reason, recall, extract, critique). Blind critique is the prompt-erasing analogue.
- **agy quota preflight:** `agy usage` is parsed (cached 2 min); an agy step whose pool (Gemini vs Claude/GPT) is at 0% is skipped instead of wasting a call. `-NoPreflight` / `-N` forces it.
- **Isolation fix (Windows/Git Bash):** Git Bash exports `PWD`; opencode (Bun) preferred it over the real cwd, so an isolated worktree run silently edited the caller's checkout. The routers now drop `PWD`/`OLDPWD`; verified main stays clean.
- **`delegate.sh`:** reaches parity with `delegate.ps1` for roles, strategies, preflight and inline OpenCode agents; JSON parsing now falls back to `node` when `python3` is missing or is the Windows Store stub.
- **Docs:** `references/team-reasoning.md`, `references/research.md` (evidence ledger, no fabricated citations, replication by a different model family, uses `paper-lookup`, `literature-review`, `statistical-analysis`), `references/opencode-orchestration.md`. New Claude subagents `skeptic` and `methodologist`.
- Tested live: panel diverge/critique/race on Windows (PowerShell and Git Bash) with codex and opencode, preflight skip, inline roles, isolation with opencode. Not tested: agy inside a panel (pool at 0% during testing), real macOS/Linux.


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
