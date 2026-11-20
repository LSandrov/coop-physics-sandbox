"""Sandbox step 1: offline catalogue plus a four-process LAN room."""
import os
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get('GODOT', '/opt/data/cache/scratch/hud-engine/Godot_v4.4.1-stable_linux.x86_64')

ENET_TEARDOWN = ('Unable to send packet on channel 0, max channels: 0',
                 'enet_packet_peer.cpp')


def real_errors(log):
    return [line for line in log.splitlines()
            if 'ERROR:' in line and not any(key in line for key in ENET_TEARDOWN)]


class SandboxTest(unittest.TestCase):
    def test_offline_spawn_delete_limit_reset(self):
        with tempfile.TemporaryDirectory() as tmp:
            result = subprocess.run(
                [GODOT, '--headless', '--path', str(ROOT), '--script',
                 'res://tests/sandbox_probe.gd'],
                env=dict(os.environ, XDG_DATA_HOME=tmp, GODOT_SILENCE_ROOT_WARNING='1'),
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120)
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertIn('PASS sandbox-offline', result.stdout)
            self.assertEqual(real_errors(result.stdout), [], result.stdout)

    def test_four_players_spawn_delete_limit_late_join_reset(self):
        """Host + g1 + g2 spawn concurrently; g3 joins with 60 props; reset."""
        with tempfile.TemporaryDirectory() as tmp:
            env = dict(os.environ, XDG_DATA_HOME=tmp, GODOT_SILENCE_ROOT_WARNING='1')
            base = [GODOT, '--headless', '--path', str(ROOT), '--script',
                    'res://tests/sandbox_probe4.gd', '--']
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
                self.assertIn('host: foreign delete refused', logs['host'])
                self.assertIn('host: unknown id refused', logs['host'])
                self.assertIn('host: limit refused and late join ok', logs['host'])
                self.assertIn('g3: late roster ok', logs['g3'])
            finally:
                for proc in procs.values():
                    if proc.poll() is None:
                        proc.kill()
                    if proc.stdout and not proc.stdout.closed:
                        proc.communicate()


if __name__ == '__main__':
    unittest.main()
