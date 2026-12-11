# Scientific research workflow (helpers do legwork; Claude owns judgment and verification)

Hard rules
- **Never fabricate.** No invented authors, titles, DOIs, numbers, p-values or results. Helper-suggested references are
  UNVERIFIED until you confirm the DOI/PMID/arXiv id with the `paper-lookup` skill. Unverifiable -> drop or say "unverified".
- Helpers never launch long, GPU, cluster or data-destroying jobs, and never modify raw data. Claude (with the user) runs experiments.
- Keep an **evidence ledger**: every claim -> source (verified citation, file:line, or command + output). No ledger row, no claim.
- Separate *exploratory* from *confirmatory* findings, and say which each is.

## Stages
1. **Question.** Restate as a falsifiable question: population, intervention/exposure, comparator, outcome, timeframe.
   Ask the user via AskUserQuestion when the construct, metric or population is ambiguous.
2. **Literature.** Use `paper-lookup` (search + DOI/BibTeX verification) and `literature-review` (synthesis). Optionally
   `-Role librarian` to propose queries and sub-questions. Synthesize themes and contradictions, not paper-by-paper lists.
3. **Hypotheses.** `-Role proposer` x3 (different families) -> competing hypotheses, each with falsifiers. Keep a hypothesis log
   (hypothesis, prediction, test, status). Include at least one null/boring explanation.
4. **Design.** `-Role methodologist` audits: confounders, selection bias, leakage (train/test, temporal, group), unit of analysis,
   power / sample size, multiple comparisons, metric and baseline choice, pre-registration of the primary analysis.
5. **Run.** Claude or the user executes. Helpers may write analysis code in an isolated worktree (`-Isolate`), never run it on
   the only copy of the data. Record seeds, versions, commands (reproducibility block).
6. **Analyze.** Use the `statistical-analysis` skill for test choice, assumptions, effect sizes with intervals, power.
   `-Role replicator` (a different family from the author) recomputes the headline numbers from the files, not from the summary.
7. **Critique.** Blind panel: `skeptic` + `methodologist` over the draft conclusions (team-reasoning.md, step 3). Fix or
   downgrade every claim the evidence does not carry; add limitations.
8. **Report.** Claim -> evidence table, effect sizes with CIs, what would change the conclusion, limitations, reproducibility
   block (commit, data version, environment, commands). Figures via `paper-visualization`; writing via `research-paper-writing`.

## Quick checklists
- Causal wording needs a design that supports it (randomisation, natural experiment, adjusted observational + sensitivity analysis).
- p-values never stand alone: report effect size, interval, n, test, and the number of comparisons.
- ML: split by the right unit (patient/site/time), tune only on validation, report baselines and seeds, check label leakage.
- "Replicated" means independently recomputed from raw inputs, not re-read from the same table.
