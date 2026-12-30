"""Run all local checks on committed HEAD with isolated, reusable Mix dependencies."""
import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / "tmp" / "release-check"
BUILD_FLAGS = ("CC", "CFLAGS", "CPPFLAGS", "LDFLAGS", "ERL_COMPILER_OPTIONS",
               "ERL_FLAGS", "EXQLITE_USE_SYSTEM", "MIX_TARGET", "MIX_REBAR3")


def fingerprint(source, toolchain):
    inputs = [source / name for name in ("mix.exs", "mix.lock", ".tool-versions")]
    inputs.extend(sorted(p for p in (source / "config").rglob("*") if p.is_file()))
    files = {str(p.relative_to(source)): hashlib.sha256(p.read_bytes()).hexdigest() for p in inputs}
    flags = {key: os.getenv(key) for key in BUILD_FLAGS}
    return hashlib.sha256(json.dumps([files, toolchain, flags], sort_keys=True).encode()).hexdigest()


def checksum(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def save(source, cache, key):
    # Publish only the dependency compiler output. Never capture the app or test state.
    with tempfile.TemporaryDirectory(dir=cache) as tmp:
        archive = Path(tmp) / "deps.tar"
        subprocess.run(["tar", "-cf", archive, "--exclude=_build/test/lib/doodlex",
                        "deps", "_build/test/lib"], cwd=source, check=True)
        stamp = Path(tmp) / "stamp"
        stamp.write_text(key + " " + checksum(archive))
        archive.replace(cache / archive.name)
        stamp.replace(cache / stamp.name)


def restore(source, cache, key):
    archive = cache / "deps.tar"
    stamp = cache / "stamp"
    if not stamp.is_file() or not archive.is_file():
        return False
    if stamp.read_bytes() != (key + " " + checksum(archive)).encode():
        return False
    subprocess.run(["tar", "-xf", archive], cwd=source, check=True)
    return True


def prepare_dependencies(source, cache, key, cold, run):
    if not cold and restore(source, cache, key):
        print("Reusing verified test dependencies", flush=True)
    else:
        print("Compiling locked test dependencies", flush=True)
        run("mix", "deps.get", "--only", "test", "--check-locked")
        run("mix", "deps.compile")
        save(source, cache, key)


def check(source, cold):
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    print("Checking committed release", revision, flush=True)
    with tempfile.TemporaryFile() as archive:
        subprocess.run(["git", "archive", revision], cwd=ROOT, stdout=archive, check=True)
        archive.seek(0)
        subprocess.run(["tar", "-xf", "-"], cwd=source, stdin=archive, check=True)

    # Keep Mix's build, dependencies and test paths inside this disposable snapshot.
    env = dict(os.environ, MIX_ENV="test")
    for name in ("MIX_BUILD_ROOT", "MIX_BUILD_PATH", "MIX_DEPS_PATH", "MIX_TEST_PARTITION", "ERL_LIBS"):
        env.pop(name, None)

    def run(*cmd):
        subprocess.run(cmd, cwd=source, env=env, check=True)

    toolchain = [platform.machine(), platform.libc_ver()]
    for command in (["elixir", "--version"], ["cc", "--version"]):
        toolchain.append(subprocess.check_output(command, cwd=source, env=env, text=True))
    key = fingerprint(source, toolchain)
    prepare_dependencies(source, CACHE, key, cold, run)

    # Reuse installed tool binaries only. Rebuild both profiles and JS in ./check.
    for binary in (ROOT / "_build").glob("*-linux-x64"):
        if binary.name in ("tailwind-linux-x64", "esbuild-linux-x64"):
            shutil.copy2(binary, source / "_build" / binary.name)
    run("mix", "assets.setup")
    run("npm", "--prefix", "test/browser", "ci", "--prefer-offline", "--no-audit", "--no-fund")
    run("./check")
    if subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip() != revision:
        raise SystemExit("HEAD changed during verification. Check the new release before pushing.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cold", action="store_true", help="recompile test dependencies")
    args = parser.parse_args()
    CACHE.mkdir(parents=True, mode=0o700, exist_ok=True)
    with (CACHE / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
            check(Path(tmp), args.cold)
