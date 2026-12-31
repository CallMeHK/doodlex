import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import activate


class ReleaseSpeedTest(unittest.TestCase):
    def test_p0_copy_dest_reconstructs_without_mutating_previous(self):
        with tempfile.TemporaryDirectory() as tmp:
            old, new, stage = [Path(tmp) / name for name in ("old", "new", "stage")]
            old.mkdir()
            (old / "runtime").write_bytes(b"same")
            (old / "app").write_bytes(b"old")
            shutil.copytree(old, new)
            (new / "app").write_bytes(b"new")
            (new / "runtime").chmod(0o755)
            (new / "empty").mkdir()
            (old / "deleted").touch()
            expected = activate.tree_digest(new)
            subprocess.run(["rsync", "-rpcz", f"--copy-dest={old}", f"{new}/", f"{stage}/"], check=True)
            self.assertEqual(activate.tree_digest(stage), expected)
            self.assertFalse((old / "runtime").samefile(stage / "runtime"))
            (stage / "runtime").chmod(0o600)
            self.assertNotEqual(activate.tree_digest(stage), expected)
            (stage / "app").write_bytes(b"bad")
            with self.assertRaisesRegex(RuntimeError, "Bad upload"):
                activate.unpack("a" * 40, "1.0.0", stage, expected)
            self.assertEqual((old / "app").read_bytes(), b"old")
            (stage / "link").symlink_to(old / "app")
            with self.assertRaisesRegex(RuntimeError, "Unexpected file"):
                activate.tree_digest(stage)

    def test_p1_polling_retries_early_and_checks_the_running_process(self):
        with patch.object(activate, "urlopen") as request, patch.object(activate, "running") as running, \
                patch.object(activate, "version", return_value="1.0.0"), patch.object(activate.time, "sleep") as sleep:
            request.return_value.__enter__.return_value.read.return_value = (
                b'<dd id="app-version">1.0.0</dd><h1>All systems operational</h1>')
            running.side_effect = [False, True]
            activate.healthy(Path("release"))
            sleep.assert_called_once_with(0.2)
            self.assertEqual(running.call_count, 2)

    def test_p1_assets_verify_each_output_and_invalidate_changed_inputs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for path in ("mix.exs", "mix.lock", "config/config.exs", "assets/js/app.js",
                         "lib/view.ex", "_build/esbuild-linux-x64", "_build/tailwind-linux-x64-4.3.5"):
                target = root / path
                target.parent.mkdir(exist_ok=True, parents=True)
                target.touch()
            shutil.copy("ops/assets", root / "cache-assets")
            mix = root / "mix"
            mix.write_text("""#!/bin/bash
set -eu
echo "$*" >> tasks
for file in app.css utilities.css app.js; do echo "$file" > "priv/static/assets/$file"; done
""")
            mix.chmod(0o755)

            def build(**changes):
                env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", MIX_ENV="test",
                           NODE_ENV="development", DOODLEX_COLD="0")
                env.update(changes)
                shutil.rmtree(root / "priv", ignore_errors=True)
                result = subprocess.run(["./cache-assets", "cache"], cwd=root, env=env,
                                        capture_output=True, text=True, check=True)
                for file in ("app.css", "utilities.css", "app.js"):
                    self.assertEqual((root / "priv/static/assets" / file).read_text().strip(), file)
                return result.stdout.count("Verified ")

            self.assertEqual(build(), 0)
            self.assertEqual(build(), 3)
            (root / "cache/app.css").write_text("corrupt")
            self.assertEqual(build(), 2)
            self.assertEqual((root / "tasks").read_text().splitlines()[-1], "do tailwind admin")
            (root / "lib/view.ex").write_text("new class")
            self.assertEqual(build(), 1)
            for path in ("assets/js/app.js", "config/config.exs", "mix.lock", "_build/esbuild-linux-x64"):
                (root / path).write_text("changed")
                self.assertEqual(build(), 0)
            self.assertEqual(build(NODE_ENV="production"), 0)
            self.assertEqual(build(NODE_ENV="production", DOODLEX_COLD="1"), 0)
