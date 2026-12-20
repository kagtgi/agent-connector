#!/usr/bin/env bash
# agent-connector router v2.4.0 for macOS / Linux (Windows: use delegate.ps1).
# Usage: delegate.sh [-a auto|agy|codex|opencode] [-P fast|balanced|deep|code|review|claude-agy|free]
#                    [-m read|write|turbo] [-d DIR] [-M MODEL] [-E low|medium|high|xhigh]
#                    [-C CONV_ID] [-R] [-W] [-I TASK_SLUG] [-G OPENCODE_AGENT] [-O OUT_FILE] [-L MAX_CHARS] [-T TIMEOUT_SEC]
#                    [-f PROMPT_FILE] [-A ANSWERS] [-r ROLE] [-s STRATEGY] [-N no-preflight] [-S] [-X] -p "PROMPT"
# Exit: 0 ok | 2 bad args | 3 no agent answered | 4 permission blocked | 5 helper asked a QUESTION
set +u  # macOS bash 3.2: empty arrays break under set -u

AGENT=auto PROFILE="" MODE=read DIR=$PWD MODEL="" EFFORT="" SKIP=0 PROMPT="" PROMPT_FILE=""
ANSWERS="" RESUME=0 CONV_ID="" WORKTREE=0 OUT_FILE="" MAX_CHARS=16000 TIMEOUT=600 RAW=0
ISOLATE="" OCAGENT="" ISODIR=""

ROLE="" STRATEGY="" NOPREFLIGHT=0
while getopts "a:P:m:d:M:E:p:f:A:C:O:L:T:I:G:r:s:SRWXN" o; do
  case $o in
    a) AGENT=$OPTARG;;
    P) PROFILE=$OPTARG;;
    m) MODE=$OPTARG;;
    d) DIR=$OPTARG;;
    M) MODEL=$OPTARG;;
    E) EFFORT=$OPTARG;;
    p) PROMPT=$OPTARG;;
    f) PROMPT_FILE=$OPTARG;;
    A) ANSWERS=$OPTARG;;
    C) CONV_ID=$OPTARG;;
    O) OUT_FILE=$OPTARG;;
    L) MAX_CHARS=$OPTARG;;
    T) TIMEOUT=$OPTARG;;
    S) SKIP=1;;
    R) RESUME=1;;
    W) WORKTREE=1;;
    I) ISOLATE=$OPTARG;;
    G) OCAGENT=$OPTARG;;
    X) RAW=1;;
    r) ROLE=$OPTARG;;
    s) STRATEGY=$OPTARG;;
    N) NOPREFLIGHT=1;;
    *) exit 2;;
  esac
done

if [ -n "$PROMPT_FILE" ]; then
  [ -f "$PROMPT_FILE" ] || { echo "[delegate] PromptFile not found: $PROMPT_FILE" >&2; exit 2; }
  FILE_PROMPT=$(cat "$PROMPT_FILE")
  if [ -n "$PROMPT" ]; then PROMPT="$PROMPT"$'\n\n'"$FILE_PROMPT"; else PROMPT="$FILE_PROMPT"; fi
fi
[ -n "$PROMPT" ] || { echo "missing -p PROMPT or -f PROMPT_FILE" >&2; exit 2; }
[ -d "$DIR" ] || { echo "Dir not found: $DIR" >&2; exit 2; }
case $MODE in read|write|turbo) ;; *) echo "bad mode: $MODE" >&2; exit 2;; esac

if [ -n "$ROLE" ]; then case $ROLE in *[!a-z0-9_-]*) echo "[delegate] bad -r role '$ROLE'" >&2; exit 2;; esac; [ -f "$(dirname "$0")/../roles/$ROLE.md" ] || { echo "[delegate] unknown -r role '$ROLE'" >&2; exit 2; }; fi
if [ -n "$STRATEGY" ]; then case $STRATEGY in *[!a-z0-9_-]*) echo "[delegate] bad -s strategy '$STRATEGY'" >&2; exit 2;; esac; fi
# -I <slug>: give this writer its own git worktree (agent/<cli>/<slug>) for ANY agent; DIR becomes that worktree.
if [ -n "$ISOLATE" ]; then
  if [ "$MODE" = read ]; then echo "[delegate] -I ignored in read mode (readers share the checkout)" >&2
  else
    cli_slug=$AGENT; [ "$AGENT" = auto ] && cli_slug=${PROFILE:-agent}
    ISODIR=$(bash "$(dirname "$0")/wt.sh" new "$ISOLATE" "$cli_slug" "$DIR") || { echo "[delegate] worktree creation failed" >&2; exit 2; }
    DIR=$ISODIR; echo "[progress] isolated worktree: $DIR" >&2
  fi
fi

AGY_MODEL=${DELEGATE_AGY_MODEL:-gemini-4-hydrogen-high}
CODEX_MODEL=${DELEGATE_CODEX_MODEL:-gpt-6-luna}
OPENCODE_MODEL=${DELEGATE_OPENCODE_MODEL:-opencode/deepseek-v4.1-flash-free}

QUOTA_RX='quota|rate.?limit|429|resource.?exhausted|usage limit|too many requests|not logged in|unauthorized|login required|credit|at capacity|ECONNRESET|model_not_in_accessible_catalog|IneligibleTierError|overloaded|503|529'
HARD_QUOTA_RX='quota|usage limit|rate.?limit|\b429\b|resource.?exhausted|too many requests|limit (reached|exceeded)|hit your .{0,20}limit|credits? (exhausted|depleted)'
BLOCKED_RX='\bauto-denied\b|cannot prompt for (approval|permission)|tool (call|use|execution) (was )?(denied|blocked)|permission denied by (policy|sandbox|mode)|blocked by (sandbox|approval|permission) policy|requires? (user |interactive )?approval to (run|execute|edit|write)'

# Roles (../roles/*.md) and Orca-2 style strategies (../strategies.txt), shared with delegate.ps1
SKILL_ROOT=$(cd "$(dirname "$0")/.." && pwd)
role_field() { # role_field NAME description|body
  local f="$SKILL_ROOT/roles/$1.md"; [ -f "$f" ] || return 1
  if [ "$2" = description ]; then awk '/^---[[:space:]]*$/{n++; next} n==1 && /^description:/{sub(/^description:[[:space:]]*/,""); print; exit}' "$f"
  else awk '/^---[[:space:]]*$/{n++; next} n>=2{print}' "$f"; fi
}
json_str() { printf '%s' "$1" | awk 'BEGIN{ORS=""} {gsub(/\\/,"\\\\"); gsub(/"/,"\\\""); gsub(/\t/,"\\t"); gsub(/\r/,""); if (NR>1) printf "\\n"; printf "%s",$0}'; }
if [ -n "$STRATEGY" ]; then
  sline=$(grep -m1 "^$STRATEGY|" "$SKILL_ROOT/strategies.txt") || { echo "[delegate] unknown -s strategy '$STRATEGY'" >&2; exit 2; }
  PROMPT="STRATEGY ($STRATEGY): ${sline#*|}"$'\n\n'"$PROMPT"
fi
if [ -n "$ROLE" ]; then
  rbody=$(role_field "$ROLE" body) || { echo "[delegate] unknown -r role '$ROLE'" >&2; exit 2; }
  PROMPT="$rbody"$'\n\n[task]\n'"$PROMPT"
fi
# Git Bash on Windows may leave PWD pointing at the caller's dir; Bun/Node CLIs prefer it over the real cwd.
unset OLDPWD

if [ "$RAW" = 1 ]; then
  FULL_PROMPT="$PROMPT"
else
  PROTO=$(cat "$(dirname "$0")/protocol.txt")
  FULL_PROMPT="$PROTO"$'\n'"$PROMPT"
fi
[ -n "$ANSWERS" ] && FULL_PROMPT="$FULL_PROMPT"$'\n\nClarifications (authoritative answers to your earlier questions):\n'"$ANSWERS"

say() { echo "[progress] $*" >&2; }

find_agy() {
  local c
  for c in "$(command -v agy 2>/dev/null)" "$HOME/.local/bin/agy" /opt/homebrew/bin/agy /usr/local/bin/agy; do
    [ -n "$c" ] && [ -x "$c" ] || continue
    "$c" --help 2>&1 | grep -q -- '--print' && "$c" --help 2>&1 | grep -q -- '--mode' && { echo "$c"; return 0; }
  done
  return 1
}

# python3 may be a Microsoft Store stub on Windows (command -v succeeds, running fails): really run it.
have_py() { command -v python3 >/dev/null 2>&1 && python3 -c "import sys" >/dev/null 2>&1; }

parse_agy_json() {
  if have_py; then
    python3 -c '
import json, sys
try:
    d = json.load(sys.stdin)
    print(d.get("conversation_id", ""))
    print(d.get("response", ""), end="")
except Exception:
    sys.exit(1)
'
  elif command -v node >/dev/null 2>&1; then
    node -e '
let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{const d=JSON.parse(s);process.stdout.write((d.conversation_id||"")+"\n"+(d.response||""));}catch(e){process.exit(1)}})'
  else
    return 1
  fi
}

parse_opencode_json() {
  if have_py; then
    python3 -c '
import json, sys
conv = ""
chunks = []
errs = []
for line in sys.stdin:
    line = line.strip()
    if not line.startswith("{"): continue
    try:
        ev = json.loads(line)
    except Exception:
        continue
    if not conv and ev.get("sessionID"):
        conv = str(ev["sessionID"])
    t = ev.get("type")
    if t == "text" and isinstance(ev.get("part"), dict) and ev["part"].get("text") is not None:
        chunks.append(str(ev["part"]["text"]))
    elif t == "error":
        errs.append(json.dumps(ev))
if errs:
    print("\n".join(errs), file=sys.stderr)
    sys.exit(2)
print(conv)
print("".join(chunks), end="")
'
  elif command -v node >/dev/null 2>&1; then
    node -e '
let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{let conv="",out=[],errs=[];
for(const l of s.split(/\r?\n/)){const t=l.trim();if(!t.startsWith("{"))continue;let ev;try{ev=JSON.parse(t)}catch(e){continue}
if(!conv&&ev.sessionID)conv=String(ev.sessionID);
if(ev.type==="text"&&ev.part&&ev.part.text!=null)out.push(String(ev.part.text));
else if(ev.type==="error")errs.push(JSON.stringify(ev));}
if(errs.length){console.error(errs.join("\n"));process.exit(2)}
process.stdout.write(conv+"\n"+out.join(""));})'
  else
    return 1
  fi
}

STEP_CONV=""
STEP_OUT=""

# Quota preflight (agy + codex): scripts/quota.mjs reads live quota (agy usage --json, codex app-server rate limits).
#   exhausted (< 3% left in any enabled window, or runtime cooldown) -> step skipped; low (< 15%) -> warn and go on;
#   unknown (no node, no data) -> go on. -N disables. Without node, agy falls back to the rounded text from `agy usage`.
QUOTA_JS="$(dirname "$0")/quota.mjs"
HAVE_NODE=0; command -v node >/dev/null 2>&1 && [ -f "$QUOTA_JS" ] && HAVE_NODE=1
QUOTA_SKIPS=""
# sets QSTATE (ok|low|exhausted|unknown) and QREASON
quota_state() {
  local agent="$1" model="$2" out rc exe pool txt
  QSTATE=unknown; QREASON=""
  [ "$agent" = opencode ] && { QSTATE=ok; return 0; }
  if [ "$HAVE_NODE" = 1 ]; then
    exe=""; [ "$agent" = agy ] && exe=$(find_agy 2>/dev/null)
    if [ -n "$exe" ]; then out=$(node "$QUOTA_JS" --check "$agent:$model" --agy "$exe" 2>/dev/null); else out=$(node "$QUOTA_JS" --check "$agent:$model" 2>/dev/null); fi
    rc=$?
    case $rc in 0) QSTATE=ok;; 10) QSTATE=low;; 11) QSTATE=exhausted;; *) QSTATE=unknown;; esac
    QREASON=${out#*: }
    return 0
  fi
  if [ "$agent" = agy ]; then
    exe=$(find_agy 2>/dev/null) || return 0
    case $model in gemini*) pool="Gemini Models";; claude*|gpt*) pool="Claude and GPT models";; *) return 0;; esac
    txt=$("$exe" usage 2>&1)
    if printf '%s\n' "$txt" | grep "^$pool" | grep -Eq '(Weekly|Five Hour) Limit Remaining[[:space:]]+0%'; then QSTATE=exhausted; QREASON="$pool at 0% (install node for exact numbers)"; fi
  fi
  return 0
}
quota_cooldown() { [ "$HAVE_NODE" = 1 ] && node "$QUOTA_JS" --mark "$1:$2" >/dev/null 2>&1; return 0; }

run_agy() {
  local m="$1" eff="$2" exe mode err_tmp out_tmp prompt_tmp prompt_dir send_prompt
  exe=$(find_agy) || { echo "[agy] real Antigravity CLI not installed" >&2; return 127; }
  case $MODE in write) mode=accept-edits;; turbo) mode=auto;; *) mode=plan;; esac
  local args=(--model "$m" --mode "$mode" --disable-slash-commands --output-format json --print-timeout "${TIMEOUT}s")
  [ -n "$eff" ] && args+=(--effort "$eff")
  [ "$SKIP" = 1 ] && args+=(--dangerously-skip-permissions)
  if [ -n "$CONV_ID" ]; then args+=(--conversation "$CONV_ID")
  elif [ "$RESUME" = 1 ]; then args+=(--continue); fi

  prompt_tmp=""
  send_prompt="$FULL_PROMPT"
  if [ "${#FULL_PROMPT}" -gt 24000 ]; then
    prompt_dir=$(mktemp -d "${TMPDIR:-/tmp}/delegate-prompt.XXXXXX")
    prompt_tmp="$prompt_dir/task.txt"
    printf '%s' "$FULL_PROMPT" > "$prompt_tmp"
    args+=(--add-dir "$prompt_dir")
    send_prompt="Read the full task instructions in \"$prompt_tmp\" and execute them exactly."
  fi

  out_tmp=$(mktemp); err_tmp=$(mktemp)
  ( cd "$DIR" && "$exe" "${args[@]}" -p "$send_prompt" ) >"$out_tmp" 2>"$err_tmp"
  local rc=$?
  [ -n "$prompt_tmp" ] && rm -rf "$(dirname "$prompt_tmp")"

  STEP_CONV=""
  if [ $rc -eq 0 ] && parsed=$(parse_agy_json < "$out_tmp"); then
    STEP_CONV=$(printf '%s\n' "$parsed" | head -n 1)
    STEP_OUT=$(printf '%s\n' "$parsed" | tail -n +2)
    rm -f "$out_tmp" "$err_tmp"
    [ -n "$STEP_OUT" ] && return 0
    return 1
  fi
  STEP_OUT=$(cat "$out_tmp" "$err_tmp")
  rm -f "$out_tmp" "$err_tmp"
  [ $rc -eq 0 ] && [ -n "$STEP_OUT" ] && return 0
  return $(( rc > 0 ? rc : 1 ))
}

run_codex() {
  command -v codex >/dev/null 2>&1 || return 127
  local m="$1" eff="$2" sb=workspace-write tmp log_tmp
  [ "$MODE" = read ] && sb=read-only
  local args=(exec -m "$m" -s "$sb" -C "$DIR" --skip-git-repo-check --ephemeral -c 'notify=[]')
  [ -n "$eff" ] && args+=(-c "model_reasoning_effort=$eff")
  [ "$WORKTREE" = 1 ] && args+=(--worktree)
  [ "$MODE" = turbo ] && args+=(--approve-for-me)
  [ "$SKIP" = 1 ] && args+=(--dangerously-bypass-approvals-and-sandbox)

  tmp=$(mktemp); log_tmp=$(mktemp)
  printf '%s' "$FULL_PROMPT" | codex "${args[@]}" -o "$tmp" - >"$log_tmp" 2>&1
  local rc=$?
  STEP_CONV=""
  if [ $rc -eq 0 ] && [ -s "$tmp" ]; then
    STEP_OUT=$(cat "$tmp"); rm -f "$tmp" "$log_tmp"; return 0
  fi
  STEP_OUT=$(cat "$log_tmp"); rm -f "$tmp" "$log_tmp"; return 1
}

run_opencode() {
  command -v opencode >/dev/null 2>&1 || return 127
  local m="$1" out_tmp err_tmp
  local args=(run --standalone --format json -m "$m")
  [ "$MODE" != read ] && args+=(--auto)
  [ -n "$OCAGENT" ] && args+=(--agent "$OCAGENT")
  if [ -n "$CONV_ID" ]; then args+=(--session "$CONV_ID")
  elif [ "$RESUME" = 1 ]; then args+=(--continue); fi

  # Built-in roles are injected inline (OPENCODE_CONFIG_CONTENT) so the user's opencode config is never touched.
  local rdesc rbody2 perm
  if [ -n "$OCAGENT" ] && rdesc=$(role_field "$OCAGENT" description) && rbody2=$(role_field "$OCAGENT" body); then
    perm=""
    [ "$MODE" = read ] && perm=',"permission":{"edit":"deny","bash":{"*":"deny","git status*":"allow","git diff*":"allow","git log*":"allow","git show*":"allow"}}'
    export OPENCODE_CONFIG_CONTENT="{\"agent\":{\"$OCAGENT\":{\"description\":\"$(json_str "$rdesc")\",\"mode\":\"subagent\",\"model\":\"$m\",\"prompt\":\"$(json_str "$rbody2")\"$perm}}}"
  fi

  out_tmp=$(mktemp); err_tmp=$(mktemp)
  ( cd "$DIR" && printf '%s' "$FULL_PROMPT" | opencode "${args[@]}" ) >"$out_tmp" 2>"$err_tmp"
  local rc=$?
  STEP_CONV=""
  if [ $rc -eq 0 ] && parsed=$(parse_opencode_json < "$out_tmp" 2>>"$err_tmp"); then
    STEP_CONV=$(printf '%s\n' "$parsed" | head -n 1)
    STEP_OUT=$(printf '%s\n' "$parsed" | tail -n +2)
    rm -f "$out_tmp" "$err_tmp"
    [ -n "$STEP_OUT" ] && return 0
    return 1
  fi
  STEP_OUT=$(cat "$err_tmp" "$out_tmp")
  rm -f "$out_tmp" "$err_tmp"
  return 1
}

# Build step list as "agent|model|effort" lines
PLAN=()
if [ "$AGENT" != auto ]; then
  PLAN=("$AGENT|$MODEL|$EFFORT")
elif [ -n "$PROFILE" ]; then
  case $PROFILE in
    fast)
      PLAN=("agy|gemini-4-hydrogen-high|$EFFORT" "opencode|$OPENCODE_MODEL|" "codex|$CODEX_MODEL|${EFFORT:-low}") ;;
    balanced)
      PLAN=("agy|gemini-4-carbon-high|$EFFORT" "agy|gemini-4-hydrogen-high|$EFFORT" "codex|$CODEX_MODEL|${EFFORT:-medium}" "opencode|$OPENCODE_MODEL|") ;;
    deep)
      PLAN=("agy|gemini-4-neon-high|$EFFORT" "agy|claude-opus-5-5-high|$EFFORT" "codex|$CODEX_MODEL|${EFFORT:-high}") ;;
    code)
      PLAN=("codex|$CODEX_MODEL|${EFFORT:-high}" "agy|claude-sonnet-5-5-high|$EFFORT" "agy|gemini-4-neon-high|$EFFORT" "opencode|$OPENCODE_MODEL|") ;;
    review)
      PLAN=("agy|gemini-4-neon-high|$EFFORT" "codex|$CODEX_MODEL|${EFFORT:-high}" "agy|claude-opus-5-5-high|$EFFORT") ;;
    claude-agy)
      PLAN=("agy|claude-sonnet-5-5-high|$EFFORT" "agy|claude-opus-5-5-high|$EFFORT" "agy|gemini-4-neon-high|$EFFORT") ;;
    free)
      PLAN=("opencode|$OPENCODE_MODEL|" "agy|gemini-4-hydrogen-low|") ;;
    *) echo "bad profile: $PROFILE" >&2; exit 2 ;;
  esac
  if [ -n "$MODEL" ]; then
    IFS='|' read -r p0a _ p0e <<< "${PLAN[0]}"
    PLAN[0]="$p0a|$MODEL|$p0e"
  fi
else
  PLAN=("agy|${MODEL:-$AGY_MODEL}|$EFFORT" "codex|$CODEX_MODEL|$EFFORT" "opencode|$OPENCODE_MODEL|")
fi

for step in "${PLAN[@]}"; do
  IFS='|' read -r ag sm se <<< "$step"
  [ -z "$sm" ] && case $ag in agy) sm=$AGY_MODEL;; codex) sm=$CODEX_MODEL;; opencode) sm=$OPENCODE_MODEL;; esac
  if [ "$ag" != opencode ] && [ "$NOPREFLIGHT" != 1 ]; then
    quota_state "$ag" "$sm"
    if [ "$QSTATE" = exhausted ]; then say "$ag ($sm) skipped, quota exhausted: $QREASON (use -N to force)"; QUOTA_SKIPS="$QUOTA_SKIPS | $ag ($sm): $QREASON"; continue; fi
    [ "$QSTATE" = low ] && say "$ag ($sm) quota low: $QREASON"
  fi
  say "$ag started (model=$sm mode=$MODE)"
  t0=$(date +%s)
  STEP_OUT="" STEP_CONV=""
  run_"$ag" "$sm" "$se"
  rc=$?
  secs=$(( $(date +%s) - t0 ))
  say "$ag finished in ${secs}s (exit $rc)"

  if [ $rc -eq 0 ] && printf '%s' "$STEP_OUT" | grep -q '<<<QUESTION>>>' && printf '%s' "$STEP_OUT" | grep -Eq '^[[:space:]]*Q:[[:space:]]*[^<[:space:]]'; then
    echo "[agent=$ag] QUESTION: answer from context or ask the user, then rerun with -A." >&2
    printf '%s\n' "$STEP_OUT" | sed -n '/<<<QUESTION>>>/,/<<<END>>>/p'; exit 5
  fi
  if [ $rc -eq 0 ] && printf '%s' "$STEP_OUT" | grep -Eqi "$BLOCKED_RX"; then
    echo "[agent=$ag] BLOCKED: needs user approval. Show the user and ask before escalating (never add -S yourself)." >&2
    printf '%s\n' "$STEP_OUT"; exit 4
  fi
  if [ $rc -eq 0 ]; then
    meta="[agent=$ag] model=$sm"
    [ -n "$STEP_CONV" ] && meta="$meta conv=$STEP_CONV"
    meta="$meta time=${secs}s"
    [ -n "$ISODIR" ] && meta="$meta wt=$ISODIR"
    len=${#STEP_OUT}
    if [ -n "$OUT_FILE" ]; then
      mkdir -p "$(dirname "$OUT_FILE")" 2>/dev/null || true
      printf '%s\n' "$STEP_OUT" > "$OUT_FILE"
      echo "$meta saved=$OUT_FILE chars=$len"
      printf '%s\n' "${STEP_OUT:0:1500}"
      [ "$len" -gt 1500 ] && echo "... [truncated; full output saved to $OUT_FILE]"
      exit 0
    fi
    if [ "$MAX_CHARS" -gt 0 ] && [ "$len" -gt "$MAX_CHARS" ]; then
      spill=$(mktemp "${TMPDIR:-/tmp}/delegate-out.XXXXXX")
      printf '%s\n' "$STEP_OUT" > "$spill"
      head_len=$(( MAX_CHARS * 7 / 10 ))
      tail_len=$(( MAX_CHARS - head_len ))
      echo "$meta saved=$spill chars=$len truncated=true"
      printf '%s\n' "${STEP_OUT:0:$head_len}"
      echo "... [$((len - MAX_CHARS)) chars omitted; full output at $spill] ..."
      printf '%s\n' "${STEP_OUT:$((len - tail_len))}"
      exit 0
    fi
    echo "$meta"
    printf '%s\n' "$STEP_OUT"
    exit 0
  fi

  if [ $rc -eq 127 ]; then echo "[$ag] not installed" >&2
  elif printf '%s' "${STEP_OUT//"$FULL_PROMPT"/}" | grep -Eqi "$HARD_QUOTA_RX"; then quota_cooldown "$ag" "$sm"; say "$ag ($sm) hit a quota or rate limit at run time: pool on cooldown, trying next"; QUOTA_SKIPS="$QUOTA_SKIPS | $ag ($sm): runtime quota error"
  elif printf '%s' "$STEP_OUT" | grep -Eqi "$QUOTA_RX"; then echo "[$ag] ($sm) auth/network/model problem, trying next" >&2
  else echo "[$ag] ($sm) failed (exit $rc): $(printf '%s' "$STEP_OUT" | tail -c 400)" >&2; fi
done
[ -n "$QUOTA_SKIPS" ] && echo "[delegate] no helper answered; skipped for quota:${QUOTA_SKIPS}" >&2
exit 3
