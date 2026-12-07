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
import shutil
import subprocess
import sys
import tempfile
import time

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
for name in ['manifest.json', 'BarWidget.qml', 'CannonButton.qml', 'CardFace.qml', 'engine.mjs']:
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
    # F switches to big mode: a large centred panel with the same game, scaled up.
    ipc('test', 'text', 'f')
    big = wait_for(lambda: (b := json.loads(ipc('test', 'big')))['mapped'] and b, 'big mode to map')
    assert ipc('geekkingcloud.gridcannon', 'isBig') == 'true' and ipc('geekkingcloud.gridcannon', 'isOpen') == 'true'
    assert big['width'] > compact['width'] * 1.2 and big['font'] > compact['font'] and big['gap'] > compact['gap'], (compact, big)
    card = big['card']
    assert card['width'] <= card['screenWidth'] and card['height'] <= card['screenHeight'], card
    assert card['height'] >= card['screenHeight'] * .75, f'big mode should fill most of the screen: {card}'
    assert snapshot()['game'] == fixtures['states'][1], 'big mode changed the game'
    ipc('test', 'action', 21)  # Draw from big mode
    played = snapshot()['game']
    ipc('geekkingcloud.gridcannon', 'toggleBig')
    wait_for(lambda: json.loads(ipc('test', 'popup'))['mapped'] and not json.loads(ipc('test', 'big'))['mapped'],
             'the compact popup to return')
    assert snapshot()['game'] == played and not snapshot()['big'], 'compact mode lost the game'
    ipc('geekkingcloud.gridcannon', 'close')
    wait_for(lambda: not snapshot()['opened'], 'the popup to close')
    time.sleep(.5)
    # QML warnings are "WARN scene"; plain WARNs are Commons probing an absent hyprctl.
    problems = [line for line in LOG.read_text().splitlines() if ' ERROR' in line or 'WARN scene' in line]
    assert not problems, '\n'.join(problems)
    print(f'SMOKE_PASS ({SUPPORTED[head]}): bar widget and game popup loaded, played in compact and big mode, switched between them and closed without QML errors')
finally:
    for p in reversed(processes):
        p.terminate()
        try:
            p.wait(timeout=5)
        except subprocess.TimeoutExpired:
            p.kill()
            p.wait()
    shutil.rmtree(runtime, ignore_errors=True)
