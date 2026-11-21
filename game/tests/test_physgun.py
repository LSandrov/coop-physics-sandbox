import os
import subprocess
import tempfile
import time
import unittest
from pathlib import Path
from test_stage import GODOT, ROOT, run_godot
from test_sandbox import real_errors


class PhysgunTests(unittest.TestCase):
    def test_offline_physics(self):
        result = run_godot(['--script', 'res://tests/physgun_probe.gd'])
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn('PASS physics', result.stdout)
        self.assertNotIn('ERROR:', result.stdout)

    def test_construction_offline(self):
        result = run_godot(['--script', 'res://tests/construction_probe.gd'])
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn('PASS construction', result.stdout)
        self.assertNotIn('ERROR:', result.stdout)

    def test_construction_late_join(self): self.room('construction', 'construction_room')

    def room(self, scenario, probe='tool_room'):
        with tempfile.TemporaryDirectory() as tmp:
            procs = {}
            def start(role):
                procs[role] = subprocess.Popen([GODOT, '--headless', '--path', str(ROOT),
                    '--script', f'res://tests/{probe}.gd', '--', role, tmp, scenario],
                    env=dict(os.environ, XDG_DATA_HOME=tmp, GODOT_SILENCE_ROOT_WARNING='1'),
                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            try:
                start('host')
                for role in ('g1', 'g2', 'g3'): start(role)
                if scenario == 'ownership':
                    until = time.monotonic() + 35
                    while not Path(tmp, 'vacant').exists() and time.monotonic() < until and procs['host'].poll() is None:
                        time.sleep(.02)
                    if Path(tmp, 'vacant').exists(): start('replacement')
                for role, proc in procs.items():
                    log = proc.communicate(timeout=45)[0]
                    self.assertEqual(proc.returncode, 0, role + log)
                    self.assertIn('PASS ' + role, log)
                    self.assertFalse(real_errors(log), log)
            finally:
                for proc in procs.values():
                    if proc.poll() is None: proc.kill()
                    if not proc.stdout.closed: proc.communicate()

    def test_guest_physgun_four_peers(self): self.room('tool')

    def test_new_guest_in_reused_slot(self): self.room('ownership')
