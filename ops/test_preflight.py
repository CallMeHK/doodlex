import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class PreflightTest(unittest.TestCase):
    def test_p0_only_staged_publishes_require_remote_rsync(self):
        for staged, installed in ((True, False), (True, True), (False, False)):
            with self.subTest(staged=staged, installed=installed), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                (root / "ops").mkdir()
                shutil.copy("ops/preflight", root / "ops")
                # Execute the real SSH command under sh with a controlled remote PATH.
                (root / "remote").mkdir()
                (root / "remote/basename").symlink_to(shutil.which("basename"))
                scripts = {
                    "ops/ssh": 'PATH="$PWD/remote" /bin/sh -c "$2"',
                    "remote/readlink": 'echo "/opt/doodlex/releases/$SHA"',
                    "git": 'test "$1" = merge-base',
                }
                if installed:
                    scripts["remote/rsync"] = "exit 0"
                for name, body in scripts.items():
                    path = root / name
                    path.write_text("#!/bin/sh\n" + body + "\n")
                    path.chmod(0o755)
                env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", SHA="a" * 40,
                           DOODLEX_PREFLIGHT_SMOKE="false", DOODLEX_PREFLIGHT_RSYNC=str(staged).lower())
                result = subprocess.run(["./ops/preflight", tmp, "b" * 40], cwd=root,
                                        env=env, capture_output=True, text=True)
                if staged and not installed:
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("rsync", result.stderr)
                    self.assertFalse((root / "old").exists())
                else:
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual((root / "old").read_text().strip(), env["SHA"])

    def test_p1_rehearsal_rejects_recovered_sqlite_lock_before_server_start(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "bin").mkdir()
            # Simulate the release's successful migration despite a pool startup error.
            for name, body in {
                "tar": 'cp -r "$TMPDIR/bin" .',
                "bin/doodlex": 'touch "$TMPDIR/evaluated"',
                "bin/migrate": 'test -f "$TMPDIR/evaluated" || exit 2; echo "Exqlite.Connection failed to connect: database is locked" >&2',
                "bin/server": 'touch "$TMPDIR/started"',
                "curl": "exit 0",
            }.items():
                script = root / name
                script.write_text("#!/bin/sh\n" + body + "\n")
                script.chmod(0o755)
            env = dict(os.environ, TMPDIR=tmp, PATH=f"{root}:{os.environ['PATH']}")
            result = subprocess.run(["./ops/test-release"], env=env, capture_output=True, timeout=8)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(b"SQLite lock", result.stderr)
            self.assertTrue((root / "evaluated").exists())
            self.assertFalse((root / "started").exists())
