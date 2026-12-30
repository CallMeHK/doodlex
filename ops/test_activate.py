from pathlib import Path
import json
import sqlite3
import tempfile
import unittest
from unittest.mock import call, patch

import activate as app


class ReleaseTest(unittest.TestCase):
    def test_p1_packaged_migrations_ignore_formatter_and_check_assets(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "VERSION").write_text("1.2.3")
            priv = root / "lib/doodlex-1.2.3/priv"
            folder = priv / "repo/migrations"
            folder.mkdir(parents=True)
            (folder / ".formatter.exs").touch()
            (folder / "20241201_create_sessions.exs").touch()
            static = priv / "static"
            static.mkdir()
            assets = {"assets/" + name: name for name in ("app.js", "app.css", "utilities.css")}
            (static / "cache_manifest.json").write_text(json.dumps({"latest": assets}))
            for asset in assets.values():
                (static / asset).touch()
            self.assertEqual(app.migrations(root), {20241201})
            (static / "utilities.css").unlink()
            with self.assertRaisesRegex(RuntimeError, "Missing asset"):
                app.migrations(root)


class ActivationTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.marker = root / "migration-pending"
        self.enterContext(patch.object(app, "ROOT", root))
        self.old = root / "old"
        self.new = root / "new"
        self.old.mkdir()
        self.new.mkdir()
        for key, value in dict(RELEASES=root, CURRENT=root / "current",
                               PREVIOUS=root / "previous", BACKUPS=root / "backups",
                               DB=root / "live.db").items():
            self.enterContext(patch.object(app, key, value))
        app.switch(app.CURRENT, self.old)
        self.running = self.enterContext(patch.object(app, "running", return_value=True))
        condition = ["ConditionPathExists", False, True, str(self.marker), 0]
        self.bus = self.enterContext(patch.object(
            app.subprocess, "check_output", return_value=json.dumps({"data": [condition]})
        ))
        self.service = self.enterContext(patch.object(app, "service"))
        self.healthy = self.enterContext(patch.object(app, "healthy"))
        self.migrate = self.enterContext(patch.object(app, "migrate"))
        self.schema = self.enterContext(patch.object(app, "migrations", return_value={1}))
        self.db = sqlite3.connect(app.DB)
        self.addCleanup(self.db.close)
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.execute("CREATE TABLE schema_migrations(version INTEGER)")
        self.db.execute("INSERT INTO schema_migrations VALUES(1)")
        self.db.commit()

    def test_p0_rollback_keeps_wal_writes_and_swaps_pointers(self):
        app.activate(self.old, self.new, False)
        self.db.execute("CREATE TABLE live_data(value INTEGER)")
        self.db.execute("INSERT INTO live_data VALUES(42)")
        self.db.commit()
        app.activate(self.new, app.PREVIOUS.resolve(), True)
        self.assertEqual(app.CURRENT.resolve(), self.old)
        self.assertEqual(app.PREVIOUS.resolve(), self.new)
        snapshot = next(app.BACKUPS.glob("*-new-*/doodlex.db"))
        for path in [app.DB, snapshot]:
            db = sqlite3.connect(path)
            self.assertEqual(db.execute("SELECT * FROM live_data").fetchall(), [(42,)])
            db.close()
        self.migrate.assert_not_called()

    def test_p0_drift_blocks_backup_and_shutdown(self):
        self.running.return_value = False
        with self.assertRaisesRegex(RuntimeError, "Unexpected live"):
            app.activate(self.old, self.new, False)
        self.service.assert_not_called()
        self.assertFalse(app.BACKUPS.exists())

    def test_p1_final_backup_failure_restarts_before_migration(self):
        self.schema.side_effect = [{1, 2}, {1}]
        with patch.object(app, "backup", side_effect=[{1}, OSError("disk full")]):
            with self.assertRaisesRegex(OSError, "disk full"):
                app.activate(self.old, self.new, False)
        self.service.assert_called_with("start")
        self.healthy.assert_called_once_with(self.old)
        self.migrate.assert_not_called()

    def test_p0_schema_drift_at_shutdown_stays_stopped(self):
        self.schema.side_effect = [{1, 2}, {1}]
        with patch.object(app, "backup", side_effect=[{1}, {1, 3}]):
            with self.assertRaisesRegex(RuntimeError, "Schema changed"):
                app.activate(self.old, self.new, False)
        self.service.assert_called_with("stop")
        self.healthy.assert_not_called()
        self.migrate.assert_not_called()

    def test_p0_failed_start_recovers_previous_release(self):
        self.healthy.side_effect = [RuntimeError("unhealthy"), None]
        with self.assertRaisesRegex(RuntimeError, "unhealthy"):
            app.activate(self.old, self.new, False)
        self.assertEqual(app.CURRENT.resolve(), self.old)
        self.healthy.assert_called_with(self.old)

    def test_p0_incompatible_rollback_never_stops_service(self):
        self.schema.side_effect = [{2}, {1}]
        with self.assertRaisesRegex(RuntimeError, "Incompatible"):
            app.activate(self.old, self.new, True)
        self.service.assert_not_called()

    def test_p0_no_automatic_downgrade_after_migration(self):
        self.schema.side_effect = [{1, 2}, {1}]
        self.migrate.side_effect = RuntimeError("partial migration")
        with self.assertRaisesRegex(RuntimeError, "partial migration"):
            app.activate(self.old, self.new, False)
        self.assertTrue(self.marker.exists())
        self.service.assert_called_with("stop")
        self.healthy.assert_not_called()

    def test_p1_same_revision_rejects_missing_or_extra_migrations(self):
        for expected in ({1, 2}, {2}):
            with self.subTest(expected=expected):
                self.schema.return_value = expected
                with self.assertRaisesRegex(RuntimeError, "Unexpected live schema"):
                    app.activate(self.old, self.old, False)
        self.service.assert_not_called()
        self.migrate.assert_not_called()
        self.assertFalse(app.BACKUPS.exists())

    def test_p0_unloaded_boot_guard_blocks_migration_before_shutdown(self):
        self.schema.side_effect = [{1, 2}, {1}]
        self.bus.return_value = '{"data":[]}'
        with self.assertRaisesRegex(RuntimeError, "Install the migration guard"):
            app.activate(self.old, self.new, False)
        self.service.assert_not_called()
        self.migrate.assert_not_called()

    def test_p0_failed_post_migration_health_restores_guard(self):
        self.schema.side_effect = [{1, 2}, {1}]
        self.healthy.side_effect = RuntimeError("unhealthy")
        with patch.object(app, "backup", side_effect=[{1}, {1}, {1, 2}]):
            with self.assertRaisesRegex(RuntimeError, "unhealthy"):
                app.activate(self.old, self.new, False)
        self.assertTrue(self.marker.exists())
        self.service.assert_called_with("stop")

    def test_p0_marker_write_failure_still_stops_unhealthy_release(self):
        self.check_guard_failure(Path, "touch")

    def test_p0_marker_sync_failure_still_stops_unhealthy_release(self):
        self.check_guard_failure(app, "sync_release_directory")

    def check_guard_failure(self, owner, operation):
        self.schema.side_effect = [{1, 2}, {1}]

        def unhealthy(target):
            # Fail only the recovery write, after the new release has started.
            self.enterContext(patch.object(owner, operation, side_effect=OSError("disk full")))
            raise RuntimeError("unhealthy")

        self.healthy.side_effect = unhealthy
        with patch.object(app, "backup", side_effect=[{1}, {1}, {1, 2}]):
            with self.assertRaisesRegex(OSError, "disk full"):
                app.activate(self.old, self.new, False)
        self.assertEqual(self.service.call_args_list, [call("stop"), call("start"), call("stop")])
        self.assertEqual(app.CURRENT.resolve(), self.new)

    def test_p0_interrupted_migration_blocks_boot_and_later_deploys(self):
        self.schema.side_effect = [{1, 2}, {1}]

        def interrupted(target):
            self.assertTrue(self.marker.is_file())
            raise KeyboardInterrupt

        self.migrate.side_effect = interrupted
        with self.assertRaises(KeyboardInterrupt):
            app.activate(self.old, self.new, False)
        self.assertTrue(self.marker.is_file())
        unit = Path(__file__).with_name("doodlex.service").read_text()
        self.assertIn("ConditionPathExists=!/opt/doodlex/migration-pending", unit.splitlines())
        self.service.reset_mock()
        with self.assertRaisesRegex(RuntimeError, "recovery"):
            app.activate(self.old, self.old, False)
        self.service.assert_not_called()

    def test_p0_successful_migration_unblocks_only_the_new_release(self):
        self.schema.side_effect = [{1, 2}, {1}]

        def migrate(target):
            self.assertTrue(self.marker.exists())
            self.db.execute("INSERT INTO schema_migrations VALUES(2)")
            self.db.commit()

        def service(action):
            if action == "start":
                self.assertEqual(app.CURRENT.resolve(), self.new)
                self.assertFalse(self.marker.exists())

        self.migrate.side_effect = migrate
        self.service.side_effect = service
        app.activate(self.old, self.new, False)
        self.assertFalse(self.marker.exists())
        self.healthy.assert_called_once_with(self.new)

    def test_p0_incomplete_migration_keeps_boot_blocked(self):
        self.schema.side_effect = [{1, 2}, {1}]
        with self.assertRaisesRegex(RuntimeError, "Migration history"):
            app.activate(self.old, self.new, False)
        self.assertTrue(self.marker.exists())
        self.healthy.assert_not_called()

    def test_p1_same_revision_checks_without_restart(self):
        app.activate(self.old, self.old, False)
        self.service.assert_not_called()
        self.healthy.assert_called_once_with(self.old)
