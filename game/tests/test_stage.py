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
    return {k: float(v) for k, v in re.findall(r'const (\w+) := (-?[0-9.]+)', source)}


def errors_in(log):
    return [line for line in log.splitlines() if 'ERROR' in line]


def run_godot(args, timeout=180):
    with tempfile.TemporaryDirectory() as tmp:
        return subprocess.run(
            [GODOT, '--headless', '--path', str(ROOT)] + args,
            env=dict(os.environ, XDG_DATA_HOME=tmp, GODOT_SILENCE_ROOT_WARNING='1'),
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=timeout)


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
        result = run_godot(['--script', 'res://tests/pit_probe.gd'], timeout=90)
        self.assertEqual(result.returncode, 0, result.stdout)
        for token in ('PASS pit-blocked', 'PASS pit-bridged', 'PASS pit-return',
                      'PASS pit-dismantle', 'PASS support-grab'):
            self.assertIn(token, result.stdout)
        self.assertNotIn('ERROR:', result.stdout)

    def test_map_grew_but_kept_the_pit(self):
        """The east wing doubles the yard; the pit and ledge do not move."""
        source = (ROOT / 'stage.gd').read_text()
        for name in ('EastFloor', 'Mezzanine', 'Ramp', 'ColumnA', 'ColumnB',
                     'BackyardFloor', 'CoverWall', 'Step%d'):
            self.assertIn(name, source, name)
        values = constants()
        # Inner usable width: 14 m before, 27.4 m now, same 14 m near-side depth.
        self.assertGreaterEqual(values['YARD_WIDTH'], 26.0)
        self.assertEqual(values['MEZZ_HEIGHT'], 2.6)
        self.assertLess(values['BACKYARD_TOP'], -1.0)
        # A sunken backyard must not read as a fall out of the world.
        self.assertLess(values['FALL_Y'], values['BACKYARD_TOP'] - 0.5)

    def test_surface_library_budget_and_one_shot(self):
        """Five shared materials, eight textures, built once from one call site."""
        library = (ROOT / 'materials.gd').read_text()
        self.assertIn('const MATERIAL_COUNT := 5', library)
        self.assertIn('const TEXTURE_COUNT := 8', library)
        self.assertEqual(len(re.findall(r'materials\["\w+"\] = _make', library)), 5)
        self.assertIn('static func shared()', library)
        self.assertIn('uv1_triplanar = true', library)
        stage = (ROOT / 'stage.gd').read_text()
        self.assertEqual(stage.count('SURFACES.shared()'), 1)
        # No material is created per box or per prop: the stage only asks the library.
        self.assertNotIn('StandardMaterial3D.new()', stage)
        self.assertNotIn('BoxMesh.new()', stage)
        for family in ('"wood"', '"metal"', '"concrete"', '"rubber"', '"paint"'):
            self.assertIn(family, library)

    def test_enlarged_yard_physics(self):
        """Mezzanine, backyard, spawn ring, shared textures, prop placement."""
        result = run_godot(['--script', 'res://tests/yard_probe.gd'], timeout=180)
        self.assertEqual(result.returncode, 0, result.stdout)
        for token in ('PASS yard-bodies', 'PASS yard-spawns', 'PASS yard-materials',
                      'PASS yard-shared-textures', 'PASS yard-mezzanine',
                      'PASS yard-mezz-spawn', 'PASS yard-edge-spawn',
                      'PASS yard-backyard', 'PASS yard-backyard-exit', 'PASS yard-reset'):
            self.assertIn(token, result.stdout)
        self.assertEqual(errors_in(result.stdout), [], result.stdout)
        measured = re.search(r'gen_ms=([0-9.]+)', result.stdout)
        self.assertIsNotNone(measured, result.stdout)
        # One-off cost at scene start; a phone may be several times slower.
        self.assertLess(float(measured[1]), 250.0)

    def test_scene_boots_without_errors(self):
        result = run_godot(['--quit-after', '120'], timeout=90)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(errors_in(result.stdout), [], result.stdout)
        yard = run_godot(['Stage1.tscn', '--quit-after', '120'], timeout=90)
        self.assertEqual(yard.returncode, 0, yard.stdout)
        self.assertEqual(errors_in(yard.stdout), [], yard.stdout)


if __name__ == '__main__':
    unittest.main()
