"""Garage stage: shared sandbox base, enclosed map, service pit, hinged gate,
map selection in the lobby, and a four-process LAN pass in the garage."""
import os
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

from test_stage import GODOT, ROOT, errors_in, run_godot
from test_sandbox import real_errors


class GarageTests(unittest.TestCase):
    def test_shared_base_not_a_second_copy(self):
        stage = (ROOT / 'stage.gd').read_text()
        garage = (ROOT / 'garage.gd').read_text()
        base = (ROOT / 'sandbox.gd').read_text()
        self.assertIn('extends "res://sandbox.gd"', stage)
        self.assertIn('extends "res://sandbox.gd"', garage)
        # One implementation of the shared systems: no copy in either map.
        for name in ('func spawn_for', 'func delete_for', 'func shoot_for',
                     'func reset_world', 'func apply_prop_roster', 'func update_hud'):
            self.assertEqual(base.count(name), 1, name)
            self.assertNotIn(name, stage, name)
            self.assertNotIn(name, garage, name)
        self.assertNotIn('lan.gd', garage)
        self.assertNotIn('controls.gd', garage)
        # Yard constants and scene names the old tests read stay in stage.gd.
        for name in ('PIT_NEAR', 'PIT_FAR', 'BOARD_LENGTH', 'LEDGE_HEIGHT',
                     'YARD_WIDTH', 'MEZZ_HEIGHT', 'BACKYARD_TOP', 'FALL_Y'):
            self.assertIn('const ' + name, stage, name)

    def test_garage_boots_without_errors(self):
        scene = run_godot(['Garage.tscn', '--quit-after', '120'], timeout=90)
        self.assertEqual(scene.returncode, 0, scene.stdout)
        self.assertEqual(errors_in(scene.stdout), [], scene.stdout)

    def test_garage_geometry_pit_escape_gate_and_tools(self):
        result = run_godot(['--script', 'res://tests/garage_probe.gd'], timeout=300)
        self.assertEqual(result.returncode, 0, result.stdout)
        for token in ('PASS garage-room', 'PASS garage-props', 'PASS garage-pit-blocked',
                      'PASS garage-pit-ladder', 'PASS garage-pit-crate',
                      'PASS garage-gate', 'PASS garage-links', 'PASS garage-pistol',
                      'PASS garage-limit', 'PASS garage'):
            self.assertIn(token, result.stdout)
        self.assertEqual(real_errors(result.stdout), [], result.stdout)

    def test_map_cards_select_the_host_map(self):
        result = run_godot(['--script', 'res://tests/map_probe.gd'], timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout)
        for token in ('PASS map-cards', 'PASS map-unknown', 'PASS map-offline'):
            self.assertIn(token, result.stdout)
        self.assertEqual(real_errors(result.stdout), [], result.stdout)

    def test_four_processes_in_the_garage(self):
        """Host + g1 + g2, host pulls the gate, late g3 joins the same garage."""
        with tempfile.TemporaryDirectory() as tmp:
            env = dict(os.environ, XDG_DATA_HOME=tmp, GODOT_SILENCE_ROOT_WARNING='1')
            base = [GODOT, '--headless', '--path', str(ROOT), '--script',
                    'res://tests/garage_lan.gd', '--']
            procs, logs = {}, {}
            try:
                procs['host'] = subprocess.Popen(base + ['host', tmp], env=env,
                                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                until = time.monotonic() + 10
                while not Path(tmp, 'port').exists() and time.monotonic() < until and procs['host'].poll() is None:
                    time.sleep(.02)
                if not Path(tmp, 'port').exists():
                    self.fail('host never became ready')
                for role in ('g1', 'g2'):
                    procs[role] = subprocess.Popen(base + [role, tmp], env=env,
                                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                until = time.monotonic() + 90
                while not Path(tmp, 'late').exists() and time.monotonic() < until:
                    if procs['host'].poll() is not None:
                        break
                    time.sleep(.02)
                if not Path(tmp, 'late').exists():
                    host_log = procs['host'].communicate(timeout=5)[0] if procs['host'].poll() is not None else ''
                    self.fail('host never reached the late-join step\n' + host_log)
                procs['g3'] = subprocess.Popen(base + ['g3', tmp], env=env,
                                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                for role, proc in procs.items():
                    logs[role] = proc.communicate(timeout=180)[0]
                for role, proc in procs.items():
                    log = logs[role]
                    self.assertEqual(proc.returncode, 0, role + ':\n' + log)
                    self.assertIn('PASS ' + role, log)
                    self.assertEqual(real_errors(log), [], role + ':\n' + log)
                    self.assertNotIn('failed:', log)
                self.assertIn('host: unknown map refused', logs['host'])
                self.assertIn('host: gate swung', logs['host'])
                self.assertIn('g1: gate replication ok', logs['g1'])
                self.assertIn('g1: guest cannot override the map', logs['g1'])
                self.assertIn('g3: late garage ok', logs['g3'])
            finally:
                for proc in procs.values():
                    if proc.poll() is None:
                        proc.kill()
                    if proc.stdout and not proc.stdout.closed:
                        proc.communicate()


if __name__ == '__main__':
    unittest.main()
