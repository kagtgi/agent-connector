# Isolation & task splitting (Orca-style: one writer per worktree)

Orca's core idea: split work into isolated workspaces so agents "work side by side without interfering". Here the unit is a **git worktree per writer**, driven by `scripts/wt.ps1` / `wt.sh` (works for any CLI), or by `-Isolate <slug>` on `delegate`, or by `isolation: worktree` on the Claude `builder` subagent.

## Naming
- Branch `agent/<cli>/<task>`, path `<repo>.wt/<cli>-<task>` (sibling of the repo, never inside it).
- `<task>` is a short slug `[a-z0-9._-]`, unique per task. `<cli>` = `codex | agy | opencode | claude`.

## Roles & rules
| Role | Where it runs | May write? |
|---|---|---|
| Orchestrator (Claude main) | main checkout | integrates only: merges, resolves conflicts, final commit |
| Reader (`scout`, `-Mode read`) | shared main checkout | never |
| Writer (`builder`, codex, agy, opencode `-Mode write`) | **its own worktree** | only inside its SCOPE |
| Reviewer (`critic`, `-Profile review`) | reads a diff file | never |

1. **Never two writers on the same file.** Split by file/dir ownership, not by "feature" if features overlap.
2. **Never write in the main checkout from a helper** while other writers exist; merge from worktrees instead.
3. **Writer != Reviewer** model family on anything important.
4. **No auto-merge, no push.** The orchestrator shows the diff stat and merges only what it verified. Pushing stays the user's call.
5. **Data/GPU jobs:** one runner per GPU; helpers never launch long training. Shared data dirs are read-only inside worktrees.
6. Generated/large dirs (`outputs/`, `checkpoints/`, `*.h5ad`) never get committed from worktrees.

## Task ledger (keep in the conversation, optionally `.orchestra/tasks.md` in the repo, gitignored)
```
id | category | agent/model        | writes (owned paths) | worktree             | status
T1 | explore  | scout (haiku)      | -                    | -                    | done
T2 | build    | builder (sonnet)   | src/io/**            | (temp, auto)         | running
T3 | code-heavy | codex            | src/train/**         | repo.wt/codex-t3     | running
T4 | review   | critic             | -                    | reads t3 diff        | blocked on T3
```
A row may start only when its owned paths do not overlap any running row.

## Lifecycle of one writer task
```
# 1 create (prints path)         pwsh scripts/wt.ps1 new -Task t3 -Cli codex -Repo <repo>
# 2 dispatch (isolated + brief)  pwsh scripts/delegate.ps1 -Profile code -Mode write -Isolate t3 -Dir <repo> -PromptFile brief.md
#    (-Isolate does step 1 itself; header shows wt=<path>)
# 3 diff for review              pwsh scripts/wt.ps1 diff -Task t3 -Cli code -Repo <repo> -OutFile <scratch>/t3.diff
# 4 review                       critic subagent on the diff file, or delegate -Profile review
# 5 integrate (orchestrator)     git -C <repo> merge --no-ff agent/<cli>/t3   (only after tests pass; conflicts are yours to resolve)
# 6 clean up                     pwsh scripts/wt.ps1 remove -Task t3 -Cli <cli> -Repo <repo>
```
Note: with `-Isolate` and a `-Profile`, `<cli>` in the branch is the profile name (e.g. `agent/code/t3`); with `-Agent codex` it is `codex`. Use the same `-Cli` value to `diff`/`remove`.

## Splitting a big task
1. Scout first (read-only, cheap) to map files. 2. Cut into pieces that each own a disjoint path set and have their own test command. 3. Put shared interfaces (types, schemas) in a piece that runs **first**, then fan out. 4. Integrate in dependency order, running tests after each merge.

## Continuation (OmO todo-enforcer idea, manual form)
Keep the ledger as the todo list. Before declaring done, every row must be `done` or explicitly dropped with a reason. If a helper stops early, resume the same session (`-ConversationId`) with only the missing delta. An automatic Stop hook that enforces this is possible but is **not installed**; ask the user before adding hooks.
