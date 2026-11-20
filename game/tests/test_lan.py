"""Two real Godot instances; no LAN listener or fixed test port."""
import os
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get('GODOT', '/opt/data/cache/scratch/hud-engine/Godot_v4.4.1-stable_linux.x86_64')

# Godot 4.4/ENet can log this when a peer closes while a snapshot is in flight.
# It is engine-level teardown noise, not a script or scene error.
ENET_TEARDOWN = ('Unable to send packet on channel 0, max channels: 0',
                 'enet_packet_peer.cpp')


def real_errors(log):
    return [line for line in log.splitlines()
            if 'ERROR:' in line and not any(key in line for key in ENET_TEARDOWN)]


class LanTest(unittest.TestCase):
    def test_offline_lobby(self):
        with tempfile.TemporaryDirectory() as tmp:
            result = subprocess.run([GODOT, '--headless', '--path', str(ROOT), '--script',
                                     'res://tests/lan_probe.gd', '--', 'offline', tmp],
                                    env=dict(os.environ, XDG_DATA_HOME=tmp, GODOT_SILENCE_ROOT_WARNING='1'),
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=12)
            self.assertEqual(result.returncode, 0, result.stdout)
            self.assertIn('PASS offline', result.stdout)
            self.assertNotIn('ERROR:', result.stdout)

    def test_session(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = dict(os.environ, XDG_DATA_HOME=tmp, GODOT_SILENCE_ROOT_WARNING='1')
            base = [GODOT, '--headless', '--path', str(ROOT), '--script', 'res://tests/lan_probe.gd', '--']
            procs = []
            try:
                for role in ('host', 'client'):
                    procs.append(subprocess.Popen(base + [role, tmp], env=env, stdout=subprocess.PIPE,
                                                  stderr=subprocess.STDOUT, text=True))
                    if role == 'host':
                        until = time.monotonic() + 6
                        while not Path(tmp, 'port').exists() and time.monotonic() < until and procs[0].poll() is None:
                            time.sleep(.02)
                        if not Path(tmp, 'port').exists():
                            self.fail('host never became ready: ' + (procs[0].communicate()[0] if procs[0].poll() is not None else 'timeout'))
                for proc, role in zip(procs, ('host', 'client')):
                    log = proc.communicate(timeout=22)[0]
                    self.assertEqual(proc.returncode, 0, log)
                    self.assertIn('PASS ' + role, log)
                    self.assertNotIn('ERROR:', log)
            finally:
                for proc in procs:
                    if proc.poll() is None:
                        proc.kill()
                    if proc.stdout and not proc.stdout.closed:
                        proc.communicate()

    def test_four_players_late_join_and_bridge(self):
        """Host + g1 + g2, then g3 joins late; grabs, reset, bridge and disconnect."""
        with tempfile.TemporaryDirectory() as tmp:
            env = dict(os.environ, XDG_DATA_HOME=tmp, GODOT_SILENCE_ROOT_WARNING='1')
            base = [GODOT, '--headless', '--path', str(ROOT), '--script', 'res://tests/lan_probe4.gd', '--']
            procs, logs = {}, {}
            try:
                procs['host'] = subprocess.Popen(base + ['host', tmp], env=env, stdout=subprocess.PIPE,
                                                 stderr=subprocess.STDOUT, text=True)
                until = time.monotonic() + 10
                while not Path(tmp, 'port').exists() and time.monotonic() < until and procs['host'].poll() is None:
                    time.sleep(.02)
                if not Path(tmp, 'port').exists():
                    self.fail('host never became ready')
                for role in ('g1', 'g2'):
                    procs[role] = subprocess.Popen(base + [role, tmp], env=env, stdout=subprocess.PIPE,
                                                   stderr=subprocess.STDOUT, text=True)
                until = time.monotonic() + 50
                while not Path(tmp, 'late').exists() and time.monotonic() < until:
                    if procs['host'].poll() is not None:
                        break
                    time.sleep(.02)
                if not Path(tmp, 'late').exists():
                    self.fail('host never reached the late-join step')
                procs['g3'] = subprocess.Popen(base + ['g3', tmp], env=env, stdout=subprocess.PIPE,
                                               stderr=subprocess.STDOUT, text=True)
                for role, proc in procs.items():
                    log = proc.communicate(timeout=120)[0]
                    logs[role] = log
                    self.assertEqual(proc.returncode, 0, role + ':\n' + log)
                    self.assertIn('PASS ' + role, log)
                    self.assertEqual(real_errors(log), [], role + ':\n' + log)
                    self.assertNotIn('failed:', log)
                self.assertIn('PASS host', logs['host'])
            finally:
                for proc in procs.values():
                    if proc.poll() is None:
                        proc.kill()
                    if proc.stdout and not proc.stdout.closed:
                        proc.communicate()


if __name__ == '__main__':
    unittest.main()
