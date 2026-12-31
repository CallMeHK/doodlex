import os
import sqlite3
from contextlib import closing
import subprocess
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


class ReleaseSnapshotTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.cache = self.root / "tmp/release-check"
        self.cache.mkdir(parents=True)
        self.enterContext(patch.object(release, "ROOT", self.root))
        self.enterContext(patch.object(release, "CACHE", self.cache))
        self.enterContext(patch.object(release, "prepare_dependencies"))
        self.enterContext(patch.object(release, "fingerprint", return_value="key"))
        self.enterContext(patch.object(release.subprocess, "check_output", return_value="a" * 40))
        self.run_command = self.enterContext(patch.object(release.subprocess, "run"))
        self.messages = self.enterContext(patch("builtins.print"))
        (self.root / "_build").mkdir()

    def test_p0_rejects_different_revision_before_export(self):
        with patch.dict(os.environ, DOODLEX_CHECK_REVISION="b" * 40):
            with self.assertRaisesRegex(SystemExit, "HEAD differs"):
                release.check(self.root, False)
        self.run_command.assert_not_called()

    def test_p1_parallel_checks_limit_schedulers_without_overriding_operator_flags(self):
        for parallel, override, expected in (
            (True, None, "+S 4:4 +sbwt none +sbwtdcpu none +sbwtdio none"),
            (True, "+S 2:2", "+S 2:2"),
            (False, None, None),
        ):
            with self.subTest(parallel=parallel, override=override), patch.dict(os.environ):
                os.environ.pop("ERL_FLAGS", None)
                os.environ.pop("DOODLEX_CHECK_REVISION", None)
                if parallel:
                    os.environ["DOODLEX_CHECK_REVISION"] = "a" * 40
                if override:
                    os.environ["ERL_FLAGS"] = override
                with tempfile.TemporaryDirectory(dir=self.cache) as tmp:
                    release.check(Path(tmp), False)
                command = self.run_command.call_args
                self.assertEqual(command.args[0], ("./check",))
                self.assertEqual(command.kwargs["env"].get("ERL_FLAGS"), expected)
                self.assertNotIn("DOODLEX_CHECK_REVISION", command.kwargs["env"])
                self.assertEqual(os.getenv("ERL_FLAGS"), override)

    def test_p1_warm_and_cold_checks_use_production_asset_installer(self):
        for cold in (False, True):
            with self.subTest(cold=cold), tempfile.TemporaryDirectory(dir=self.cache) as tmp:
                self.run_command.reset_mock()
                release.check(Path(tmp), cold)
                commands = [c.args[0] for c in self.run_command.call_args_list]
                self.assertEqual(commands[-3], ("./ops/asset-tools", str(self.root / "_build")))
                self.assertEqual(commands[-1], ("./check",))

    def test_p1_snapshot_opens_empty_wal_database_before_migrations(self):
        def command(cmd, **kwargs):
            if cmd == ("./check",):
                database = kwargs["cwd"] / "doodlex_test.db"
                self.assertTrue(database.exists())
                with closing(sqlite3.connect(database)) as db:
                    self.assertEqual(db.execute("PRAGMA journal_mode").fetchone(), ("wal",))
                    self.assertFalse(db.execute("SELECT name FROM sqlite_master").fetchall())

        self.run_command.side_effect = command
        with tempfile.TemporaryDirectory(dir=self.cache) as tmp:
            release.check(Path(tmp), False)

    def test_p1_failed_check_preserves_private_traces_after_snapshot_cleanup(self):
        error = subprocess.CalledProcessError(1, "./check")

        def command(cmd, **kwargs):
            if cmd == ("./check",):
                trace = kwargs["cwd"] / "test/browser/test-results/test-name/trace.zip"
                trace.parent.mkdir(parents=True)
                trace.write_bytes(b"diagnostic")
                raise error

        self.run_command.side_effect = command
        with tempfile.TemporaryDirectory(dir=self.cache) as tmp:
            with self.assertRaises(subprocess.CalledProcessError) as failure:
                release.check(Path(tmp), False)
        self.assertIs(failure.exception, error)
        trace, = self.cache.rglob("trace.zip")
        self.assertEqual(trace.read_bytes(), b"diagnostic")
        self.assertEqual(trace.relative_to(self.cache).parts[-3:], ("test-results", "test-name", "trace.zip"))
        self.assertEqual(trace.parents[2].stat().st_mode & 0o777, 0o700)
        self.assertIn(str(trace.parents[1]), str(self.messages.call_args_list))


class AssetToolsTest(unittest.TestCase):
    def test_p1_stale_binary_and_bad_download_are_rejected_before_mix(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            cache = root / "cache"
            cache.mkdir()
            stale = cache / "tailwind-linux-x64-4.3.5"
            stale.write_text("stale")
            # A failed checksum must trigger a download. This stub supplies bad bytes.
            curl = root / "curl"
            curl.write_text("#!/bin/sh\necho corrupt > _build/tailwind-linux-x64-4.3.5\n")
            curl.chmod(0o755)
            mix = root / "mix"
            mix.write_text("#!/bin/sh\ntouch mix-ran\n")
            mix.chmod(0o755)
            result = subprocess.run(
                [Path(__file__).with_name("asset-tools").resolve(), cache],
                cwd=root, env=dict(os.environ, PATH=f"{root}:{os.environ['PATH']}"),
                capture_output=True, text=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Ignoring stale tailwind", result.stderr)
            self.assertEqual((root / "_build/tailwind-linux-x64-4.3.5").read_text(), "corrupt\n")
            self.assertFalse((root / "mix-ran").exists())
            self.assertEqual(stale.read_text(), "stale")
