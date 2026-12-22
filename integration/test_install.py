"""Install into a disposable home without touching the user's Elan state or PATH."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class Install(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        home = Path(tmp.name) / "new home"
        self.checkout = Path(tmp.name) / "PCC's $(false) checkout"
        self.checkout.mkdir()
        self.command = home / ".local/bin/pcc"
        self.page = home / ".local/share/man/man1/pcc.1"
        (self.checkout / "distribution").mkdir()
        for module in ("commands.py", "manual.py"):
            shutil.copy(ROOT / "distribution" / module, self.checkout / "distribution")
        self.env = {"HOME": str(home), "PATH": os.pathsep.join([str(Path(sys.executable).parent), os.defpath])}
        for name in ("install", "lean-toolchain"):
            shutil.copy(ROOT / name, self.checkout)
        # A local stand-in verifies the Elan invocation without fetching a toolchain.
        elan = home / ".elan/bin/elan"
        elan.parent.mkdir(parents=True)
        elan.write_text('''#!/bin/sh
set -eu
[ "$1" = run ]
if [ "$2" = --install ]; then
    [ "$4 $5" = "lean --version" ]
    printf '%s\\n' "$3" > "$HOME/installed"
    exit 0
fi
[ "$2" = "$(cat "$HOME/installed")" ]
shift 2
exec "$@"
''')
        elan.chmod(0o755)
        self.env["ELAN_HOME"] = str(elan.parent.parent)
        stub = self.checkout / "pcc"
        stub.write_text("""#!/bin/sh
printf '%s\\n' "$PWD" "$@"
""")
        stub.chmod(0o755)

    def test_outside_checkout_and_rerun(self):
        result = subprocess.run(["./install"], cwd=self.checkout, env=self.env,
                                check=True, capture_output=True, text=True)
        self.assertIn('export PATH="$HOME/.local/bin:$PATH"', result.stdout)
        self.assertEqual((Path(self.env["HOME"]) / "installed").read_text(),
                         (ROOT / "lean-toolchain").read_text())
        self.env["PATH"] = str(self.command.parent) + os.pathsep + self.env["PATH"]
        self.assertIn("pcc help tutorial", self.page.read_text())
        self.assertIn(".SH EXIT STATUS", self.page.read_text())
        before = self.command.stat()
        page_before = self.page.stat()
        subprocess.run(["./install"], cwd=self.checkout, env=self.env, check=True, capture_output=True)
        self.assertEqual(self.command.stat().st_ino, before.st_ino)
        self.assertEqual(self.page.stat().st_ino, page_before.st_ino)
        args = ["check", "a file", "$HOME", "--input", "owner=0x1"]
        out = subprocess.check_output(["pcc", *args], cwd=self.env["HOME"], env=self.env, text=True)
        self.assertEqual(out.splitlines(), [self.env["HOME"], *args])

    def test_refuses_unrelated_command_or_dangling_link(self):
        self.command.parent.mkdir(parents=True)
        for link in (False, True):
            with self.subTest(link=link):
                if link:
                    self.command.symlink_to("missing")
                else:
                    self.command.write_text("someone else's command")
                proc = subprocess.run(["./install"], cwd=self.checkout, env=self.env,
                                      capture_output=True, text=True)
                self.assertNotEqual(proc.returncode, 0)
                self.assertIn("Refusing to overwrite", proc.stderr)
                if link:
                    self.assertEqual(os.readlink(self.command), "missing")
                else:
                    self.assertEqual(self.command.read_text(), "someone else's command")
                    self.command.unlink()
        self.assertFalse((Path(self.env["HOME"]) / "installed").exists())

    def test_refuses_unrelated_manual(self):
        self.page.parent.mkdir(parents=True)
        self.page.write_text("Another manual")
        result = subprocess.run(["./install"], cwd=self.checkout, env=self.env, capture_output=True, text=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Refusing to overwrite", result.stderr)
        self.assertFalse(self.command.exists())
        self.assertEqual(self.page.read_text(), "Another manual")

    @unittest.skipUnless(shutil.which("man"), "man unavailable")
    def test_installed_manual_is_discoverable(self):
        subprocess.run(["./install"], cwd=self.checkout, env=self.env, check=True, capture_output=True)
        env = dict(self.env, MANPATH=str(self.page.parent.parent), MANPAGER="cat", MANWIDTH="80")
        path = subprocess.check_output(["man", "-w", "pcc"], env=env, text=True)
        self.assertEqual(Path(path.strip()), self.page)
        page = subprocess.run(["man", "1", "pcc"], env=env, text=True, capture_output=True, check=True)
        self.assertEqual(page.stderr, "")
        self.assertIn("pcc help tutorial", " ".join(page.stdout.split()))
        self.assertIn("runtime.pcc", page.stdout)
        if shutil.which("mandb") and shutil.which("whatis"):
            self.assertIn("smart contract", subprocess.check_output(["whatis", "pcc"], env=env, text=True))
