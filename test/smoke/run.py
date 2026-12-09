#!/usr/bin/env python3
"""Headless smoke: the bar widget and game popup load and play in real Quickshell.

Usage: python3 test/smoke/run.py /path/to/omarchy-checkout
Runs a private headless Sway (no live desktop changes) and fails on any QML
error or warning, a popup that never maps, or engine state that differs from Node.
The checkout must be a supported release, run on that release's Qt/Quickshell:
v4.6.0 on Qt 6.12, v4.0.4 on Qt 6.11 / Quickshell 0.3.1. CI runs both in dated
Arch snapshots (see .github/workflows/test.yml).
"""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

from ink import components, ink, inked_columns, vertical_extent

ROOT = Path(__file__).resolve().parents[2]
TARGET = Path(sys.argv[1]).resolve()
SUPPORTED = {'1b37ae97a9c2f52ed8ad156182f6b6505175d10e': 'v4.6.0', 'c668141e9c42b13c80c9ca4ea108e11708c5e8a5': 'v4.0.4'}
head = subprocess.check_output(['git', '-C', str(TARGET), 'rev-parse', 'HEAD'], text=True).strip()
assert head in SUPPORTED, f'Omarchy {head} is not a supported release: {SUPPORTED}'
OUT = ROOT / 'test-results' / 'smoke'
shutil.rmtree(OUT, ignore_errors=True)
WORK = OUT / 'harness'
(WORK / 'Plugin').mkdir(parents=True)
for name in ['Commons', 'Ui']:
    shutil.copytree(TARGET / 'shell' / name, WORK / name)
for name in ['manifest.json', 'BarWidget.qml', 'CannonButton.qml', 'CardFace.qml', 'GridcannonMark.qml', 'engine.mjs']:
    shutil.copy(ROOT / name, WORK / 'Plugin' / name)
shutil.copy(ROOT / 'test/native/shell.qml', WORK / 'shell.qml')
subprocess.run(['node', str(ROOT / 'test/native/fixtures.mjs'), str(WORK / 'fixtures.json')], check=True)
fixtures = json.loads((WORK / 'fixtures.json').read_text())
home = OUT / 'home'
home.mkdir()
(OUT / 'sway.conf').write_text('output * mode 1200x900@60Hz\nxwayland disable\n')
LOG = OUT / 'quickshell.log'
# AF_UNIX socket paths are limited to 108 bytes; keep the runtime dir short.
runtime = Path(tempfile.mkdtemp(prefix='gc-'))
env = dict(os.environ, XDG_RUNTIME_DIR=str(runtime), HOME=str(home), OMARCHY_PATH=str(TARGET),
           WLR_BACKENDS='headless', WLR_HEADLESS_OUTPUTS='1', WLR_RENDERER='pixman',
           QT_QUICK_BACKEND='software', QT_QPA_PLATFORM='wayland')
env.pop('WAYLAND_DISPLAY', None)
env.pop('SWAYSOCK', None)
processes = []


def wait_for(check, what, seconds=20):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        value = check()
        if value:
            return value
        time.sleep(.1)
    raise AssertionError(f'Timed out waiting for {what}\n' + (LOG.read_text() if LOG.exists() else ''))


def ipc(target, method, *args):
    return subprocess.check_output(['quickshell', 'ipc', '-p', str(WORK / 'shell.qml'), 'call', target, method,
                                    *map(str, args)], env=env, stderr=subprocess.STDOUT, text=True, timeout=10).strip()


def snapshot():
    return json.loads(ipc('test', 'snapshot'))


def check_faces(label, dpr):
    """Every card's suit sits optically centred on its rank, and the hand's suit keeps clear of "Deck"."""
    shots_dir = OUT / 'faces' / label
    shots_dir.mkdir(parents=True)
    wait_for(lambda: json.loads(ipc('test', 'grabFaces', OUT / 'faces'))[0]['dpr'] == dpr, f'{label} at scale {dpr}')
    shots = json.loads(ipc('test', 'grabFaces', shots_dir))
    wait_for(lambda: all(Path(s['file']).exists() for s in shots), f'{label} face grabs')
    time.sleep(.3)
    cards, measured = [s for s in shots if s['name'] != 'status'], {}
    assert len(cards) >= 10 and any(s['name'] == 'hand' for s in cards), (label, [s['name'] for s in shots])
    for s in cards:
        grid = ink(s['file'])
        scale = s['dpr']
        assert abs(len(grid[0]) - s['width'] * scale) <= 1, (label, s, len(grid[0]))
        if not re.fullmatch(r'\d+|[JKA]', s['rank']):
            continue  # Cursor marks and Q's tail are not the figure height.
        split, end = round(s['rankWidth'] * scale), round((s['rankWidth'] + s['suitWidth']) * scale)
        rank, suit = vertical_extent(grid, 0, split), vertical_extent(grid, split, end)
        assert rank and suit, (label, s)
        centre = (rank[0] + rank[1]) / 2
        optical = suit[0] + s['optical'] * (suit[1] - suit[0])
        measured[s['name']] = {'card': s['rank'] + s['suit'], 'offset': round(optical - centre, 2)}
        # Within a device pixel; baseline-set fallback suits were 2-5 px low.
        assert abs(optical - centre) <= 1, f'{label} {s["name"]} {s["rank"]}{s["suit"]}: suit centre {optical:.1f}, rank centre {centre:.1f}, {s}'
    status = next(s for s in shots if s['name'] == 'status')
    grid = ink(status['file'])
    scale = status['dpr']
    columns = inked_columns(grid)
    deck = round(status['counts'][0] * scale)
    suit_right = max(x for x in columns if x < deck) + 1
    deck_left = min(x for x in columns if x >= deck)
    # The widest ink gap after "Deck" is the three spaces before the next count.
    counts = [x for x in columns if x >= deck]
    field_gap = max(b - a - 1 for a, b in zip(counts, counts[1:]))
    measured['handToDeck'], measured['fieldGap'] = deck_left - suit_right, field_gap
    (shots_dir / 'measured.json').write_text(json.dumps(measured, ensure_ascii=False, indent=1))
    # The hand's suit keeps as clear of "Deck" as one count does of the next.
    assert deck_left - suit_right >= field_gap - 2 * scale, f'{label}: hand suit {deck_left - suit_right}px from Deck, counts {field_gap}px apart'


def check_bar_icon(label, dpr):
    """The bar mark is nine complete, equal outlined squares filling its icon box, as the compositor shows it."""
    (OUT / 'bar').mkdir(exist_ok=True)
    shot = wait_for(lambda: (b := json.loads(ipc('test', 'barWidget')))['dpr'] == dpr and b, f'the bar at scale {dpr}')
    time.sleep(.5)  # The mark snaps to the pixel grid one event-loop turn after a move.
    shot['file'] = str(OUT / 'bar' / f'{label}.png')
    subprocess.run(['grim', '-s', str(dpr), shot['file']], env=env, check=True)
    full = ink(shot['file'])
    x0, y0 = int(shot['x'] * dpr), int(shot['y'] * dpr)
    grid = [row[x0:x0 + int(shot['width'] * dpr) + 1] for row in full[y0:y0 + int(shot['height'] * dpr) + 1]]
    boxes = components(grid)
    picture = '\n'.join(''.join('#' if v >= .35 else '+' if v >= .1 else '.' for v in row) for row in grid)
    found = f'{label}: {boxes}\n{picture}'
    assert len(boxes) == 9, f'{label}: expected 9 squares, found {len(boxes)} ink blobs {boxes}'
    size = boxes[0][2] - boxes[0][0]
    lines = set()
    for bx0, by0, bx1, by1 in boxes:
        assert bx1 - bx0 == size and by1 - by0 == size, f'unequal or non-square cells, {found}'
        # Every side complete: the outer ring of each box is fully inked.
        ring = [grid[by0][x] for x in range(bx0, bx1)] + [grid[by1 - 1][x] for x in range(bx0, bx1)] \
            + [grid[y][bx0] for y in range(by0, by1)] + [grid[y][bx1 - 1] for y in range(by0, by1)]
        assert min(ring) >= .35, f'a square has a broken side, {found}'
        # Each side's line width, read across the middle of the cell; hollow inside.
        mid_y, mid_x = (by0 + by1) // 2, (bx0 + bx1) // 2
        sides = [next((i for i in range(size) if grid[mid_y][bx0 + i] < .35), size),
                 next((i for i in range(size) if grid[mid_y][bx1 - 1 - i] < .35), size),
                 next((i for i in range(size) if grid[by0 + i][mid_x] < .35), size),
                 next((i for i in range(size) if grid[by1 - 1 - i][mid_x] < .35), size)]
        assert max(sides) < size, f'a square is filled, not outlined, {found}'
        lines.update(sides)
    assert len(lines) == 1, f'uneven line widths {lines}, {found}'
    columns, rows = sorted({b[0] for b in boxes}), sorted({b[1] for b in boxes})
    gaps = {b - a - size for a, b in zip(columns, columns[1:])} | {b - a - size for a, b in zip(rows, rows[1:])}
    assert len(columns) == 3 and len(rows) == 3 and len(gaps) == 1, f'uneven gaps {gaps}, {found}'
    # Most of the icon box (12 px in v4.6.0, an unscaled 16 px canvas in v4.0.4), a pixel short of it.
    extent = columns[-1] + size - columns[0]
    assert shot['span'] - 2 <= extent < shot['span'], f'{label}: mark spans {extent}px of its {shot["span"]}px box'
    measured = {'cell': size, 'line': lines.pop(), 'gap': gaps.pop(), 'extent': extent, 'box': shot['span']}
    (OUT / 'bar' / f'{label}.json').write_text(json.dumps(measured))
    return measured


try:
    with (OUT / 'sway.log').open('w') as log:
        processes.append(subprocess.Popen(['sway', '-c', str(OUT / 'sway.conf')], env=env,
                                          stdout=log, stderr=subprocess.STDOUT))
    socket = wait_for(lambda: next((p for p in runtime.glob('wayland-*') if not p.name.endswith('.lock')), None),
                      'headless Sway')
    env['WAYLAND_DISPLAY'] = socket.name
    with LOG.open('w') as log:
        processes.append(subprocess.Popen(['quickshell', '--no-color', '-p', str(WORK / 'shell.qml')], env=env,
                                          stdout=log, stderr=subprocess.STDOUT))
    wait_for(lambda: 'Configuration Loaded' in LOG.read_text(), 'the bar widget to load')
    assert ipc('geekkingcloud.gridcannon', 'isOpen') == 'false'
    ipc('test', 'fixture', 'start')
    ipc('geekkingcloud.gridcannon', 'open')
    popup = wait_for(lambda: (p := json.loads(ipc('test', 'popup')))['mapped'] and p, 'the game popup to map')
    assert popup['width'] > 0 and popup['text'] not in ('', 'Empty'), popup
    assert ipc('geekkingcloud.gridcannon', 'isOpen') == 'true'
    ipc('test', 'action', 22)  # Keep deal
    ipc('test', 'action', 21)  # Draw
    assert snapshot()['game'] == fixtures['states'][1], 'QML game state differs from the Node engine'
    compact = json.loads(ipc('test', 'popup'))
    # Card faces keep a small gap, scaled with the type, between rank and suit.
    assert compact['suit'] and compact['gap'] >= 1, compact
    check_faces('compact-1x', 1)
    # F switches to big mode: a large centred panel with the same game, scaled up.
    ipc('test', 'text', 'f')
    big = wait_for(lambda: (b := json.loads(ipc('test', 'big')))['mapped'] and b, 'big mode to map')
    assert ipc('geekkingcloud.gridcannon', 'isBig') == 'true' and ipc('geekkingcloud.gridcannon', 'isOpen') == 'true'
    assert big['width'] > compact['width'] * 1.2 and big['font'] > compact['font'] and big['gap'] > compact['gap'], (compact, big)
    card = big['card']
    assert card['width'] <= card['screenWidth'] and card['height'] <= card['screenHeight'], card
    assert card['height'] >= card['screenHeight'] * .75, f'big mode should fill most of the screen: {card}'
    assert snapshot()['game'] == fixtures['states'][1], 'big mode changed the game'
    check_faces('big-1x', 1)
    # The same on a fractional monitor scale, as on a 1.5x laptop panel.
    env['SWAYSOCK'] = str(next(runtime.glob('sway-ipc.*.sock')))
    subprocess.run(['swaymsg', 'output * scale 1.5'], env=env, check=True, stdout=subprocess.DEVNULL)
    check_faces('big-1.5x', 1.5)
    ipc('test', 'action', 21)  # Draw from big mode
    played = snapshot()['game']
    ipc('geekkingcloud.gridcannon', 'toggleBig')
    wait_for(lambda: json.loads(ipc('test', 'popup'))['mapped'] and not json.loads(ipc('test', 'big'))['mapped'],
             'the compact popup to return')
    assert snapshot()['game'] == played and not snapshot()['big'], 'compact mode lost the game'
    check_faces('compact-1.5x', 1.5)
    ipc('geekkingcloud.gridcannon', 'close')
    wait_for(lambda: not snapshot()['opened'], 'the popup to close')
    time.sleep(.5)
    # QML warnings are "WARN scene"; plain WARNs are Commons probing an absent hyprctl.
    problems = [line for line in LOG.read_text().splitlines() if ' ERROR' in line or 'WARN scene' in line]
    assert not problems, '\n'.join(problems)
    # The bar mark as the real shell draws it: Qt's OpenGL path (here on Mesa's
    # software rasterizer), not Qt Quick's software backend, which places
    # fractional-scale edges differently. A fresh shell, at 1x and then 1.5x.
    shell = processes.pop()
    shell.terminate()
    shell.wait(timeout=10)
    del env['QT_QUICK_BACKEND']
    env['LIBGL_ALWAYS_SOFTWARE'] = '1'
    LOG = OUT / 'quickshell-gl.log'
    with LOG.open('w') as log:
        processes.append(subprocess.Popen(['quickshell', '--no-color', '-p', str(WORK / 'shell.qml')], env=env,
                                          stdout=log, stderr=subprocess.STDOUT))
    wait_for(lambda: 'Configuration Loaded' in LOG.read_text(), 'the bar widget to load on OpenGL')
    bar_marks = {}
    for scale in (1, 1.5):
        subprocess.run(['swaymsg', f'output * scale {scale}'], env=env, check=True, stdout=subprocess.DEVNULL)
        bar_marks[f'{scale}x'] = check_bar_icon(f'bar-{scale}x', scale)
    problems = [line for line in LOG.read_text().splitlines() if ' ERROR' in line or 'WARN scene' in line]
    assert not problems, '\n'.join(problems)
    print(f'SMOKE_PASS ({SUPPORTED[head]}): bar widget and game popup loaded, played in compact and big mode at 1x and 1.5x with suits centred on ranks and a crisp bar mark {bar_marks}, switched between them and closed without QML errors')
finally:
    for p in reversed(processes):
        p.terminate()
        try:
            p.wait(timeout=5)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait()
    shutil.rmtree(runtime, ignore_errors=True)
