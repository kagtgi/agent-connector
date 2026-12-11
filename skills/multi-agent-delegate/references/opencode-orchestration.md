# OpenCode multi-agent orchestration

OpenCode is the **free pool**: use it for volume and for independent second opinions. It is not trusted with hard design.

## Built-in roles (no config editing needed)
`-OcAgent <role>` (ps1) / `-G <role>` (sh) injects `roles/<role>.md` as an OpenCode agent **inline** through
`OPENCODE_CONFIG_CONTENT`; the user's own `opencode.jsonc` is never read or changed. In read mode the injected agent gets
`edit: deny` and a git-read-only bash allowlist. `-Role <role>` also prepends the same prompt for any agent (agy/codex too).

| role | use | default agent |
|---|---|---|
| explore | read-only repo search, path:line citations | opencode |
| quick | small, fully specified change + test | opencode |
| proposer | independent solution / hypothesis | agy or any |
| skeptic | adversarial review of a claim or plan | opencode |
| methodologist | design and statistics audit | agy / codex |
| replicator | recompute claims from files | codex |
| librarian | literature queries (never invents refs) | agy |
| synthesizer | merge anonymous answers | agy / opencode |

## Patterns
- **Fan-out readers** (cheap): `panel -Roles "explore:opencode,explore:opencode" ` on different sub-questions.
- **Free tier as the second opinion:** writer = codex/agy, reviewer = `skeptic:opencode` (different family, zero paid quota).
- **Race:** `panel -Mode write -Isolate x -Roles "quick:opencode,quick:codex,quick:agy"`; merge only the winner.
- **Verify then trust:** opencode free models hallucinate more; require citations (path:line) and re-check the 2-3 load-bearing ones.

## Safety notes (learned the hard way)
- Git Bash exports `PWD`; Bun/Node CLIs prefer it over the real cwd, so an isolated worktree run would silently write into the
  caller's checkout. The routers unset it, and `panel` warns if the main checkout changed while isolated writers ran.
- Do not run bare `opencode serve`, `opencode models` or `attach` while the OpenCode Desktop app is open (shared state); the
  router always uses `run --standalone`.
- Free-model ids and availability change. Override with `DELEGATE_OPENCODE_MODEL`; `opencode models` lists what exists.
