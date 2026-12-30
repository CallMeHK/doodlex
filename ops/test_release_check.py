import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, call, patch

import release_check as release


class ReleaseCacheTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.enterContext(patch("builtins.print"))
        root = Path(tmp.name)
        self.source = root / "source"
        self.cache = root / "cache"
        self.fresh = root / "fresh"
        for path in (self.source, self.cache, self.fresh):
            path.mkdir()
        for name in ("mix.exs", "mix.lock", ".tool-versions", "config/test.exs",
                     "deps/phoenix/priv/static.js", "_build/test/lib/phoenix/ebin/module.beam"):
            self.write(name)

    def write(self, name):
        path = self.source / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(name)

    def test_p1_dependency_inputs_and_runtime_invalidate_cache(self):
        key = release.fingerprint(self.source, "otp27")
        self.assertNotEqual(key, release.fingerprint(self.source, "otp28"))
        with patch.dict(os.environ, CFLAGS="-DTEST_FLAG"):
            self.assertNotEqual(key, release.fingerprint(self.source, "otp27"))
        for name in ("mix.exs", "mix.lock", ".tool-versions", "config/test.exs"):
            with self.subTest(name=name):
                (self.source / name).write_text("changed")
                self.assertNotEqual(key, release.fingerprint(self.source, "otp27"))
                self.write(name)

    def test_p1_warm_check_excludes_app_and_state(self):
        key = release.fingerprint(self.source, "otp27")
        excluded = ("VERSION", "lib/doodlex.ex", "_build/test/lib/doodlex/ebin/old.beam",
                    "_build/test/lib/doodlex/consolidated/protocol.beam", "doodlex_test.db",
                    "doodlex_test.db-wal", "priv/static/assets/app.js", ".secret")
        for name in excluded:
            self.write(name)
        self.assertEqual(key, release.fingerprint(self.source, "otp27"))
        release.save(self.source, self.cache, key)
        self.assertTrue(release.restore(self.fresh, self.cache, key))
        for name in excluded:
            self.assertFalse((self.fresh / name).exists(), name)
        self.assertTrue((self.fresh / "_build/test/lib/phoenix/ebin/module.beam").is_file())
        self.assertTrue((self.fresh / "deps/phoenix/priv/static.js").is_file())

    def test_p1_missing_mismatched_and_corrupt_caches_are_misses(self):
        self.assertFalse(release.restore(self.fresh, self.cache, "key"))
        release.save(self.source, self.cache, "key")
        self.assertFalse(release.restore(self.fresh, self.cache, "different"))
        (self.cache / "deps.tar").write_bytes(b"truncated")
        self.assertFalse(release.restore(self.fresh, self.cache, "key"))
        self.assertEqual(list(self.fresh.iterdir()), [])

    def test_p1_failed_cold_compile_does_not_replace_verified_cache(self):
        release.save(self.source, self.cache, "key")
        run = Mock(side_effect=[None, RuntimeError("compile failed")])
        with self.assertRaisesRegex(RuntimeError, "compile failed"):
            release.prepare_dependencies(self.fresh, self.cache, "key", True, run)
        self.assertEqual(run.call_args_list, [
            call("mix", "deps.get", "--only", "test", "--check-locked"),
            call("mix", "deps.compile"),
        ])
        self.assertTrue(release.restore(self.fresh, self.cache, "key"))

    def test_p1_miss_compiles_once_and_hit_skips_only_dependency_setup(self):
        run = Mock()
        release.prepare_dependencies(self.source, self.cache, "key", False, run)
        self.assertEqual(run.call_count, 2)
        run.reset_mock()
        release.prepare_dependencies(self.fresh, self.cache, "key", False, run)
        run.assert_not_called()
        self.assertTrue((self.fresh / "_build/test/lib/phoenix/ebin/module.beam").is_file())
