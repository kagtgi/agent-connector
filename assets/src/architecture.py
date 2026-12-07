#!/usr/bin/env python3
"""Draws assets/architecture.{png,svg,pdf} with the paper-visualization figkit.

    python assets/src/architecture.py --skill <path to paper-visualization> --out assets
"""
import argparse
import sys
from pathlib import Path

from matplotlib.lines import Line2D

ap = argparse.ArgumentParser()
ap.add_argument('--skill', default=str(Path.home() / '.claude/skills/paper-visualization'))
ap.add_argument('--out', default='assets')
a = ap.parse_args()
sys.path.insert(0, str(Path(a.skill) / 'scripts'))
from figkit import kit  # noqa: E402
from figkit.kit import (BLUE, BLUE_FILL, TEAL, TEAL_FILL, ORANGE, ORANGE_FILL, GREY,  # noqa
                        GREY_FILL, INK, MODULE, NOTE)

H = 68.0
c, d, font = kit.new_figure(H)
kit.single_panel(c)

cols = (4.0, 50.0, 102.0, 152.0)
for n, (x, (t, col)) in enumerate(zip(cols, (('Ask', BLUE), ('Route', GREY), ('Delegate', TEAL),
                                             ('Verify', BLUE))), 1):
    kit.step(d, x, 4.5, n, t, col)

top, mid = 15.0, 36.5          # first content row; shared vertical centre
bh = 16.0
by = mid - bh / 2

def two_line(x, y, w, h, title, sub, edge, fill, tcolor=INK, dashed=False):
    d.box(x, y, w, h, '', edge=edge, fill=fill, dashed=dashed)
    d.label(x + w / 2, y + h * .36, title, MODULE, color=tcolor, weight='bold')
    d.label(x + w / 2, y + h * .72, sub, NOTE, color=INK)

# 1 Ask
cw = 40.0
two_line(cols[0], by, cw, bh, 'Claude Code Desktop', 'plans · decides', BLUE, BLUE_FILL, BLUE)
two_line(cols[0], 48.0, cw, 10.0, 'You approve', 'anything blocked', ORANGE, ORANGE_FILL, ORANGE,
         dashed=True)

# 2 Route
rw = 42.0
two_line(cols[1], by, rw, bh, 'delegate router', 'delegate.ps1 · delegate.sh', GREY, GREY_FILL)
d.box(cols[1], 48.0, rw, 10.0, 'modes: read · write · turbo', edge=GREY, fill='#FFFFFF',
      size=NOTE)
kit.arrow(d, [(cols[0] + cw, mid), (cols[1] - .5, mid)], 'inference', 'task')

# 3 Delegate: three agents in fallback order
aw = 44.0
agents = (('1  agy · Antigravity', 'Gemini 4 Hydrogen / Neon'),
          ('2  Codex', 'gpt-6-luna'),
          ('3  OpenCode', 'free models'))
rows = (15.0, 31.0, 47.0)
for (t, s), y in zip(agents, rows):
    two_line(cols[2], y, aw, 11.0, t, s, TEAL, TEAL_FILL, TEAL)
bus = cols[2] - 5.0
rx = cols[1] + rw
d.ax.add_line(Line2D([bus, bus], [d.Y(rows[0] + 5.5), d.Y(rows[0] + 5.5)], lw=0))
kit.arrow(d, [(rx, mid), (bus, mid), (bus, rows[0] + 5.5), (cols[2] - .5, rows[0] + 5.5)],
          'inference')
# fallback: orange dashed, downwards between the agent boxes
fx = cols[2] + aw / 2
for y0 in rows[:2]:
    kit.arrow(d, [(fx, y0 + 11.0), (fx, y0 + 16.0 - .5)], 'supervision')
d.label(fx + 2.0, rows[0] + 13.5, 'quota · rate limit · error', NOTE - .5, color=ORANGE, ha='left')
d.label(fx + 2.0, rows[1] + 13.5, 'quota · rate limit · error', NOTE - .5, color=ORANGE, ha='left')

# 4 Verify
vx, vw = cols[3], c.w - cols[3] - 4.0
two_line(vx, by, vw, bh, 'Claude', 'verifies', BLUE, BLUE_FILL, BLUE)
vbus = cols[2] + aw + 3.0
for y in rows:
    yc = y + 5.5
    kit.arrow(d, [(cols[2] + aw, yc), (vbus, yc)], 'measurement') if False else None
    d.ax.add_line(Line2D([cols[2] + aw, vbus], [d.Y(yc), d.Y(yc)], color=GREY, lw=.55, zorder=5))
d.ax.add_line(Line2D([vbus, vbus], [d.Y(rows[0] + 5.5), d.Y(rows[2] + 5.5)], color=GREY, lw=.55,
                     zorder=5))
kit.arrow(d, [(vbus, mid), (vx - .5, mid)], 'measurement')

# return path over the top: verified result back to Claude
ry_ = 11.0
kit.arrow(d, [(vx + vw / 2, by), (vx + vw / 2, ry_), (cols[0] + cw / 2, ry_),
              (cols[0] + cw / 2, by - .5)], 'measurement', 'summary + diff to you', side='above')

# legend (custom kinds for this figure)
x = 4.0
ly = H - 3.5
for color, ls, text in ((kit.DARK, '-', 'delegate'), (ORANGE, (0, (2.4, 1.6)), 'fall through to next'),
                        (GREY, '-', 'result returns')):
    c.ax.add_line(Line2D([x, x + 6.0], [d.Y(ly), d.Y(ly)], color=color, lw=.8, ls=ls, zorder=6))
    t = d.label(x + 7.2, ly, text, NOTE - .5, color=INK, ha='left')
    x = c.extent(t)[2] + 5.0

caption = ('**agent-connector lets Claude hand bulk work to cheaper local agents and fall '
           'back automatically when one runs out of quota.** (1) Ask: Claude Code plans and '
           'decides. (2) Route: a router script (PowerShell on Windows, bash on macOS) picks the '
           'mode (read, write or turbo). (3) Delegate: the task goes to agy (Gemini 4 Hydrogen or '
           'Neon), then Codex, then OpenCode; a quota, rate-limit or network error moves it to '
           'the next agent. (4) Verify: Claude checks the output before reporting to you. '
           'Blue marks the orchestrator, teal the helper agents, grey the router, orange '
           'anything that needs your approval. Conceptual diagram; no measured values.')
kit.finish(c, a.out, 'architecture', caption, {'font_file': font, 'data_source': None})
