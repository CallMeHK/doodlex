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
