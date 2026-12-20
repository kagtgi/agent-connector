#!/usr/bin/env node
// quota.mjs - live quota for the helper CLIs (agy + codex), shared by the PowerShell and bash routers.
//
//   node quota.mjs                      human table (agy pools + codex windows)
//   node quota.mjs --json               machine-readable
//   node quota.mjs --check agy:gemini-4-hydrogen-high     exit 0 ok | 10 low | 11 exhausted | 12 unknown
//   node quota.mjs --check codex[:model]
//   node quota.mjs --mark agy:gemini-4-neon-high [--minutes 15]   record a runtime quota error (cooldown)
//   options: --agy <path-to-agy>   --min <pct>   --low <pct>   --no-cache
//
// Sources (no credentials are read or printed):
//   agy   : `agy usage --json`   -> groups[].buckets[] {window, remaining_fraction, disabled, reset_time}
//   codex : `codex app-server` JSON-RPC `account/rateLimits/read` over stdio (the same data /status shows)
// Thresholds: exhausted when any enabled window has < MIN % left (default 3, env DELEGATE_MIN_REMAINING);
//             low when < LOW % (default 15, env DELEGATE_LOW_REMAINING). "0%" printed by agy is rounded:
//             we use the raw fraction (0.16% left is still reported, but it is below MIN so it counts as exhausted).
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const argv = process.argv.slice(2);
const flag = (n) => argv.includes(n);
const opt = (n, d = '') => { const i = argv.indexOf(n); return i >= 0 && argv[i + 1] !== undefined ? argv[i + 1] : d; };
const MIN = Number(opt('--min', process.env.DELEGATE_MIN_REMAINING || 3));
const LOW = Number(opt('--low', process.env.DELEGATE_LOW_REMAINING || 15));
const TTL_MS = 120_000;
const dir = path.join(os.tmpdir(), 'agent-connector' + (typeof process.getuid === 'function' ? '-' + process.getuid() : ''));
const cacheFile = path.join(dir, 'quota-cache.json');
const coolFile = path.join(dir, 'cooldown.json');
fs.mkdirSync(dir, { recursive: true, mode: 0o700 });

const readJson = (f, d) => { try { return JSON.parse(fs.readFileSync(f, 'utf8')); } catch { return d; } };
const writeJson = (f, o) => { try { const t = f + '.' + process.pid + '.tmp'; fs.writeFileSync(t, JSON.stringify(o), { mode: 0o600 }); fs.renameSync(t, f); } catch { /* best effort */ } };

// ---------- agy ----------
function findAgy() {
  const given = opt('--agy', '');
  if (given && fs.existsSync(given)) return given;
  const cands = [];
  if (process.platform === 'win32') {
    const base = path.join(process.env.LOCALAPPDATA || '', 'Microsoft', 'WinGet', 'Packages');
    try { for (const d of fs.readdirSync(base)) if (d.startsWith('Google.AntigravityCLI')) cands.push(path.join(base, d, 'agy.exe')); } catch { /* none */ }
  } else {
    cands.push(path.join(os.homedir(), '.local', 'bin', 'agy'), '/opt/homebrew/bin/agy', '/usr/local/bin/agy');
  }
  const real = (c) => { const h = spawnSync(c, ['--help'], { encoding: 'utf8', timeout: 15_000 }); const s = (h.stdout || '') + (h.stderr || ''); return s.includes('--print') && s.includes('--mode'); };
  for (const c of cands) if (fs.existsSync(c) && real(c)) return c;
  const w = spawnSync(process.platform === 'win32' ? 'where' : 'which', ['agy'], { encoding: 'utf8' });
  for (const l of (w.stdout || '').split(/\r?\n/).filter(Boolean)) if (!/\.cmd$/i.test(l) && real(l.trim())) return l.trim();
  return '';
}

function queryAgy() {
  const exe = findAgy();
  if (!exe) return { error: 'agy not installed' };
  const r = spawnSync(exe, ['usage', '--json'], { encoding: 'utf8', timeout: 30_000 });
  if (r.status !== 0) return { error: 'agy usage failed: ' + ((r.stderr || r.stdout || '').trim().slice(0, 120)) };
  let j; try { j = JSON.parse(r.stdout); } catch { return { error: 'agy usage: bad JSON' }; }
  const groups = j?.command?.data?.groups;
  if (!Array.isArray(groups)) return { error: 'agy usage: unexpected shape' };
  const pools = groups.map((g) => ({
    name: g.name,
    key: /gemini/i.test(g.name) ? 'gemini' : (/claude|gpt/i.test(g.name) ? 'claude-gpt' : g.name),
    buckets: (g.buckets || []).map((b) => ({
      window: b.window, disabled: !!b.disabled,
      remainingPct: b.remaining_fraction == null ? null : Math.round(b.remaining_fraction * 10000) / 100,
      resetsAt: b.reset_time || '',
    })),
  }));
  return { pools };
}

// ---------- codex ----------
function killTree(p) {
  try {
    if (process.platform === 'win32') spawnSync('taskkill', ['/pid', String(p.pid), '/T', '/F'], { stdio: 'ignore' });
    else { try { process.kill(-p.pid, 'SIGKILL'); } catch { p.kill('SIGKILL'); } }
  } catch { /* already gone */ }
}

function queryCodex() {
  return new Promise((resolve) => {
    let p;
    try { p = spawn('codex app-server', { shell: true, stdio: ['pipe', 'pipe', 'pipe'], detached: process.platform !== 'win32', windowsHide: true }); }
    catch { return resolve({ error: 'codex not runnable' }); }
    let buf = ''; let done = false;
    const finish = (v) => { if (done) return; done = true; clearTimeout(timer); try { p.stdin.end(); } catch { /* */ } killTree(p); resolve(v); };
    const timer = setTimeout(() => finish({ error: 'codex app-server timeout' }), 20_000);
    const send = (o) => { try { p.stdin.write(JSON.stringify(o) + '\n'); } catch { /* */ } };
    p.on('error', () => finish({ error: 'codex not installed' }));
    p.on('close', () => finish({ error: 'codex app-server exited' }));
    p.stdin.on('error', () => {});
    p.stderr.on('data', () => {});
    p.stdout.on('data', (d) => {
      buf += d; let i;
      while ((i = buf.indexOf('\n')) >= 0) {
        const line = buf.slice(0, i).trim(); buf = buf.slice(i + 1);
        if (!line) continue;
        let m; try { m = JSON.parse(line); } catch { continue; }
        if (m.id === 1) { send({ method: 'initialized' }); send({ id: 2, method: 'account/rateLimits/read' }); }
        else if (m.id === 2) {
          if (m.error) return finish({ error: 'codex rateLimits: ' + String(m.error.message || '').slice(0, 100) });
          const r = m.result || {};
          const byId = r.rateLimitsByLimitId || (r.rateLimits ? { [r.rateLimits.limitId || 'codex']: r.rateLimits } : {});
          const limits = Object.values(byId).map((x) => ({
            id: x.limitId, model: x.normalModelSlug || null, plan: x.planType || '',
            reached: x.rateLimitReachedType || null,
            windows: ['primary', 'secondary'].filter((k) => x[k]).map((k) => ({
              window: (x[k].windowDurationMins || 0) >= 10080 ? 'weekly' : ((x[k].windowDurationMins || 0) >= 300 ? '5h' : (x[k].windowDurationMins || 0) + 'm'),
              remainingPct: Math.round((100 - Number(x[k].usedPercent)) * 100) / 100,
              resetsAt: x[k].resetsAt ? new Date(x[k].resetsAt * 1000).toISOString().replace('.000Z', 'Z') : '',
            })),
            credits: x.credits ? { has: !!x.credits.hasCredits, unlimited: !!x.credits.unlimited } : null,
          }));
          // account id / credit ids are deliberately dropped
          finish({ ordinaryUsageAllowed: r.ordinaryUsageAllowed !== false, limits });
        }
      }
    });
    send({ id: 1, method: 'initialize', params: { clientInfo: { name: 'agent-connector', version: '2' } } });
  });
}

// ---------- cache + cooldown ----------
async function snapshot(wantAgy, wantCodex) {
  const cache = flag('--no-cache') ? {} : readJson(cacheFile, {});
  const now = Date.now();
  const fresh = (k) => cache[k] && now - cache[k].at < TTL_MS;
  if (wantAgy && !fresh('agy')) cache.agy = { at: now, data: queryAgy() };
  if (wantCodex && !fresh('codex')) cache.codex = { at: now, data: await queryCodex() };
  writeJson(cacheFile, cache);
  return { agy: cache.agy?.data, codex: cache.codex?.data };
}
const cooldowns = () => { const c = readJson(coolFile, {}); const now = Date.now(); for (const k of Object.keys(c)) if (c[k].until < now) delete c[k]; return c; };
const poolKey = (agent, model = '') => agent === 'agy'
  ? 'agy:' + (/^gemini/i.test(model) ? 'gemini' : (/^(claude|gpt)/i.test(model) ? 'claude-gpt' : 'other'))
  : agent;

// ---------- evaluation ----------
const fmtReset = (iso) => {
  if (!iso) return '';
  const ms = Date.parse(iso) - Date.now(); if (!(ms > 0)) return `resets ${iso}`;
  const h = Math.floor(ms / 3.6e6), m = Math.floor((ms % 3.6e6) / 6e4);
  return `resets ${iso} (in ${h >= 24 ? Math.floor(h / 24) + 'd ' + (h % 24) + 'h' : h + 'h ' + m + 'm'})`;
};
const status = (pct) => (pct == null ? 'unknown' : pct < MIN ? 'exhausted' : pct < LOW ? 'low' : 'ok');
const pctTxt = (p) => (p == null ? '?' : (p < 10 ? p.toFixed(2).replace(/0+$/, '').replace(/\.$/, '') : String(Math.round(p))) + '%');

function evalAgy(snap, model) {
  if (!snap || snap.error) return { state: 'unknown', reason: snap?.error || 'no data' };
  const key = /^gemini/i.test(model) ? 'gemini' : (/^(claude|gpt)/i.test(model) ? 'claude-gpt' : null);
  if (!key) return { state: 'unknown', reason: `model ${model || '?'} not mapped to an agy pool` };
  const pool = snap.pools.find((p) => p.key === key);
  if (!pool) return { state: 'unknown', reason: 'pool not reported' };
  let worst = { state: 'ok', reason: `${pool.name} ok` };
  const rank = { ok: 0, low: 1, exhausted: 2 };
  for (const b of pool.buckets) {
    if (b.disabled) continue;                       // 5h window is switched off while the weekly limit is hit
    const s = status(b.remainingPct);
    if (s === 'unknown') continue;
    if (rank[s] >= rank[worst.state]) worst = { state: s, reason: `${pool.name} ${b.window} ${pctTxt(b.remainingPct)} left, ${fmtReset(b.resetsAt)}` };
  }
  return worst;
}

function evalCodex(snap, model) {
  if (!snap || snap.error) return { state: 'unknown', reason: snap?.error || 'no data' };
  if (snap.ordinaryUsageAllowed === false) return { state: 'exhausted', reason: 'codex: ordinary usage not allowed (limit reached)' };
  const rank = { ok: 0, low: 1, exhausted: 2 };
  let worst = { state: 'ok', reason: 'codex ok' };
  for (const l of snap.limits) {
    if (l.model && model && !model.includes(l.model)) continue;   // model-specific bucket for another model
    if (l.reached) worst = { state: 'exhausted', reason: `codex limit reached (${l.reached})` };
    for (const w of l.windows) {
      const s = status(w.remainingPct);
      if (rank[s] >= rank[worst.state] && s !== 'unknown') worst = { state: s, reason: `codex ${w.window} ${pctTxt(w.remainingPct)} left, ${fmtReset(w.resetsAt)}` };
    }
    if (worst.state === 'exhausted' && l.credits && (l.credits.has || l.credits.unlimited) && process.env.DELEGATE_ALLOW_CREDITS === '1') worst = { state: 'low', reason: worst.reason + ' (credits will be used)' };
  }
  return worst;
}

async function check(spec) {
  const [agent, model = ''] = spec.split(/:(.*)/s);
  if (agent === 'opencode') return { agent, state: 'ok', reason: 'opencode: free tier, no quota API (runtime errors still trigger fallback)' };
  const cd = cooldowns()[poolKey(agent, model)];
  if (cd) return { agent, state: 'exhausted', reason: `cooldown after a runtime quota error until ${new Date(cd.until).toISOString().replace(/\.\d+Z/, 'Z')}` };
  const s = await snapshot(agent === 'agy', agent === 'codex');
  const r = agent === 'agy' ? evalAgy(s.agy, model) : (agent === 'codex' ? evalCodex(s.codex, model) : { state: 'unknown', reason: 'unknown agent' });
  return { agent, ...r };
}

// ---------- commands ----------
const mark = opt('--mark', '');
if (mark) {
  const [agent, model = ''] = mark.split(/:(.*)/s);
  const mins = Number(opt('--minutes', process.env.DELEGATE_COOLDOWN_MIN || 15));
  const c = cooldowns(); c[poolKey(agent, model)] = { until: Date.now() + mins * 60_000 }; writeJson(coolFile, c);
  console.log(`cooldown set for ${poolKey(agent, model)} for ${mins} min`);
  process.exit(0);
}

const chk = opt('--check', '');
if (chk) {
  const r = await check(chk);
  console.log(`${r.state}: ${r.reason}`);
  process.exit({ ok: 0, low: 10, exhausted: 11, unknown: 12 }[r.state]);
}

// full report
const s = await snapshot(true, true);
const cd = cooldowns();
if (flag('--json')) { console.log(JSON.stringify({ min: MIN, low: LOW, agy: s.agy, codex: s.codex, cooldowns: cd }, null, 2)); process.exit(0); }

const rows = [];
if (s.agy?.error) rows.push(['agy', '-', '-', s.agy.error, '']);
else for (const p of s.agy?.pools || []) for (const b of p.buckets) {
  rows.push(['agy', p.name, b.window, b.disabled ? 'disabled (weekly limit hit)' : `${pctTxt(b.remainingPct)} left  [${status(b.remainingPct)}]`, b.disabled ? '' : fmtReset(b.resetsAt)]);
}
if (s.codex?.error) rows.push(['codex', '-', '-', s.codex.error, '']);
else for (const l of s.codex?.limits || []) for (const w of l.windows) {
  rows.push(['codex', `${l.plan || 'account'}${l.model ? ' ' + l.model : ''}`, w.window, `${pctTxt(w.remainingPct)} left  [${status(w.remainingPct)}]`, fmtReset(w.resetsAt)]);
}
rows.push(['opencode', 'free tier', '-', 'no quota API', '']);
const wid = [0, 1, 2, 3].map((i) => Math.max(...rows.map((r) => r[i].length)));
for (const r of rows) console.log(r.slice(0, 4).map((c, i) => c.padEnd(wid[i])).join('  ') + (r[4] ? '  ' + r[4] : ''));
for (const [k, v] of Object.entries(cd)) console.log(`cooldown ${k} until ${new Date(v.until).toISOString().replace(/\.\d+Z/, 'Z')}`);
console.log(`thresholds: exhausted < ${MIN}%, low < ${LOW}%  (DELEGATE_MIN_REMAINING / DELEGATE_LOW_REMAINING)`);
process.exit(0);
