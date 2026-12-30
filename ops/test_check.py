import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class CheckTest(unittest.TestCase):
    def test_p0_concurrent_local_suites_keep_filters_and_propagate_failures(self):
        for failure in ("none", "compile", "unit", "assets", "browser"):
            with self.subTest(failure=failure), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                shutil.copy("check", root)
                browser = root / "test/browser/node_modules/.bin/playwright"
                browser.parent.mkdir(parents=True)
                # p2 runs both local suites but avoids recursive deployment tests.
                for path, script in {
                    root / "mix": """
test "$MIX_ENV" = test
test -z "${PHX_SERVER+x}"
case "$1" in
  compile) test "$FAIL" != compile; touch compiled ;;
  test)
    test -f compiled
    test "$*" = "test --no-compile --only priority:p2"
    touch unit
    for i in $(seq 1 100); do
      test ! -f assets || break
      sleep 0.01
    done
    test -f assets
    touch finished
    test "$FAIL" != unit ;;
  assets.build)
    test -f compiled
    touch assets
    test "$FAIL" != assets
    touch built ;;
  *) exit 1 ;;
esac""",
                    browser: r"""
test -f built
test "$DOODLEX_PRECOMPILED" = 1
test "$5" = '@p[2]\b'
touch browser
test "$FAIL" != browser""",
                }.items():
                    path.write_text("#!/bin/sh\nset -eu\n" + script + "\n")
                    path.chmod(0o755)
                env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", FAIL=failure, PHX_SERVER="true")
                env.pop("DOODLEX_ASSET_CACHE", None)
                result = subprocess.run(["./check", "p2"], cwd=root, env=env,
                                        capture_output=True, timeout=8)
                self.assertEqual(result.returncode == 0, failure == "none", result.stderr)
                self.assertEqual((root / "finished").exists(), failure != "compile")
                self.assertEqual((root / "browser").exists(), failure not in ("compile", "assets"))
