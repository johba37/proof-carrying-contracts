"""User-visible help, manual and scripting contracts."""
from contextlib import chdir, redirect_stderr, redirect_stdout
from io import StringIO
import json
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import cli
from distribution import catalog, commands, identity, manual

RULE = b"predicate-v1\nc Demo.Code\nc True\nl 0 1\n"
KEY = identity.property_id(RULE)
OTHER = identity.property_id(RULE.replace(b"True", b"False"))


class Commands(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(chdir(self.home))

    def run_pcc(self, *args):
        return subprocess.run([cli.ROOT / "pcc", *args], capture_output=True, text=True, timeout=30)

    def test_examples_and_commands_have_consistent_help(self):
        root, topics = commands.make_parser()
        page = manual.render()
        intro = commands.introduction(topics)
        self.assertLessEqual(len(intro.splitlines()), 24)
        self.assertIn("pcc help tutorial", intro)
        for name, parser in topics.items():
            with self.subTest(topic=name):
                self.assertIn(f'.SS "pcc {name}"', page)
                self.assertIn(parser.summary, intro if " " not in name else topics["publish"].format_help())
                self.assertLessEqual(max(map(len, parser.format_help().splitlines())), 80)
                self.assertTrue(parser.description)
                self.assertTrue(parser.epilog.startswith("Examples\n"))
                for line in parser.epilog.splitlines():
                    if line.strip().startswith("pcc "):
                        argv = shlex.split(line)[1:]
                        if argv[0] == "help":
                            self.assertIn(" ".join(argv[1:]), topics)
                        else:
                            root.parse_args(argv[:argv.index(">")] if ">" in argv else argv)
                for args in (["help", *name.split()], [*name.split(), "--help"]):
                    buf = StringIO()
                    with redirect_stdout(buf):
                        if args[0] == "help":
                            commands.parse(args, None)
                        else:
                            with self.assertRaises(SystemExit) as exc:
                                root.parse_args(args)
                            self.assertEqual(exc.exception.code, 0)
                    self.assertEqual(buf.getvalue(), parser.format_help())

    def test_help_never_dispatches_a_command(self):
        for args in [[], ["-h"], ["--help"], ["help"], ["help", "tutorial"], ["help", "publish", "proof"]]:
            proc = self.run_pcc(*args)
            self.assertEqual((proc.returncode, proc.stderr), (0, ""))
            self.assertIn("pcc", proc.stdout)
        self.assertEqual(self.run_pcc("help", "init", "--local").returncode, 64)
        self.assertEqual(list(self.home.iterdir()), [])

    def test_usage_error_is_not_a_verdict(self):
        for args in [[], ["--unknown"], ["--local", "addr"], ["rule", "addr", "--input", "bad"]]:
            result = self.run_pcc("check", "--json", *args)
            self.assertEqual((result.returncode, result.stdout), (64, ""))
            self.assertIn("help", result.stderr)
        result = self.run_pcc("check", KEY, "--runtime", "absent.hex", "--json")
        self.assertEqual(result.returncode, 2)
        self.assertEqual(json.loads(result.stdout)["verdict"], "UNKNOWN")

    def test_missing_project_has_recovery_hint(self):
        result = self.run_pcc("build")
        self.assertEqual((result.returncode, result.stdout), (2, ""))
        self.assertIn("pcc init", result.stderr)
        self.assertNotIn("Errno", result.stderr)

    def test_update_requires_reviewed_cid_before_lookup_and_edit(self):
        catalog.edit("example.org", "rule", OTHER)
        ref = "example.org/rule"
        original = catalog.FILE.read_bytes()

        def run(*extra):
            with patch("sys.argv", ["pcc", "update", ref, *extra]), \
                    redirect_stderr(StringIO()), redirect_stdout(StringIO()):
                return cli.main()

        with patch.object(catalog, "lookup", return_value=KEY) as lookup, \
                patch.object(cli, "read_rule", return_value=RULE), patch.object(cli, "lean"):
            for extra in [(), ("--expect", "bad")]:
                with self.assertRaises(SystemExit) as exc:
                    run(*extra)
                self.assertEqual(exc.exception.code, 64)
            lookup.assert_not_called()
            with self.assertRaisesRegex(ValueError, "reviewed CID"):
                run("--expect", OTHER)
            self.assertEqual(catalog.FILE.read_bytes(), original)
            self.assertEqual(run("--expect", KEY), 0)
            self.assertEqual(catalog.local()[0], {"rule": KEY})
