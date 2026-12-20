#!/usr/bin/env node
// orca-plan.mjs - helper for using Orca workers (the visible, supervised backend) with agent-connector.
// It never starts a worker itself: Claude runs `orca orchestration worker-start` following the Orca `orchestration` skill.
// This script adds what Orca does not know: quota-aware agent choice, role/strategy briefs, blind critique material.
//
//   node orca-plan.mjs status                         Orca state, installed agent ids, quota per candidate
//   node orca-plan.mjs pick --category review [--exclude codex,claude] [--json]
//   node orca-plan.mjs spec --role skeptic --task-file t.md --out spec.md [--strategy extract] [--edit a.py,b/] [--readonly]
//                           [--test "npm test"] [--answers-dir <dir>]      (writes a self-contained Task spec)
//   node orca-plan.mjs command --agent codex --spec-file spec.md --name fix-login [--model M] [--worktree new-child|current|<selector>] [--keep-open]
//   categories: explore quick build code-heavy deep review writing research
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const skillRoot = path.resolve(here, '..');
const quotaJs = path.join(here, 'quota.mjs');
const argv = process.argv.slice(2);
const cmd = argv[0] || 'status';
const flag = (n) => argv.includes(n);
const opt = (n, d = '') => { const i = argv.indexOf(n); return i >= 0 && argv[i + 1] !== undefined && !argv[i + 1].startsWith('--') ? argv[i + 1] : d; };
const asJson = flag('--json');

// ---------- locate the Orca CLI (never run bare `orca` on Linux outside Orca: it is the GNOME screen reader) ----------
function resolveOrca() {
  if (process.env.ORCA_CLI_COMMAND) return { cmd: process.env.ORCA_CLI_COMMAND, via: 'ORCA_CLI_COMMAND', shell: true };
  if (process.env.ORCA_DEV_REPO_ROOT) return { cmd: 'orca-dev', via: 'ORCA_DEV_REPO_ROOT', shell: true };
  if (process.platform === 'linux') return { cmd: 'orca-ide', via: 'linux default', shell: true };
  const finder = process.platform === 'win32' ? 'where' : 'which';
  const w = spawnSync(finder, ['orca'], { encoding: 'utf8' });
  const onPath = (w.stdout || '').split(/\r?\n/).map((s) => s.trim()).filter(Boolean)[0];
  if (w.status === 0 && onPath) return { cmd: onPath, via: 'PATH', shell: /\.(cmd|bat)$/i.test(onPath) };
  const known = process.platform === 'win32'
    ? [path.join(process.env.LOCALAPPDATA || '', 'Programs', 'orca', 'resources', 'bin', 'orca.exe')]
    : ['/Applications/Orca.app/Contents/Resources/bin/orca', path.join(os.homedir(), 'Applications', 'Orca.app', 'Contents', 'Resources', 'bin', 'orca')];
  for (const k of known) if (fs.existsSync(k)) return { cmd: k, via: 'install dir (not on PATH)', shell: false };
  return null;
}
const quoteForShell = (s) => (/\s/.test(s) ? `"${s}"` : s);
function orcaRun(o, args) {
  const r = o.shell ? spawnSync([quoteForShell(o.cmd), ...args].join(' '), { encoding: 'utf8', shell: true, timeout: 40_000 })
    : spawnSync(o.cmd, args, { encoding: 'utf8', timeout: 40_000 });
  let json = null; try { json = JSON.parse(r.stdout); } catch { /* not json */ }
  return { code: r.status, json, text: (r.stdout || '') + (r.stderr || '') };
}
function orcaState(o) {
  if (!o) return { state: 'cli-missing' };
  const r = orcaRun(o, ['status', '--json']);
  const res = r.json?.result;
  if (!res) return { state: 'unreachable', detail: (r.json?.error?.message || r.text).slice(0, 160) };
  return { state: res.app?.running && res.runtime?.reachable ? 'ready' : (res.app?.restarting ? 'restarting' : 'not_running'), version: res.runtime?.appVersion || '' };
}
function orcaInstalled(o) {
  const r = orcaRun(o, ['agent', 'installed', '--json']);
  const list = r.json?.result?.agents;
  return Array.isArray(list) ? list.map((a) => a.id) : null;
}

// ---------- candidates per category (agent = Orca agent id) ----------
// `antigravity` is the real Antigravity CLI (agy). Orca also lists legacy `gemini`; that CLI is rejected by Google for many
// accounts, so it is never suggested. `claude` workers spend Claude Code quota, so they are not suggested at all.
const AGY = (m, why) => ({ agent: 'antigravity', quota: 'agy', model: m, why });
const CODEX = (m, why) => ({ agent: 'codex', quota: 'codex', model: m, why });
const OPENC = (why) => ({ agent: process.env.DELEGATE_ORCA_OPENCODE || 'opencode', quota: 'opencode', model: '', why });
const CANDIDATES = {
  explore: [OPENC('free pool, bulk reading'), AGY('gemini-4-hydrogen-high', 'fast long-context'), CODEX('gpt-6-luna', 'fallback')],
  quick: [OPENC('free pool, small change'), CODEX('gpt-6-luna', 'small change + tests'), AGY('gemini-4-hydrogen-high', 'fallback')],
  build: [CODEX('gpt-6-luna', 'multi-file implementation'), AGY('claude-sonnet-5-5-high', 'Claude-grade code via Antigravity pool'), AGY('gemini-4-neon-high', 'fallback')],
  'code-heavy': [CODEX('gpt-6-luna', 'large refactor'), AGY('claude-sonnet-5-5-high', 'Antigravity Claude pool'), AGY('gemini-4-neon-high', 'fallback')],
  deep: [AGY('gemini-4-neon-high', 'hard reasoning'), AGY('claude-opus-5-5-high', 'Antigravity Claude pool'), CODEX('gpt-6-luna', 'fallback')],
  review: [AGY('gemini-4-neon-high', 'independent review'), CODEX('gpt-6-luna', 'other family'), AGY('claude-opus-5-5-high', 'Antigravity Claude pool')],
  writing: [AGY('claude-sonnet-5-5-high', 'prose quality'), AGY('gemini-4-hydrogen-high', 'draft'), CODEX('gpt-6-luna', 'fallback')],
  research: [AGY('gemini-4-neon-high', 'hypotheses, literature plan'), CODEX('gpt-6-luna', 'independent family'), OPENC('free second opinion')],
};

function quotaState(c) {
  if (c.quota === 'opencode') return { state: 'ok', reason: 'free tier, no quota API' };
  const r = spawnSync(process.execPath, [quotaJs, '--check', `${c.quota}:${c.model}`], { encoding: 'utf8', timeout: 60_000 });
  const out = (r.stdout || '').trim();
  const state = { 0: 'ok', 10: 'low', 11: 'exhausted' }[r.status] || 'unknown';
  return { state, reason: out.replace(/^[a-z]+:\s*/, '') };
}

function pick(category, exclude, installed) {
  const list = CANDIDATES[category];
  if (!list) throw new Error(`unknown category '${category}' (${Object.keys(CANDIDATES).join(', ')})`);
  const rows = list.map((c) => {
    const q = quotaState(c);
    let state = q.state; let reason = q.reason;
    if (exclude.includes(c.agent)) { state = 'excluded'; reason = 'excluded (writer and reviewer must be different families)'; }
    else if (installed && !installed.includes(c.agent)) { state = 'not-installed'; reason = `Orca does not list agent '${c.agent}'`; }
    return { ...c, state, reason };
  });
  const rank = { ok: 0, unknown: 1, low: 2 };
  const usable = rows.filter((r) => r.state in rank).sort((a, b) => rank[a.state] - rank[b.state]);
  return { category, chosen: usable[0] || null, candidates: rows };
}

// ---------- commands ----------
if (cmd === 'status') {
  const o = resolveOrca();
  const st = orcaState(o);
  const installed = st.state === 'ready' ? orcaInstalled(o) : null;
  const lines = [];
  lines.push(`Orca CLI : ${o ? `${o.cmd} (via ${o.via})` : 'not found'}`);
  lines.push(`Orca app : ${st.state}${st.version ? ' v' + st.version : ''}${st.detail ? ' - ' + st.detail : ''}`);
  if (installed) lines.push(`Agents   : ${installed.join(', ')}${installed.includes('gemini') ? '  (note: use antigravity, not legacy gemini)' : ''}`);
  else lines.push('Agents   : unknown (Orca not ready); falling back to local CLIs');
  if (asJson) { console.log(JSON.stringify({ cli: o, state: st, installed }, null, 2)); process.exit(0); }
  console.log(lines.join('\n'));
  console.log('\nBest worker agent per category (quota-aware):');
  for (const cat of Object.keys(CANDIDATES)) {
    const p = pick(cat, [], installed);
    console.log(`  ${cat.padEnd(10)} ${p.chosen ? `${p.chosen.agent}${p.chosen.model ? ' --model ' + p.chosen.model : ''}  [${p.chosen.state}] ${p.chosen.why}` : 'none usable (all exhausted or missing) -> do it yourself or wait for a reset'}`);
  }
  if (st.state !== 'ready') console.log('\nOrca is not ready: use the headless router (delegate/panel) or ask the user to open Orca. Do not run `orca open` unprompted.');
  process.exit(0);
}

if (cmd === 'pick') {
  const o = resolveOrca();
  const installed = orcaState(o).state === 'ready' ? orcaInstalled(o) : null;
  const exclude = opt('--exclude', '').split(',').map((s) => s.trim()).filter(Boolean);
  let p;
  try { p = pick(opt('--category', 'build'), exclude, installed); } catch (e) { console.error(e.message); process.exit(2); }
  if (asJson) { console.log(JSON.stringify(p, null, 2)); process.exit(p.chosen ? 0 : 3); }
  for (const c of p.candidates) console.log(`${c.state.padEnd(13)} ${c.agent}${c.model ? ' --model ' + c.model : ''}  - ${c.reason || c.why}`);
  if (!p.chosen) { console.log('=> none usable'); process.exit(3); }
  console.log(`=> --agent ${p.chosen.agent}${p.chosen.model ? ' --model ' + p.chosen.model : ''}`);
  process.exit(0);
}

if (cmd === 'spec') {
  const role = opt('--role', '');
  const taskFile = opt('--task-file', '');
  const out = opt('--out', '');
  if (!taskFile || !out) { console.error('spec needs --task-file and --out'); process.exit(2); }
  const task = fs.readFileSync(taskFile, 'utf8').trim();
  const parts = [];
  const stripFront = (t) => t.replace(/^---\s*\r?\n[\s\S]*?\r?\n---\s*\r?\n/, '').trim();
  if (role) {
    const f = path.join(skillRoot, 'roles', `${role}.md`);
    if (!fs.existsSync(f)) { console.error(`unknown role '${role}'`); process.exit(2); }
    parts.push(stripFront(fs.readFileSync(f, 'utf8')));
  }
  const strat = opt('--strategy', '');
  if (strat) {
    const line = fs.readFileSync(path.join(skillRoot, 'strategies.txt'), 'utf8').split(/\r?\n/).find((l) => l.startsWith(strat + '|'));
    if (!line) { console.error(`unknown strategy '${strat}'`); process.exit(2); }
    parts.push(`STRATEGY (${strat}): ${line.slice(strat.length + 1)}`);
  }
  parts.push('## Task\n' + task);
  const ansDir = opt('--answers-dir', ''); let keyFile = '';
  if (ansDir) {
    const files = fs.readdirSync(ansDir).filter((f) => f.endsWith('.out.md')).sort();
    if (!files.length) { console.error('no *.out.md in --answers-dir'); process.exit(2); }
    const order = files.map((f, i) => ({ f, k: Math.random(), i })).sort((a, b) => a.k - b.k).map((x) => x.f);
    const map = {}; const blocks = order.map((f, i) => { map[`Answer ${i + 1}`] = f; return `=== Answer ${i + 1} ===\n${fs.readFileSync(path.join(ansDir, f), 'utf8').trim()}`; });
    keyFile = path.join(os.tmpdir(), 'agent-connector', 'keys', path.basename(out) + '.anon-map.json');
    fs.mkdirSync(path.dirname(keyFile), { recursive: true }); fs.writeFileSync(keyFile, JSON.stringify(map, null, 2));
    parts.push('## Anonymous answers to judge\nYou do not know who wrote them. Judge on evidence, not style or order; refer to them as "Answer N".\n\n' + blocks.join('\n\n'));
  }
  const edit = opt('--edit', '');
  const scope = [];
  if (flag('--readonly')) scope.push('- This is a READ-ONLY task. Do not create, edit, move or delete any file, and do not commit.');
  else if (edit) scope.push(`- You may edit ONLY these paths: ${edit.split(',').map((s) => s.trim()).join(', ')}. Touch nothing else.`);
  scope.push('- Do not push, force-push, change git config, delete branches, or run destructive commands (rm -rf, reset --hard, drop, etc.).');
  scope.push('- Do not read or print secrets (.env, keys, tokens). Never put them in your report.');
  scope.push('- Do not install global packages. Do not start long-running, GPU or cluster jobs; if one is needed, say so in your report instead.');
  scope.push('- If information is missing or a choice is risky (naming, deletion, product decisions), use `ask` instead of guessing.');
  parts.push('## Scope and constraints\n' + scope.join('\n'));
  const test = opt('--test', '');
  parts.push('## Deliverable and evidence\n- Final report <= 30 lines: what you did, files changed (path:line), and anything unverified.\n' +
    (test ? `- Run \`${test}\` and include its real output (pass/fail counts). A failing check is a result to report, not a reason to hide it.\n` : '') +
    '- Never invent facts, numbers, citations or command output. Mark uncertain claims "UNCERTAIN".');
  fs.writeFileSync(out, parts.join('\n\n') + '\n');
  console.log(`spec written: ${out} (${fs.statSync(out).size} bytes)${ansDir ? `; anonymisation key (orchestrator only, outside the spec folder): ${keyFile}` : ''}`);
  process.exit(0);
}

if (cmd === 'command') {
  const o = resolveOrca();
  const c = o ? quoteForShell(o.cmd) : 'orca';
  const a = [c, 'orchestration', 'worker-start', '--environment', 'local', '--spec-file', opt('--spec-file', 'spec.md'),
    '--worktree', opt('--worktree', 'new-child'), '--agent', opt('--agent', 'codex')];
  if (opt('--worktree', 'new-child') !== 'current' && opt('--name')) a.push('--name', opt('--name'));
  if (opt('--model')) a.push('--model', opt('--model'));
  if (flag('--keep-open')) a.push('--keep-open');
  const ps = opt('--shell', process.platform === 'win32' ? 'ps' : 'sh') === 'ps';
  console.log((ps ? '& ' : '') + a.join(' '));
  console.log('# new-child needs a Git worktree parent; for a folder workspace use --worktree current. Run it per the Orca orchestration guide, then END YOUR TURN (Orca wakes you).');
  process.exit(0);
}

console.error('usage: orca-plan.mjs status | pick --category X | spec ... | command ...');
process.exit(2);
