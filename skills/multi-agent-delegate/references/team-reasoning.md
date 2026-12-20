# Team reasoning with a panel (Orca-style fan-out, blind critique, evidence-based adjudication)

Use when a question is hard, ambiguous, high-stakes or has several plausible answers (design decisions, root-cause
analysis, claims you are about to ship). Not for lookups or mechanical edits: one helper is cheaper.

## The loop (Claude orchestrates; helpers never see each other's reasoning)
1. **Frame.** Write `task.md`: the question, the evidence/files available, what a good answer contains.
   Pick a strategy per task (Orca-2 "cautious reasoning"): `-Strategy direct|stepwise|recall-reason|extract|critique`
   (`strategies.txt`). Lookup of given text -> `extract`; multi-step logic -> `stepwise`; knowledge-heavy -> `recall-reason`.
2. **Diverge.** `panel -Roles "proposer:agy,proposer:codex,proposer:opencode"` - independent proposers, ideally different
   model families (agy Gemini, codex GPT, opencode DeepSeek). No cross-talk; each states ANSWER, ASSUMPTIONS, FALSIFIERS, CONFIDENCE.
3. **Blind critique.** `panel -Critique <rundir> -Roles "skeptic:opencode,methodologist:codex"`. The script anonymises and
   shuffles the answers (Orca-2 "prompt erasing" analogue: critics judge claims and evidence, never authorship, order or
   reasoning style). `anon-map.json` is for you only.
4. **Adjudicate (Claude).** Do not vote and do not average. For each disagreement, decide with evidence: read the cited
   file, run the test/command, check the source. A claim that survives a real check wins; "three models agreed" is not evidence.
5. **Synthesize.** Optionally `-Roles "synthesizer:opencode"` over the proposals to get agreement / disagreement / next checks.
   Then write the answer yourself, labelled with: what was verified, what is still uncertain, which checks remain.
6. **Pre-mortem (high stakes only).** One more round: `skeptic` gets only your final plan and must describe how it fails in
   6 months. Fix or accept each failure mode explicitly.

## Orca IDE patterns, mapped to this skill
| Orca idea | Here |
|---|---|
| Same prompt to N agents, each in its own worktree, compare, merge winner | `panel -Mode write -Isolate <slug> -Roles "quick:codex,quick:opencode,quick:agy"`; the board shows diff stats; you diff, test, then merge ONE branch yourself |
| Status board across agents | `board.md` in the run dir; also report one line per round to the user |
| Line-level feedback to an agent | resume the same conversation: `-ConversationId <id>` (agy / opencode) with a short fix list (file:line + what is wrong) |
| Usage / quota tracking | quota preflight skips pools under 3% (warns under 15%); `agy usage` for detail |
| Worktree per task | `-Isolate` on every writer; readers share the checkout |

## Rules that keep it honest
- Writers and their reviewers are different model families. Never let the proposer also be the only critic.
- Diversity beats count: 3 different families > 5 copies of one.
- Cap: <= 3 paid helpers and <= 5 free helpers in flight (panel only enforces `-MaxParallel` <= 5 in total, so keep paid entries to 3 yourself).
- A panel is advice. You verify before you act; a unanimous wrong answer is still wrong.
- Never put secrets or private data in a task file. Helpers send prompts to third-party providers.
- If helpers disagree and a cheap check can settle it, run the check instead of another round.
