#!/usr/bin/env bash
# panel.sh - run several helper agents in PARALLEL on one task and collect a board (Orca-style fan-out + team reasoning).
# macOS / Linux twin of panel.ps1.
#
#   Diverge  : panel.sh -f task.md -r "proposer:agy,proposer:codex,proposer:opencode"
#   Critique : panel.sh -c <rundir> -r "skeptic:opencode,methodologist:codex"      (blind: answers anonymised + shuffled)
#   Race     : panel.sh -f task.md -m write -I feat -d <repo> -r "quick:codex,quick:opencode,quick:agy"
#              (one git worktree per entry: agent/<cli>/feat-<entry>; compare the diffs, merge the winner yourself)
#
# Options: -t TASK_TEXT | -f TASK_FILE | -r ROLES | -d DIR | -m read|write | -I SLUG | -c CRITIQUE_DIR
#          -s STRATEGY | -o OUT_DIR | -P MAX_PARALLEL (default 3, cap 5) | -T TIMEOUT_SEC | -N (skip quota preflight)
# Entry syntax: role[:agent[@model]]   agent = auto|agy|codex|opencode. Roles live in ../roles/*.md.
# Exit: 0 at least one entry succeeded, 3 none succeeded, 2 bad usage. board.md in the run dir summarises everything.
set +u
HERE=$(cd "$(dirname "$0")" && pwd)
SKILL_ROOT=$(cd "$HERE/.." && pwd)
DELEGATE="$HERE/delegate.sh"

TASK="" TASK_FILE="" ROLES="proposer:opencode,skeptic:opencode" DIR=$PWD MODE=read ISOLATE="" CRITIQUE=""
STRATEGY="" OUT="" MAXPAR=3 TIMEOUT=600 NOPREFLIGHT=0
while getopts "t:f:r:d:m:I:c:s:o:P:T:N" o; do
  case $o in
    t) TASK=$OPTARG;; f) TASK_FILE=$OPTARG;; r) ROLES=$OPTARG;; d) DIR=$OPTARG;; m) MODE=$OPTARG;;
    I) ISOLATE=$OPTARG;; c) CRITIQUE=$OPTARG;; s) STRATEGY=$OPTARG;; o) OUT=$OPTARG;; P) MAXPAR=$OPTARG;; T) TIMEOUT=$OPTARG;; N) NOPREFLIGHT=1;;
    *) exit 2;;
  esac
done
case $MODE in read|write) ;; *) echo "[panel] bad -m (read|write)" >&2; exit 2;; esac
[ "$MAXPAR" -lt 1 ] 2>/dev/null && MAXPAR=1
[ "$MAXPAR" -gt 5 ] 2>/dev/null && MAXPAR=5

TASK_TEXT="$TASK"
if [ -n "$TASK_FILE" ]; then
  [ -f "$TASK_FILE" ] || { echo "[panel] task file not found: $TASK_FILE" >&2; exit 2; }
  TASK_TEXT="$(cat "$TASK_FILE")"; [ -n "$TASK" ] && TASK_TEXT="$TASK_TEXT"$'\n\n'"$TASK"
fi
ANSWERS=()
if [ -n "$CRITIQUE" ]; then
  [ -d "$CRITIQUE" ] || { echo "[panel] critique dir not found: $CRITIQUE" >&2; exit 2; }
  [ -z "$TASK_TEXT" ] && [ -f "$CRITIQUE/task.md" ] && TASK_TEXT="$(cat "$CRITIQUE/task.md")"
  while IFS= read -r f; do ANSWERS+=("$f"); done < <(ls "$CRITIQUE"/*.out.md 2>/dev/null | sort)
  [ ${#ANSWERS[@]} -gt 0 ] || { echo "[panel] no *.out.md in the critique dir" >&2; exit 2; }
fi
[ -n "$TASK_TEXT" ] || { echo "[panel] need -t TASK or -f TASK_FILE" >&2; exit 2; }

[ -z "$OUT" ] && OUT="${TMPDIR:-/tmp}/agent-connector/runs/$(date +%Y%m%d-%H%M%S)-$$$([ -n "$CRITIQUE" ] && echo -critique)"
mkdir -p "$OUT"
printf '%s' "$TASK_TEXT" > "$OUT/task.md"

# Blind critique material: anonymise + shuffle (critics never see who wrote what).
CRIT_BLOCK=""
if [ -n "$CRITIQUE" ]; then
  shuf_cmd() { if command -v shuf >/dev/null 2>&1; then shuf; else awk 'BEGIN{srand()}{print rand()"\t"$0}' | sort -k1,1n | cut -f2-; fi; }
  n=0; : > "$OUT/anon-map.json"; echo "{" > "$OUT/anon-map.json"
  while IFS= read -r f; do
    n=$((n+1))
    CRIT_BLOCK="$CRIT_BLOCK=== Answer $n ==="$'\n'"$(cat "$f")"$'\n\n'
    [ $n -gt 1 ] && echo "," >> "$OUT/anon-map.json"
    printf '  "Answer %s": "%s"' "$n" "$(basename "$f")" >> "$OUT/anon-map.json"
  done < <(printf '%s\n' "${ANSWERS[@]}" | shuf_cmd)
  printf '\n}\n' >> "$OUT/anon-map.json"
fi

# Parse entries
NAMES=() EROLE=() EAGENT=() EMODEL=()
declare_count() { local c=0 x; for x in "${NAMES[@]}"; do case $x in "$1"|"$1"-*) c=$((c+1));; esac; done; echo $c; }
IFS=',' read -r -a SPECS <<< "$ROLES"
for spec in "${SPECS[@]}"; do
  spec=$(echo "$spec" | xargs)
  [ -n "$spec" ] || continue
  role=${spec%%:*}; agent=auto; model=""
  if [ "$spec" != "$role" ]; then rest=${spec#*:}; agent=${rest%%@*}; [ "$rest" != "$agent" ] && model=${rest#*@}; fi
  case $role in *[!a-z0-9_-]*) echo "[panel] bad role '$role'" >&2; exit 2;; esac
  [ -f "$SKILL_ROOT/roles/$role.md" ] || { echo "[panel] unknown role '$role'" >&2; exit 2; }
  case $agent in auto|agy|codex|opencode) ;; *) echo "[panel] bad agent '$agent'" >&2; exit 2;; esac
  c=$(declare_count "$role"); name=$role; [ "$c" -gt 0 ] && name="$role-$((c+1))"
  NAMES+=("$name"); EROLE+=("$role"); EAGENT+=("$agent"); EMODEL+=("$model")
done
[ ${#NAMES[@]} -gt 0 ] || { echo "[panel] no entries" >&2; exit 2; }

# Quota preflight for entries that name agy or codex explicitly (auto entries are checked by the router).
ESKIP=()
QJS="$HERE/quota.mjs"
for i in "${!NAMES[@]}"; do
  ESKIP[$i]=""
  [ "$NOPREFLIGHT" = 1 ] && continue
  command -v node >/dev/null 2>&1 && [ -f "$QJS" ] || continue
  ag=${EAGENT[$i]}; [ "$ag" = agy ] || [ "$ag" = codex ] || continue
  qm=${EMODEL[$i]}
  if [ -z "$qm" ]; then [ "$ag" = agy ] && qm=${DELEGATE_AGY_MODEL:-gemini-4-hydrogen-high} || qm=${DELEGATE_CODEX_MODEL:-gpt-6-luna}; fi
  o=$(node "$QJS" --check "$ag:$qm" 2>/dev/null); rc=$?
  if [ $rc -eq 11 ]; then ESKIP[$i]=${o#*: }; echo "[panel] ${NAMES[$i]} ($ag) skipped, quota exhausted: ${ESKIP[$i]}" >&2
  elif [ $rc -eq 10 ]; then echo "[panel] ${NAMES[$i]} ($ag) quota low: ${o#*: }" >&2; fi
done

make_brief() { # $1 = entry name
  local f="$OUT/$1.brief.md"
  if [ -n "$CRITIQUE" ]; then
    { echo "The original task was:"; echo "$TASK_TEXT"; echo
      echo "Below are anonymous answers from independent solvers. You do not know who wrote them. Judge them on evidence, not on style or order."
      echo 'Use your role. Reference answers as "Answer N". Be concrete; <= 30 lines.'; echo
      printf '%s' "$CRIT_BLOCK"; } > "$f"
  else
    { printf '%s\n' "$TASK_TEXT"; echo; echo "Work independently; other agents get the same task. Be concise (<= 30 lines)."; } > "$f"
  fi
  echo "$f"
}

GUARD=0; PRE=""
if [ -n "$ISOLATE" ] && [ "$MODE" != read ]; then GUARD=1; PRE=$(git -C "$DIR" status --porcelain 2>/dev/null); fi

start_entry() { # $1 = index
  local i=$1 name=${NAMES[$1]} brief
  brief=$(make_brief "$name")
  local args=(-r "${EROLE[$i]}" -f "$brief" -O "$OUT/$name.out.md" -d "$DIR" -m "$MODE" -T "$TIMEOUT")
  [ "${EAGENT[$i]}" != auto ] && args+=(-a "${EAGENT[$i]}")
  [ -n "${EMODEL[$i]}" ] && args+=(-M "${EMODEL[$i]}")
  [ -n "$STRATEGY" ] && args+=(-s "$STRATEGY")
  [ "$NOPREFLIGHT" = 1 ] && args+=(-N)
  [ "$GUARD" = 1 ] && args+=(-I "$ISOLATE-$name")
  bash "$DELEGATE" "${args[@]}" >"$OUT/$name.log" 2>"$OUT/$name.err" &
  PIDS[$i]=$!
  echo "[panel] started $name (${EAGENT[$i]}${EMODEL[$i]:+@${EMODEL[$i]}})" >&2
}

PIDS=() CODES=()
next=0; total=${#NAMES[@]}
running_count() { local c=0 p; for p in "${PIDS[@]}"; do [ -n "$p" ] && kill -0 "$p" 2>/dev/null && c=$((c+1)); done; echo $c; }
while [ $next -lt $total ] || [ "$(running_count)" -gt 0 ]; do
  while [ $next -lt $total ] && [ "$(running_count)" -lt "$MAXPAR" ]; do [ -z "${ESKIP[$next]}" ] && start_entry $next; next=$((next+1)); done
  sleep 1
done
for i in "${!NAMES[@]}"; do if [ -n "${ESKIP[$i]}" ]; then CODES[$i]=99; else wait "${PIDS[$i]}"; CODES[$i]=$?; fi; done

# Board
ok=0; ROWS=""
for i in "${!NAMES[@]}"; do
  name=${NAMES[$i]}; code=${CODES[$i]}
  head=$(head -n 1 "$OUT/$name.log" 2>/dev/null)
  ag=$(printf '%s' "$head" | sed -n 's/.*\[agent=\([^] ]*\)\].*/\1/p')
  mo=$(printf '%s' "$head" | sed -n 's/.*model=\([^ ]*\).*/\1/p')
  tm=$(printf '%s' "$head" | sed -n 's/.*time=\([0-9]*\)s.*/\1/p')
  wt=$(printf '%s' "$head" | sed -n 's/.*wt=\([^ ]*\).*/\1/p')
  case $code in 0) st=ok; ok=$((ok+1));; 99) st=QUOTA-SKIP;; 3) st=no-agent;; 4) st=BLOCKED;; 5) st=QUESTION;; *) st="exit$code";; esac
  diff=""; [ "$code" = 99 ] && diff=${ESKIP[$i]}
  if [ -n "$wt" ] && [ -d "$wt" ]; then git -C "$wt" add -N . 2>/dev/null; cur_br=$(git -C "$wt" rev-parse --abbrev-ref HEAD 2>/dev/null); base_ref=$(git -C "$wt" config --get "branch.$cur_br.agentconnectorbase" 2>/dev/null); diff=$(git -C "$wt" diff --stat "${base_ref:-HEAD}" 2>/dev/null | tail -n 1); [ -z "$diff" ] && diff="no tracked changes"; fi
  chars=""; [ -f "$OUT/$name.out.md" ] && chars=$(wc -c < "$OUT/$name.out.md" | tr -d ' ')
  [ "$code" = 99 ] && { ag=${EAGENT[$i]}; mo=${EMODEL[$i]}; }
  ROWS="$ROWS| $name | $ag | $mo | $st | $tm | $chars | $wt | $diff |"$'\n'
done
{
  echo "# Panel board"; echo
  echo "run: \`$OUT\`  mode: $MODE  entries: $total  ok: $ok"; echo
  echo "| entry | agent | model | status | s | chars | worktree | diff |"
  echo "|---|---|---|---|---|---|---|---|"
  printf '%s' "$ROWS"
  if [ "$GUARD" = 1 ]; then
    POST=$(git -C "$DIR" status --porcelain 2>/dev/null)
    [ "$POST" != "$PRE" ] && { echo; echo "**WARNING: the main checkout changed during isolated runs (a helper wrote outside its worktree). Inspect \`git -C \"$DIR\" status\` before merging anything.**"; }
  fi
  echo; echo 'Outputs: `<entry>.out.md`; logs: `<entry>.log` / `.err`.'
  [ -n "$CRITIQUE" ] && echo 'Anonymisation key (for you only, never show critics): `anon-map.json`'
} | tee "$OUT/board.md"
[ "$ok" -gt 0 ] && exit 0 || exit 3
