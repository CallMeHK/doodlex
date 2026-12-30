"""Run over SSH as root on the single systemd droplet."""
from contextlib import closing
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import stat
import subprocess
import sys
import tempfile
import time
from urllib.request import urlopen
from urllib.error import URLError

ROOT = Path("/opt/doodlex")
RELEASES = ROOT / "releases"
CURRENT = ROOT / "current"
PREVIOUS = ROOT / "previous"
DB = Path("/var/lib/doodlex/doodlex.db")
BACKUPS = Path("/var/backups/doodlex")


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def migration_history(db):
    versions = {row[0] for row in db.execute("SELECT version FROM schema_migrations")}
    require(versions, "Missing schema history")
    return versions


def snapshot(source, destination):
    with closing(sqlite3.connect(source.as_uri() + "?mode=ro", uri=True)) as db, \
            closing(sqlite3.connect(destination)) as copy:
        db.backup(copy)
        require(copy.execute("PRAGMA integrity_check").fetchall() == [("ok",)], "Corrupt snapshot")
        return migration_history(copy)


def backup(old, stopped=False):
    BACKUPS.mkdir(mode=0o700, exist_ok=True)
    directory = Path(tempfile.mkdtemp(prefix=time.strftime("%Y%m%dT%H%M%SZ-", time.gmtime()) + old.name + "-", dir=BACKUPS))
    if stopped:
        # Keep root-owned SQLite sidecars out of the service's state directory.
        with tempfile.TemporaryDirectory(dir=directory) as tmp:
            source = Path(tmp) / DB.name
            for suffix in ("", "-wal", "-journal"):
                path = DB.with_name(DB.name + suffix)
                if path.exists():
                    shutil.copyfile(path, source.with_name(path.name))
            versions = snapshot(source, directory / "doodlex.db")
    else:
        versions = snapshot(DB, directory / "doodlex.db")
    print("Verified backup", directory, file=sys.stderr, flush=True)
    return versions


def version(path):
    value = (path / "VERSION").read_text().strip()
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", value), "Invalid release version")
    return value


def migrations(path):
    priv = path / "lib" / ("doodlex-" + version(path)) / "priv"
    static = priv / "static"
    manifest = json.loads((static / "cache_manifest.json").read_text())["latest"]
    for asset in ["assets/app.js", "assets/app.css", "assets/utilities.css", *manifest]:
        require((static / manifest[asset]).is_file(), "Missing asset " + asset)
    files = (priv / "repo/migrations").glob("[0-9]*_*.exs")
    versions = [int(p.name.split("_", 1)[0]) for p in files]
    require(versions and len(set(versions)) == len(versions), "Missing or duplicate migrations")
    return set(versions)


def tree_digest(root):
    """Cover every relative name, type, mode and byte before changing permissions."""
    digest = hashlib.sha256()
    require(root.is_dir() and not root.is_symlink(), "Invalid upload directory")
    for path in sorted(root.rglob("*"), key=lambda p: str(p.relative_to(root))):
        info = path.lstat()
        mode = info.st_mode
        require(stat.S_ISDIR(mode) or (stat.S_ISREG(mode) and info.st_nlink == 1),
                "Unexpected file type or hard link in release")
        content = hashlib.sha256(path.read_bytes()).hexdigest() if stat.S_ISREG(mode) else ""
        digest.update(json.dumps([str(path.relative_to(root)), mode, content]).encode() + b"\n")
    return digest.hexdigest()


def unpack(sha, ver, archive, digest):
    require(re.fullmatch("[0-9a-f]{40}", sha), "Invalid commit")
    directory = archive.is_dir()
    actual = tree_digest(archive) if directory else hashlib.sha256(archive.read_bytes()).hexdigest()
    require(actual == digest, "Bad upload")
    target = RELEASES / sha
    if target.exists():
        require(version(target) == ver, "Release mismatch")
        return target
    with tempfile.TemporaryDirectory(dir=RELEASES) as tmp:
        stage = Path(tmp) / "release"
        if directory:
            archive.rename(stage)
        else:
            stage.mkdir()
            subprocess.run(["tar", "--no-same-owner", "-xzf", archive, "-C", stage], check=True)
        (stage / "VERSION").write_text(ver + "\n")
        subprocess.run(["chgrp", "-R", "doodlex", stage], check=True)
        subprocess.run(["chmod", "-R", "g+rX,o-rwx", stage], check=True)
        migrations(stage)
        stage.rename(target)
    return target


def switch(link, target):
    temp = link.with_suffix(".next")
    temp.unlink(missing_ok=True)
    temp.symlink_to(target)
    temp.replace(link)


def service(action):
    subprocess.run(["systemctl", action, "doodlex.service"], check=True)


def running(path):
    pid = subprocess.check_output(
        ["systemctl", "show", "-p", "MainPID", "--value", "doodlex"]
    ).decode().strip()
    proc = Path("/proc") / pid
    if not (proc / "exe").resolve().is_relative_to(path):
        return False
    return any(fd.resolve() == DB and fd.samefile(DB) for fd in (proc / "fd").iterdir())


def healthy(path):
    expected = f'<dd id="app-version">{version(path)}</dd>'
    deadline = time.monotonic() + 40
    while time.monotonic() < deadline:
        try:
            with urlopen("http://127.0.0.1:4000/health", timeout=2) as response:
                html = response.read().decode()
            if expected in html and "<h1>All systems operational</h1>" in html and running(path):
                return
        except (URLError, OSError):
            pass
        time.sleep(0.2)
    raise RuntimeError("Failed health, process or database check for " + path.name)


def migrate(target):
    subprocess.run([
        "systemd-run", "--quiet", "--wait", "--collect", "--uid=doodlex",
        "--property=EnvironmentFile=/etc/doodlex/environment",
        "--property=WorkingDirectory=" + str(target),
        "--property=PrivateTmp=yes", "--setenv=RELEASE_TMP=/tmp",
        "--setenv=RELEASE_DISTRIBUTION=none", "--setenv=DATABASE_PATH=" + str(DB),
        str(target / "bin/migrate")
    ], check=True)


def check_boot_guard(marker):
    # Read the loaded unit, including overrides, before taking the site offline.
    result = subprocess.check_output([
        "busctl", "--json=short", "get-property", "org.freedesktop.systemd1",
        "/org/freedesktop/systemd1/unit/doodlex_2eservice",
        "org.freedesktop.systemd1.Unit", "Conditions",
    ])
    # The condition must be mandatory (not a trigger) and negated.
    guard = ["ConditionPathExists", False, True, str(marker)]
    require(any(row[:4] == guard for row in json.loads(result)["data"]),
            "Install the migration guard in doodlex.service and reload systemd")


def sync_release_directory():
    fd = os.open(ROOT, os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def activate(old, target, rollback):
    marker = ROOT / "migration-pending"
    require(not marker.exists(), "Migration recovery required before deployment")
    require(target.parent == RELEASES and target.is_dir(), "Unknown release")
    wanted = migrations(target)
    if old == target:
        healthy(old)
        with closing(sqlite3.connect(DB.as_uri() + "?mode=ro", uri=True)) as db:
            require(migration_history(db) == wanted, "Unexpected live schema, inspect before deploying")
        return
    require(running(old), "Unexpected live executable or database handle")
    applied = backup(old)
    require(applied == migrations(old), "Unexpected live schema, inspect before switching")
    compatible = applied == wanted if rollback else applied <= wanted
    require(compatible, "Incompatible migration history")
    if applied != wanted:
        check_boot_guard(marker)
    safe_to_restart = True
    service("stop")
    try:
        if applied != wanted:
            # Capture every final write after the listener has drained.
            final = backup(old, stopped=True)
            # Persist the systemd boot guard before any schema change, even on abrupt exit.
            marker.touch(mode=0o600, exist_ok=False)
            safe_to_restart = False
            sync_release_directory()
            require(final == applied, "Schema changed during shutdown")
            migrate(target)
            require(backup(target, stopped=True) == wanted, "Migration history does not match target")
        switch(CURRENT, target)
        if not safe_to_restart:
            # Make the compatible pointer durable before allowing systemd to start.
            sync_release_directory()
            marker.unlink()
            sync_release_directory()
        service("start")
        healthy(target)
        switch(PREVIOUS, old)
    except Exception:
        try:
            if not safe_to_restart and not marker.exists():
                marker.touch(mode=0o600, exist_ok=False)
                sync_release_directory()
        finally:
            # A failed guard write must never leave the unhealthy release running.
            service("stop")
        if not safe_to_restart:
            print("Migration attempted or schema changed. Inspect schema and backup before manual recovery.", file=sys.stderr)
        else:
            switch(CURRENT, old)
            service("start")
            healthy(old)
            print("Restored", old.name, file=sys.stderr)
        raise


def main(args):
    with (ROOT / "deploy.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        old = CURRENT.resolve(strict=True)
        require(old.parent == RELEASES and old.name == args[0], "Live revision changed")
        rollback = args[1] == "rollback"
        if args[1] == "verify":
            target = old
        elif rollback:
            target = PREVIOUS.resolve(strict=True)
        else:
            target = unpack(args[1], args[2], Path(args[3]), args[4])
        activate(old, target, rollback)
        print("Healthy", target.name, version(target))


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--tree-digest":
        print(tree_digest(Path(sys.argv[2])))
    else:
        main(sys.argv[1:])
