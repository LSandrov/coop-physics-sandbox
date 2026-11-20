"""Offline checks: resource wiring, jump envelope, and a real pit crossing."""
import configparser
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get('GODOT', '/opt/data/cache/scratch/hud-engine/Godot_v4.4.1-stable_linux.x86_64')


def constants():
    source = (ROOT / 'stage.gd').read_text() + (ROOT / 'player.gd').read_text()
    return {k: float(v) for k, v in re.findall(r'const (\w+) := ([0-9.]+)', source)}


class StageTests(unittest.TestCase):
    def test_room_requires_one_crate(self):
        for filename in ('stage.gd', 'player.gd'):
            self.assertTrue((ROOT / filename).is_file(), filename)
        values = constants()
        c, ledge = values['CRATE_SIZE'], values['LEDGE_HEIGHT']
        for hz in (30, 60, 120):
            v, y = values['JUMP_SPEED'], 0
            while v > 0:
                y += v / hz
                v -= values['GRAVITY'] / hz
            self.assertLess(y + 0.15, ledge)
            self.assertGreater(y - 0.1, max(c, ledge - c))

    def test_scene_and_android_identity(self):
        cfg = configparser.ConfigParser()
        self.assertTrue(cfg.read(ROOT / 'export_presets.cfg'))
        self.assertNotEqual(cfg['preset.0.options']['package/unique_name'], '"com.lsandrov.coopphysicssmoke"')
        project = (ROOT / 'project.godot').read_text()
        scene = ROOT / re.search(r'run/main_scene="res://([^"]+)"', project)[1]
        for path in re.findall(r'path="res://([^"]+)"', scene.read_text()):
            self.assertTrue((ROOT / path).is_file(), path)

    def test_pit_is_wide_and_bridged_by_a_board(self):
        values = constants()
        gap = values['PIT_FAR'] - values['PIT_NEAR']
        # A running jump covers SPEED * airtime; the capsule can overhang a rim.
        reach = values['SPEED'] * 2 * values['JUMP_SPEED'] / values['GRAVITY'] + 0.64
        self.assertGreater(gap, reach, 'pit is jumpable')
        self.assertGreaterEqual(values['BOARD_LENGTH'] - gap, 0.6, 'board too short for the pit')
        with tempfile.TemporaryDirectory() as tmp:
            result = subprocess.run(
                [GODOT, '--headless', '--path', str(ROOT), '--script', 'res://tests/pit_probe.gd'],
                env=dict(os.environ, XDG_DATA_HOME=tmp, GODOT_SILENCE_ROOT_WARNING='1'),
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=90)
            self.assertEqual(result.returncode, 0, result.stdout)
            for token in ('PASS pit-blocked', 'PASS pit-bridged', 'PASS pit-return',
                          'PASS pit-dismantle', 'PASS support-grab'):
                self.assertIn(token, result.stdout)
            self.assertNotIn('ERROR:', result.stdout)


if __name__ == '__main__':
    unittest.main()
