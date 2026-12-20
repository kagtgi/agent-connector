#!/usr/bin/env bash
# wt.sh - one git worktree per writer agent (Orca-style isolation), usable by ANY CLI.
#   wt.sh new    <task> [cli] [repo] [base]
#   wt.sh list   [repo]
#   wt.sh diff   <task> [cli] [repo] [base]
#   wt.sh remove <task> [cli] [repo] [--force]
# Branch: agent/<cli>/<task>   Path: <repo>.wt/<cli>-<task>   Prints the path on stdout for `new`.
set -euo pipefail
die() { echo "[wt] $*" >&2; exit 2; }
act="${1:-}"; [ -n "$act" ] || die "usage: wt.sh new|list|diff|remove ..."
if [ "$act" = list ]; then repo="${2:-$PWD}"; git -C "$repo" worktree list --porcelain | grep -E '^(worktree|branch) '; exit 0; fi
task="${2:-}"; cli="${3:-agent}"; repo="${4:-$PWD}"; base="${5:-HEAD}"
[[ "$task" =~ ^[a-z0-9][a-z0-9._-]{0,40}$ ]] || die "task must be a short slug [a-z0-9._-]"
[[ "$cli"  =~ ^[a-z0-9][a-z0-9._-]{0,20}$ ]] || die "cli must be a short slug"
top="$(git -C "$repo" rev-parse --show-toplevel 2>/dev/null)" || die "not a git repository: $repo"
branch="agent/$cli/$task"; path="${top}.wt/${cli}-${task}"
case "$act" in
  new)
    [ ! -e "$path" ] || die "already exists: $path"
    git -C "$top" rev-parse --verify --quiet "refs/heads/$branch" >/dev/null && die "branch exists: $branch"
    mkdir -p "$(dirname "$path")"
    git -C "$top" worktree add -b "$branch" "$path" "$base" >&2
    base_sha=$(git -C "$top" rev-parse --verify "$base" 2>/dev/null) && git -C "$top" config "branch.$branch.agentconnectorbase" "$base_sha"
    echo "$path" ;;
  diff)
    [ -d "$path" ] || die "no such worktree: $path"
    git -C "$path" add -N . 2>/dev/null || true
    cur_br=$(git -C "$path" rev-parse --abbrev-ref HEAD 2>/dev/null)
    mb=$(git -C "$path" config --get "branch.$cur_br.agentconnectorbase" 2>/dev/null)
    [ -n "$mb" ] || mb="$(git -C "$path" merge-base HEAD "$base" 2>/dev/null || echo "$base")"
    git -C "$path" diff "$mb" ;;
  remove)
    [ -d "$path" ] || die "no such worktree: $path"
    if [ -n "$(git -C "$path" status --porcelain)" ] && [ "${5:-}" != "--force" ] && [ "${4:-}" != "--force" ]; then
      die "worktree has uncommitted changes (review/merge first, or pass --force)"; fi
    git -C "$top" worktree remove "$path" ${5:+--force}
    git -C "$top" branch -d "$branch" || true
    echo "removed $path" ;;
  *) die "unknown action: $act" ;;
esac
