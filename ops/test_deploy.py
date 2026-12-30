import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class DeployTest(unittest.TestCase):
    def test_p1_private_ssh_connection_is_closed_on_success_and_failure(self):
        for status in (0, 7):
            with self.subTest(status=status), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                shutil.copy("deploy", root)
                (root / "ops").mkdir()
                for tool in ("preflight", "ssh"):
                    shutil.copy("ops/" + tool, root / "ops")
                git = root / "git"
                git.write_text("#!/bin/sh\nexit 0\n")
                git.chmod(0o755)
                ssh = root / "ssh"
                ssh.write_text("""#!/usr/bin/env python3
import os, socket, sys
from pathlib import Path
args = sys.argv[1:]
control = Path(args[args.index("-S") + 1])
assert control.parent.stat().st_mode & 0o777 == 0o700
if "-O" in args:
    assert args[-3:] == ["-O", "exit", "doodlex"]
    assert control.is_socket()
    Path("closed").write_text(str(control))
    sys.exit(0)
assert "ControlMaster=auto" in args and "StrictHostKeyChecking=yes" in args
assert "BatchMode=yes" in args and "ClearAllForwardings=yes" in args
if args[-1].startswith("basename"):
    socket.socket(socket.AF_UNIX).bind(str(control))
    Path("opened").write_text(str(control))
    print("a" * 40)
else:
    assert args[-1].endswith(" rollback") and control.is_socket()
    print("Healthy", "b" * 40, "0.3.0")
    sys.exit(int(os.environ["RESULT"]))
""")
                ssh.chmod(0o755)
                env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}",
                           RESULT=str(status), DOODLEX_URL="", TMPDIR=tmp)
                result = subprocess.run(["./deploy", "--rollback"], cwd=root, env=env,
                                        capture_output=True, text=True)
                self.assertEqual(result.returncode, status, result.stderr)
                control = (root / "opened").read_text()
                self.assertEqual((root / "closed").read_text(), control)
                self.assertFalse(Path(control).parent.exists())

    def test_p0_smoke_waits_for_both_checks_and_blocks_on_either_failure(self):
        for failure in ("none", "selection", "ssh", "health", "browser"):
            with self.subTest(failure=failure), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                shutil.copy("deploy", root)
                (root / "ops").mkdir()
                for tool in ("preflight", "ssh"):
                    shutil.copy("ops/" + tool, root / "ops")
                for name, body in {
                    "git": "exit 0",
                    "ssh": """
case "$*" in
  *basename*) touch ssh; [ "$FAIL" != ssh ]; echo aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ;;
  *rollback*) touch activated; echo Healthy abc 0.3.8 ;;
  *) exit 1 ;;
esac""",
                    "check": """
if [ "$2" = --list ]; then
  touch selection
  [ "$FAIL" != selection ]
else
  [ "$DOODLEX_EXPECTED_VERSION" = 0.3.8 ]
  touch browser
  for i in $(seq 1 100); do [ ! -f health ] || break; sleep 0.01; done
  test -f health
  [ "$FAIL" != browser ]
fi""",
                    "curl": """
touch health
for i in $(seq 1 100); do [ ! -f browser ] || break; sleep 0.01; done
test -f browser
[ "$FAIL" != health ]
echo '<h1>All systems operational</h1><dd id="app-version">0.3.8</dd>'""",
                }.items():
                    script = root / name
                    script.write_text("#!/bin/sh\nset -e\n" + body + "\n")
                    script.chmod(0o755)
                env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}",
                           FAIL=failure, DOODLEX_URL="https://example.test")
                result = subprocess.run(["./deploy", "--rollback", "--smoke"], cwd=root,
                                        env=env, capture_output=True, timeout=8)
                self.assertEqual(result.returncode == 0, failure == "none", result.stderr)
                activated = failure not in ("selection", "ssh")
                for name in ("activated", "health", "browser"):
                    self.assertEqual((root / name).exists(), activated)

    def test_p0_one_stream_upload_requires_success_and_cleans_up(self):
        for fail in ("none", "transfer", "drift"):
            with self.subTest(fail=fail), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                shutil.copy("deploy", root)
                (root / "ops").mkdir()
                for tool in ("preflight", "ssh"):
                    shutil.copy("ops/" + tool, root / "ops")
                for name, body in {
                    "ops/build": 'echo artifact > "$2"',
                    "git": """
case "$1" in
  rev-parse) echo "$SHA" ;;
  log) echo 0.3.10 ;;
  show) echo 0.3.10 ;;
  ls-remote)
    if [ "$FAIL" = drift ] && [ -f received ]; then echo stale; else echo "$SHA"; fi ;;
esac""",
                    "ssh": """
for command do :; done
case "$command" in
  basename*) echo aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa ;;
  *mktemp*)
    echo /opt/doodlex/upload.ABCDE12345
    cat > received
    test "$FAIL" != transfer ;;
  python3*) touch activated; echo Healthy "$SHA" 0.3.10 ;;
  "rm -f -- /opt/doodlex/upload.ABCDE12345") touch cleaned ;;
  *) exit 1 ;;
esac""",
                }.items():
                    script = root / name
                    script.write_text("#!/bin/sh\nset -eu\n" + body + "\n")
                    script.chmod(0o755)
                env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", FAIL=fail,
                           SHA="b" * 40, DOODLEX_URL="")
                result = subprocess.run(["./deploy"], cwd=root, env=env, capture_output=True)
                self.assertEqual(result.returncode == 0, fail == "none", result.stderr)
                self.assertEqual((root / "received").read_text(), "artifact\n")
                self.assertTrue((root / "cleaned").exists())
                self.assertEqual((root / "activated").exists(), fail == "none")

    def test_p0_staged_release_waits_for_transfer_and_second_master_check(self):
        for failure in ("none", "rsync", "drift"):
            with self.subTest(failure=failure), tempfile.TemporaryDirectory() as tmp:
                root = Path(tmp)
                shutil.copy("deploy", root)
                (root / "ops").mkdir()
                shutil.copy("ops/ssh", root / "ops")
                shutil.copy("ops/activate.py", root / "ops")
                for name, body in {
                    "git": """
case "$1" in
  rev-parse) echo "$SHA" ;;
  log) echo 0.3.11 ;;
  show) case "$2" in *VERSION) echo 0.3.11 ;; *) cat ops/activate.py ;; esac ;;
  remote) echo https://github.com/CallMeHK/doodlex.git ;;
  ls-remote)
    if [ "$FAIL" = drift ] && [ -f sent ]; then echo stale; else echo "$SHA"; fi ;;
esac""",
                    "review": """
test "$DOODLEX_PREFLIGHT_RSYNC" = true
echo "$OLD" > "$(dirname "$3")/old"
tar czf "$3" deploy""",
                    "rsync": """
test "$3" = "--copy-dest=/opt/doodlex/releases/$OLD"
touch sent
test "$FAIL" != rsync""",
                    "ssh": """
for command do :; done
case "$command" in
  "mktemp -d "*) echo /opt/doodlex/upload.ABCDE12345 ;;
  python3*) test -f sent; touch activated; echo Healthy "$SHA" 0.3.11 ;;
  "rm -rf -- /opt/doodlex/upload.ABCDE12345") touch cleaned ;;
  *) exit 1 ;;
esac""",
                }.items():
                    script = root / name
                    script.write_text("#!/bin/sh\nset -eu\n" + body + "\n")
                    script.chmod(0o755)
                env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", FAIL=failure,
                           SHA="b" * 40, OLD="a" * 40, DOODLEX_FULL_UPLOAD="0", DOODLEX_URL="")
                result = subprocess.run(["./deploy", "--release"], cwd=root, env=env, capture_output=True)
                self.assertEqual(result.returncode == 0, failure == "none", result.stderr)
                self.assertTrue((root / "sent").exists())
                self.assertTrue((root / "cleaned").exists())
                self.assertEqual((root / "activated").exists(), failure == "none")
