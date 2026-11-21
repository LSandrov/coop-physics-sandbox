"""Pistol: a fictional arcade tool that only breaks wooden boards."""
import os
import subprocess
import tempfile
import time
import unittest
from pathlib import Path
from test_stage import GODOT, ROOT, run_godot
from test_sandbox import real_errors


class PistolTests(unittest.TestCase):
    def test_offline_targets_feedback_and_reset(self):
        result = run_godot(['--script', 'res://tests/pistol_probe.gd'], timeout=180)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn('PASS pistol', result.stdout)
        self.assertEqual(real_errors(result.stdout), [], result.stdout)

    def test_offline_weld_rope_cleanup_and_held_partner(self):
        result = run_godot(['--script', 'res://tests/pistol_link_probe.gd'], timeout=180)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn('PASS pistol-links', result.stdout)
        self.assertEqual(real_errors(result.stdout), [], result.stdout)

    def test_guest_shot_late_join_and_reset(self):
        """g1 fires at a crate then a welded board; g3 joins after the break."""
        with tempfile.TemporaryDirectory() as tmp:
            env = dict(os.environ, XDG_DATA_HOME=tmp, GODOT_SILENCE_ROOT_WARNING='1')
            base = [GODOT, '--headless', '--path', str(ROOT), '--script',
                    'res://tests/pistol_room.gd', '--']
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
                self.assertIn('host: guest shot broke one board', logs['host'])
                self.assertIn('g3: late roster ok boards=2', logs['g3'])
                self.assertIn('host: reset restored three boards', logs['host'])
            finally:
                for proc in procs.values():
                    if proc.poll() is None:
                        proc.kill()
                    if proc.stdout and not proc.stdout.closed:
                        proc.communicate()


if __name__ == '__main__':
    unittest.main()
