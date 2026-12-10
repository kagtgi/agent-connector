#!/usr/bin/env python3
"""Draws assets/architecture.{png,svg,pdf} for agent-connector v2.0.0 using paper-visualization figkit.

    python assets/src/architecture.py --skill <path to paper-visualization> --out assets
"""
import argparse
import sys
from pathlib import Path

from matplotlib.lines import Line2D
from matplotlib.patches import FancyBboxPatch

ap = argparse.ArgumentParser()
ap.add_argument('--skill', default=str(Path.home() / '.agents/skills/paper-visualization'))
ap.add_argument('--out', default='assets')
a = ap.parse_args()
sys.path.insert(0, str(Path(a.skill) / 'scripts'))
from figkit import kit  # noqa: E402
from figkit.kit import (BLUE_FILL, TEAL_FILL, ORANGE, ORANGE_FILL,  # noqa: E402
                        GREY, GREY_FILL, INK, DARK, MODULE, NOTE, SMALL)

# CVD-safe (protan/deutan/tritan dE >= 10) role strokes paired with kit pale fills
BLUE_C = '#2B5C9E'
TEAL_C = '#1E8A86'

H = 88.0
c, d, font = kit.new_figure(H)
kit.single_panel(c)

# Column geometry (180 mm canvas, balanced 4-stage strip with clean gutters)
c1x, c1w = 4.0, 33.5      # 4.0..37.5    Orchestrate & Human Gate
c2x, c2w = 46.5, 37.5     # 46.5..84.0   Route & Cap (9.0 mm gutter from Col 1)
c3x, c3w = 94.5, 43.5     # 94.5..138.0  External Pools (10.5 mm gutter for trunk + label)
c4x, c4w = 145.5, 30.5    # 145.5..176.0 Verify & Loop (7.5 mm gutter for collector bus)

# Step headers on a single baseline
headers = (
    (c1x, 'Orchestrate', BLUE_C),
    (c2x, 'Route & Isolate', GREY),
    (c3x, 'Paid + Free Pools', TEAL_C),
    (c4x, 'Verify & Loop', BLUE_C),
)
for idx, (x, title, col) in enumerate(headers, 1):
    kit.step(d, x, 4.2, idx, title, col)


def two_line(x, y, w, h, title, sub, edge, fill, tcolor=INK, lw=0.75):
    d.box(x, y, w, h, '', edge=edge, fill=fill, lw=lw)
    d.label(x + w / 2, y + h * 0.34, title, MODULE, color=tcolor, weight='bold')
    d.label(x + w / 2, y + h * 0.72, sub, SMALL, color=INK)


def three_line(x, y, w, h, title, sub1, sub2, edge, fill, tcolor=INK, lw=0.8):
    d.box(x, y, w, h, '', edge=edge, fill=fill, lw=lw)
    d.label(x + w / 2, y + h * 0.26, title, MODULE, color=tcolor, weight='bold')
    d.label(x + w / 2, y + h * 0.56, sub1, NOTE, color=INK)
    d.label(x + w / 2, y + h * 0.81, sub2, SMALL, color=INK)


# Shared vertical bounds across all 4 columns
top_y = 16.0
bot_y = 76.5

# -- 1. Orchestrate (Claude Code + Human Gate) --------------------------------
cc_y, cc_h = top_y, 18.5
three_line(c1x, cc_y, c1w, cc_h,
           'Claude Code', 'plan · split · verify', 'category, not model',
           BLUE_C, BLUE_FILL, BLUE_C, lw=0.9)

sa_y, sa_h = cc_y + cc_h + 4.0, 17.5
three_line(c1x, sa_y, c1w, sa_h,
           'Claude subagents', 'scout · critic · builder', 'haiku · sonnet · sonnet',
           BLUE_C, '#FFFFFF', BLUE_C, lw=0.7)

hg_h = 15.5
hg_y = bot_y - hg_h
three_line(c1x, hg_y, c1w, hg_h,
           'Human Gate', 'AskUserQuestion', 'exit 4 blocked · exit 5 Q',
           ORANGE, ORANGE_FILL, ORANGE, lw=0.8)

# Human Gate -> Claude Code (user answer / approval)
c1_mid = c1x + c1w / 2
kit.arrow(d, [(c1_mid, hg_y), (c1_mid, sa_y + sa_h + 0.6)],
          'inference', 'answer', side='right', size=SMALL)

# -- 2. Route & Cap (container + 3 stacked control layers) --------------------
d.ax.add_patch(FancyBboxPatch(
    (c2x, d.Y(bot_y)), c2w, bot_y - top_y,
    boxstyle='round,pad=0,rounding_size=1.8',
    lw=0.65, edgecolor=GREY, facecolor='#FAFBFD', linestyle=':', zorder=1))
d.label(c2x + c2w / 2, top_y + 3.2, 'delegate.ps1 · delegate.sh',
        NOTE, color=INK, weight='bold')

pad = 2.0
iw = c2w - 2 * pad
ix = c2x + pad
two_line(ix, top_y + 6.5, iw, 15.0,
         'Category Routing', 'explore · build · deep · review',
         GREY, GREY_FILL, INK, lw=0.7)
two_line(ix, top_y + 24.5, iw, 14.5,
         'Worktree Isolation', '-Isolate · wt.ps1 · 1 writer each',
         GREY, '#FFFFFF', INK, lw=0.65)
two_line(ix, top_y + 42.0, iw, 15.5,
         'Token & Protocol Guard', 'JSON · protocol.txt · OutFile / 16k',
         GREY, '#FFFFFF', INK, lw=0.65)

# Claude Code -> Router (forward dispatch)
disp_y = cc_y + cc_h / 2
kit.arrow(d, [(c1x + c1w, disp_y), (c2x - 0.5, disp_y)],
          'inference', 'brief', side='above', size=SMALL)

# Router -> Human Gate (orange dashed exception path for exit 4 / 5)
exc_y = hg_y + hg_h / 2
kit.arrow(d, [(c2x, exc_y), (c1x + c1w + 0.5, exc_y)],
          'supervision', 'exit 4 / 5', side='above', size=SMALL)

# -- 3. External Pools (4 independent quota pools, 0 Claude Code quota) -------
pools = (
    ('1  agy · Gemini  (paid)', 'Hydrogen · Carbon · Neon'),
    ('2  agy · Claude  (paid)', 'Sonnet 5.5 · Opus 5.5'),
    ('3  OpenAI Codex  (paid)', 'gpt-6-luna · own worktree'),
    ('4  OpenCode  (free)', 'explore · quick · DeepSeek free'),
)
ph = 11.5
pgap = (bot_y - top_y - 4 * ph) / 3.0  # exact alignment to bot_y = 76.5
pool_ys = [top_y + k * (ph + pgap) for k in range(len(pools))]
for (title, sub), py in zip(pools, pool_ys):
    two_line(c3x, py, c3w, ph, title, sub, TEAL_C, TEAL_FILL, TEAL_C, lw=0.8)

# Dispatch trunk from Router -> 4 External Pools (6.5 mm stem clears 'profile')
bus_in = c3x - 4.0                     # 89.5 mm; stem is 83.0..89.5 = 6.5 mm
y_first = pool_ys[0] + ph / 2
y_last = pool_ys[-1] + ph / 2
d.ax.add_line(Line2D([c2x + c2w, bus_in], [d.Y(disp_y), d.Y(disp_y)],
                     color=DARK, lw=0.85, zorder=5))
d.ax.add_line(Line2D([bus_in, bus_in], [d.Y(y_first), d.Y(y_last)],
                     color=DARK, lw=0.85, zorder=5))
for py in pool_ys:
    yc = py + ph / 2
    kit.arrow(d, [(bus_in, yc), (c3x - 0.5, yc)], 'inference')
d.label((c2x + c2w + bus_in) / 2, disp_y - 2.3, 'profile', SMALL, color=DARK)

# Automatic quota/error fallback arrows downwards between pools
fx = c3x + c3w / 2
for idx, py in enumerate(pool_ys[:-1]):
    kit.arrow(d, [(fx, py + ph), (fx, py + ph + pgap - 0.5)], 'supervision')
    lbl = 'quota / error fallback' if idx == 0 else 'fallback'
    d.label(fx + 1.8, py + ph + pgap / 2, lbl, SMALL, color=ORANGE, ha='left')

# -- 4. Verify & Loop (Claude Verifies + 3 figkit tick checks) ----------------
vh = 17.0
two_line(c4x, top_y, c4w, vh, 'Claude Verifies', 'integrates · decides',
         BLUE_C, BLUE_FILL, BLUE_C, lw=0.9)

checks = ('worktree diff', 'tests & lint', 'critic != writer')
ch = 11.0
cgap = 3.0
c_start = bot_y - (len(checks) * ch + (len(checks) - 1) * cgap)  # aligns to bot_y = 76.5
for k, label in enumerate(checks):
    cy = c_start + k * (ch + cgap)
    d.check(c4x, cy, c4w, ch, label, BLUE_C, size=NOTE)

# Compact return collector bus (Pools -> Claude Verifies, teal solid)
bus_out = c3x + c3w + 3.5
vy = top_y + vh / 2
for py in pool_ys:
    yc = py + ph / 2
    d.ax.add_line(Line2D([c3x + c3w, bus_out], [d.Y(yc), d.Y(yc)],
                         color=TEAL_C, lw=0.8, zorder=5))
d.ax.add_line(Line2D([bus_out, bus_out], [d.Y(y_first), d.Y(y_last)],
                     color=TEAL_C, lw=0.8, zorder=5))
kit.arrow(d, [(bus_out, vy), (c4x - 0.5, vy)], 'conditioning', color=TEAL_C)

# Top multi-round feedback rail (Verify -> Claude Code, teal solid)
rail_y = 13.4
c4_mid = c4x + c4w / 2
kit.arrow(d, [(c4_mid, top_y), (c4_mid, rail_y), (c1_mid, rail_y), (c1_mid, cc_y - 0.5)],
          'conditioning', 'delta follow-up · merge · final answer',
          side='above', size=SMALL, color=TEAL_C, text_color=TEAL_C)

# -- Legend line (spaced from measured ink) -----------------------------------
lx = 4.0
ly = H - 4.0
legend_items = (
    (DARK, '-', 'dispatch / user reply'),
    (TEAL_C, '-', 'compact return & conv_id loop'),
    (ORANGE, (0, (2.4, 1.6)), 'quota fallback / exit 4–5 gate'),
)
for color, ls, text in legend_items:
    c.ax.add_line(Line2D([lx, lx + 6.0], [d.Y(ly), d.Y(ly)],
                         color=color, lw=0.85, ls=ls, zorder=6))
    t = d.label(lx + 7.2, ly, text, SMALL, color=INK, ha='left')
    lx = kit.ink(c, t)[2] + 5.5

caption = (
    '**agent-connector v2.0.0 keeps Claude Code as the orchestrator and splits work by category across '
    'paid and free quota pools, with one git worktree per writer.** '
    '(1) Orchestrate: Claude Code plans, splits, and verifies; Claude subagents handle small jobs '
    '(`scout` on Haiku, read-only; `builder` on Sonnet in its own worktree; `critic` on Sonnet, read-only). '
    'A human gate (`AskUserQuestion`) opens on a permission block (exit 4) or a helper question (exit 5). '
    '(2) Route & Isolate: the router (`delegate.ps1` / `delegate.sh`) maps a category (`explore`, `quick`, '
    '`build`, `deep`, `review`) to a profile and mode, gives each writer a worktree (`-Isolate`, `wt.ps1`), '
    'and caps output (JSON, `protocol.txt`, `-OutFile`, 16k auto-spill). '
    '(3) Paid + Free Pools: work runs on Antigravity Gemini, Antigravity Claude, or OpenAI Codex (paid), '
    'or OpenCode with DeepSeek free (free), falling through on quota, rate-limit, or network errors. '
    '(4) Verify & Loop: Claude checks the worktree diff, runs tests, and asks a reviewer from a different '
    'model family before merging; follow-ups send only the delta via `conv_id`. '
    'Blue marks orchestration and verification, grey the router layer, teal helper pools and compact returns, '
    'and orange exception or approval paths. Conceptual architecture diagram; no measured benchmark values.'
)

kit.finish(c, a.out, 'architecture', caption, {
    'font_file': font,
    'data_source': None,
    'version': '2.0.0',
    'palette': {'colors': [BLUE_C, TEAL_C, ORANGE], 'role': 'line'},
})
