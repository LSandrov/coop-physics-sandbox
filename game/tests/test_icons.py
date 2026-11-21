"""Picture UI: every action, prop and HUD tally leads with a pictogram.

A child who cannot read has to recognise the whole sandbox by shape alone, so
these checks are about pictures, not words: files exist, Godot loads them at
96x96, every panel button carries one, and the tool_status table picks the
right art for every state.
"""
import os
import re
import subprocess
import unittest
from pathlib import Path

from test_stage import GODOT, ROOT, run_godot
from test_sandbox import real_errors

ICON_DIR = ROOT / 'icons'

REQUIRED = [
    'hand-grab', 'hand-release', 'throw', 'jump', 'physgun', 'pistol', 'weld',
    'rope', 'delete-last', 'reset-all', 'close', 'spawn-panel',
    'select-first', 'select-second', 'cancel-selection', 'aim-target', 'fire',
    'tool-to-gun', 'gun-to-hand',
    'crate-small', 'crate-big', 'plank', 'barrel', 'tire', 'ladder', 'board',
    'support', 'map-yard', 'map-garage',
]

# One row per sampled tool_status: (grab, throw, jump, tool, reticle).
RESTING_ROW = ('hand-grab', 'throw', 'jump', 'tool-to-gun', '')
PHYSGUN_ROW = ('hand-grab', 'throw', 'jump', 'gun-to-hand', 'physgun')
SELECT_ONE = ('select-first', 'cancel-selection', 'jump', 'tool-to-gun', 'weld')
SELECT_TWO = ('select-second', 'cancel-selection', 'jump', 'tool-to-gun', 'weld')
ROPE_ONE = ('select-first', 'cancel-selection', 'jump', 'tool-to-gun', 'rope')
ROPE_TWO = ('select-second', 'cancel-selection', 'jump', 'tool-to-gun', 'rope')
PISTOL_ROW = ('fire', 'pistol', 'jump', 'tool-to-gun', 'aim-target')

EXPECTED_STATES = {
    -1: RESTING_ROW,
    0: PHYSGUN_ROW, 1: PHYSGUN_ROW, 2: PHYSGUN_ROW,
    3: ('hand-release', 'throw', 'jump', 'gun-to-hand', 'physgun'),
    4: SELECT_ONE, 5: SELECT_ONE, 6: SELECT_ONE,
    7: SELECT_TWO, 9: SELECT_TWO,
    10: ROPE_ONE, 11: ROPE_ONE, 12: ROPE_ONE,
    13: ROPE_TWO, 15: ROPE_TWO,
    20: PISTOL_ROW, 21: PISTOL_ROW, 22: PISTOL_ROW, 23: PISTOL_ROW,
}

PANEL_BUTTONS = {
    'SpawnToggle', 'DeleteLast', 'ReturnAll', 'Close', 'ReturnRoom',
    'Spawn_small_crate', 'Spawn_big_crate', 'Spawn_plank', 'Spawn_barrel',
    'Spawn_tire', 'Spawn_ladder', 'weld', 'rope', 'pistol',
}

_CACHE = {}


def probe():
    if 'run' not in _CACHE:
        _CACHE['run'] = run_godot(['--script', 'res://tests/icons_probe.gd'], timeout=240)
    return _CACHE['run']


def rows(log, prefix):
    return [line.split() for line in log.splitlines() if line.startswith(prefix)]


def fields(row):
    out = {}
    for token in row[1:]:
        key, _, value = token.partition('=')
        out[key] = value
    return out


class IconTests(unittest.TestCase):
    def test_required_icons_are_flat_white_svgs(self):
        for icon in REQUIRED:
            path = ICON_DIR / (icon + '.svg')
            self.assertTrue(path.is_file(), 'missing icon ' + icon)
            svg = path.read_text()
            self.assertLessEqual(path.stat().st_size, 2048, icon + ' is too heavy')
            self.assertIn('viewBox="0 0 96 96"', svg, icon)
            self.assertNotIn('<text', svg, icon + ' must not use a font')
            self.assertNotIn('fill="#000', svg, icon + ' has dark ink')
            self.assertNotIn('fill="black"', svg, icon + ' has dark ink')
            self.assertIn('#fff', svg, icon + ' has no white ink')

    def test_every_id_the_game_asks_for_exists(self):
        """No stray load() of a picture that was never drawn."""
        source = (ROOT / 'controls.gd').read_text() + (ROOT / 'stage.gd').read_text()
        kebab = set(re.findall(r'"([a-z]+(?:-[a-z]+)+)"', source))
        self.assertTrue(kebab, 'no icon ids found in the UI source')
        for icon in sorted(kebab):
            self.assertTrue((ICON_DIR / (icon + '.svg')).is_file(),
                            'controls/stage reference a missing icon: ' + icon)
        tables = re.findall(r'const (?:ACTION_ICONS|PROP_ICONS) := \{(.*?)\}', source, re.S)
        self.assertEqual(len(tables), 2, 'icon tables missing')
        for body in tables:
            for icon in re.findall(r':\s*"([a-z0-9-]+)"', body):
                self.assertTrue((ICON_DIR / (icon + '.svg')).is_file(), icon)

    def test_godot_loads_every_icon_at_96(self):
        result = probe()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn('PASS icons', result.stdout)
        self.assertEqual(real_errors(result.stdout), [], result.stdout)
        disk = [fields(row) for row in rows(result.stdout, 'DISK')]
        self.assertEqual(len(disk), 1, result.stdout)
        self.assertEqual(int(disk[0]['count']), len(REQUIRED))
        textures = [fields(row) for row in rows(result.stdout, 'TEX')]
        self.assertEqual(sorted(t['id'] for t in textures), sorted(REQUIRED))
        for tex in textures:
            self.assertEqual(tex['ok'], 'true', tex['id'])
            self.assertEqual(tex['size'], '96x96', tex['id'])
            self.assertEqual(tex['dark'], '0', tex['id'] + ' has dark ink')
            self.assertGreater(int(tex['ink']), 40, tex['id'] + ' is blank')

    def test_map_cards_are_picture_buttons(self):
        result = probe()
        self.assertEqual(result.returncode, 0, result.stdout)
        cards = {row[1].split('=')[1]: fields(row) for row in rows(result.stdout, 'CARD')}
        self.assertEqual(set(cards), {'MapYard', 'MapGarage'})
        for name, data in cards.items():
            self.assertEqual(data['ok'], 'true', name)
            self.assertTrue(data['has_icon'] == 'true', name)
            self.assertEqual(data['text'], "''", name)
            self.assertTrue(data['caption'], name)
        self.assertEqual(cards['MapYard']['icon'], 'map-yard')
        self.assertEqual(cards['MapGarage']['icon'], 'map-garage')

    def test_panel_buttons_are_pictures(self):
        result = probe()
        self.assertEqual(result.returncode, 0, result.stdout)
        buttons = {row[1].split('=')[1]: fields(row) for row in rows(result.stdout, 'BUTTON')}
        self.assertEqual(set(buttons), PANEL_BUTTONS)
        for name, data in buttons.items():
            self.assertEqual(data['ok'], 'true', name)
            self.assertEqual(data['has_icon'], 'true', name + ' has no icon')
            self.assertEqual(data['text'], "''", name + ' still labels itself with text')
            self.assertTrue(data['icon'], name + ' has no icon id')
            self.assertTrue(data['caption'], name + ' lost its small caption')
        for prop in re.findall(r'"id": "(\w+)"', (ROOT / 'stage.gd').read_text()):
            if prop in ('small_crate', 'big_crate', 'plank', 'barrel', 'tire', 'ladder'):
                self.assertIn('Spawn_' + prop, buttons)

    def test_props_and_tools_resolve_to_registered_icons(self):
        result = probe()
        props = [fields(row) for row in rows(result.stdout, 'PROP')]
        self.assertEqual(len(props), 6, result.stdout)
        for prop in props:
            self.assertEqual(prop['ok'], 'true', prop['id'])
            self.assertTrue(prop['icon'], prop['id'])
        hud = [fields(row) for row in rows(result.stdout, 'HUD')]
        self.assertTrue(hud and hud[0]['board_icon'] == 'true', result.stdout)
        self.assertTrue(hud[0]['count_icon'] == 'true', result.stdout)
        self.assertIn('Доски 3/3', result.stdout)

    def test_state_table_picks_the_right_picture(self):
        result = probe()
        self.assertEqual(result.returncode, 0, result.stdout)
        table = {}
        for row in rows(result.stdout, 'MAP'):
            data = fields(row)
            table[int(data['status'])] = (
                data['grab'], data['throw'], data['jump'], data['tool'], data['reticle'])
        self.assertEqual(table, EXPECTED_STATES)
        self.assertNotIn('MAP-MISSING', result.stdout)

    def test_panel_fits_and_icons_dominate(self):
        result = probe()
        panel = fields(rows(result.stdout, 'PANEL')[0])
        width, height = (int(v) for v in panel['size'].split('x'))
        view_w, view_h = (int(v) for v in panel['view'].split('x'))
        self.assertEqual(panel['small_buttons'], '0')
        self.assertLessEqual(width, view_w)
        self.assertLessEqual(height, view_h - 20, 'panel must leave a margin')
        area = fields(rows(result.stdout, 'ICONAREA')[0])
        self.assertGreaterEqual(int(area['prop'].rstrip('px')), 40)
        self.assertLessEqual(int(area['prop'].rstrip('px')), 66)

    def test_action_caption_sits_inside_its_tile(self):
        """The caption must not spill under the next button (it looked crooked)."""
        result = probe()
        self.assertEqual(result.returncode, 0, result.stdout)
        geom = [fields(row) for row in rows(result.stdout, 'GEOM')]
        self.assertEqual(len(geom), 4, result.stdout)
        for row in geom:
            self.assertEqual(row['inside'], 'true', row)
            self.assertEqual(row['on_screen'], 'true', row)
            self.assertGreaterEqual(int(row['art']), 40, row)
            self.assertLessEqual(float(row['strip_bottom']),
                                 float(row['rect_bottom']), row)

    def test_contact_sheet_builds(self):
        out = Path('/opt/data/cache/scratch/icon-sheet/icons.png')
        if out.exists():
            out.unlink()
        result = run_godot(['--script', 'res://tools/icon_sheet.gd'], timeout=180)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn('PASS icon-sheet %d icons' % len(REQUIRED), result.stdout)
        self.assertTrue(out.is_file())
        self.assertGreater(out.stat().st_size, 20000)
        self.assertIn('1080x1056', result.stdout)


if __name__ == '__main__':
    unittest.main()
