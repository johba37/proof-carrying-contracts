"""Discovery budgets and catalog sizes. No real network calls."""
from contextlib import redirect_stderr
from io import StringIO
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import cli
from distribution import catalog, ipfs

CID = ipfs.cid(b"rule", ipfs.DAG)
DIGEST = "00" * 32


class ProviderBudget(unittest.TestCase):
    def test_find_and_resolve_have_the_same_limit(self):
        # A daemon returning extra rows must not increase the resolution budget.
        peers = [str(i).zfill(32) for i in range(40)]
        proofs = [ipfs.cid(p.encode()) for p in peers]

        def kubo(command, *args, **kwargs):
            if command == "routing":
                return "\n".join(peers)
            if command == "name":
                return "/ipfs/" + args[-1]
            self.assertEqual(command, "resolve")
            peer = args[0].split("/")[2]
            return "/ipfs/" + proofs[peers.index(peer)]

        for value, expected in ((None, 4), ("1", 1), ("9", 9), ("32", 32)):
            env = {} if value is None else {"PCC_MAX_PROVIDERS": value}
            with self.subTest(value=value), patch.dict(os.environ, env, clear=True), \
                    patch.object(ipfs, "_text", side_effect=kubo) as run:
                self.assertEqual(list(ipfs.discover(CID, DIGEST)), proofs[:expected])
                queries = [c.args[2] for c in run.call_args_list if c.args[0] == "routing"]
                self.assertEqual(queries, ["-n=1"] + ([f"-n={expected}"] if expected > 1 else []))
                self.assertEqual(run.call_count, len(queries) + 2 * expected)

    def test_first_candidate_does_not_wait_for_more_peers(self):
        peer = "a" * 40
        proof = ipfs.cid(b"proof")
        with patch.object(ipfs, "_text", side_effect=[peer, "/ipfs/" + peer, "/ipfs/" + proof]) as run:
            self.assertEqual(next(ipfs.discover(CID, DIGEST)), proof)
            self.assertEqual(run.call_count, 3)
            self.assertEqual(run.call_args_list[0].args[2], "-n=1")

    def test_partial_timeout_only_for_provider_hints(self):
        result = subprocess.CompletedProcess([], 1, b"partial", b"Error: context deadline exceeded")
        with patch.object(subprocess, "run", return_value=result):
            self.assertEqual(ipfs._run("routing", "findprovs"), b"partial")
            for command in (("block", "get"), ("name", "resolve"), ("name", "publish")):
                with self.assertRaises(ipfs.IpfsError):
                    ipfs._run(*command)
            result.stderr = b"Error: invalid CID"
            with self.assertRaises(ipfs.IpfsError):
                ipfs._run("routing", "findprovs")

    def test_invalid_budget_before_network(self):
        for value in ("", "0", "-1", "3.5", "33", " 4", "9" * 10000):
            with patch.dict(os.environ, PCC_MAX_PROVIDERS=value), patch.object(ipfs, "_text") as run:
                with self.assertRaisesRegex(ipfs.IpfsError, "PCC_MAX_PROVIDERS"):
                    list(ipfs.discover(CID, DIGEST))
                run.assert_not_called()


class PublishRecovery(unittest.TestCase):
    def test_timeout_remembers_only_our_exact_local_change(self):
        for observed in ("/ipfs/new", "/ipfs/old", "/ipfs/unrelated"):
            with self.subTest(observed=observed), tempfile.TemporaryDirectory() as repo, \
                    patch.dict(os.environ, IPFS_PATH=repo), patch.object(ipfs, "put", return_value="key"), \
                    patch.object(ipfs, "_text", side_effect=["peer", "/ipfs/old", "new", observed]), \
                    patch.object(ipfs, "_run", side_effect=[b"", ipfs.IpfsError("timeout")]):
                state = Path(repo) / "pcc-publisher"
                state.write_text("peer\n/ipfs/old")
                with self.assertRaisesRegex(ipfs.IpfsError, "timeout"):
                    ipfs.announce(CID, DIGEST, ipfs.cid(b"proof"))
                expected = observed if observed == "/ipfs/new" else "/ipfs/old"
                self.assertEqual(state.read_text(), "peer\n" + expected)


class CatalogBudget(unittest.TestCase):
    def setUp(self):
        # 255 long labels and one slightly shorter one fill the JSON budget.
        self.full = {f"x{i:062d}": CID for i in range(255)}
        self.full["y" * 62] = CID
        self.over = dict(self.full)
        self.over["y" * 63] = self.over.pop("y" * 62)
        self.assertEqual(len(catalog.canonical(self.full)), catalog.LIMIT)
        self.assertEqual(len(catalog.canonical(self.over)), catalog.LIMIT + 1)

    def test_author_pin_and_fetch_same_budget(self):
        for entries in (self.full, {f"x{i}": CID for i in range(400)}):
            project = "[properties]\n" + "".join(f'{label} = "Rule.lean"\n' for label in entries)
            self.assertEqual(catalog.table(project).keys(), entries.keys())
            raw = catalog.canonical(entries)
            with patch.object(ipfs, "_run", return_value=raw), redirect_stderr(StringIO()):
                self.assertEqual(catalog.load(ipfs.cid(raw), None), entries)

        project = "[properties]\n" + "".join(f'{label} = "Rule.lean"\n' for label in self.over)
        with self.assertRaisesRegex(ValueError, "32 KiB"):
            catalog.table(project)
        with patch.object(cli, "publish_rules") as publish, patch.object(ipfs, "put") as put:
            with self.assertRaisesRegex(ValueError, "32 KiB"):
                cli.publish_catalog(self.over, {CID: b"rule"}, None)
            publish.assert_not_called()
            put.assert_not_called()
        raw = catalog.canonical(self.over)
        with patch.object(ipfs, "_run", return_value=raw), self.assertRaises(ipfs.IpfsError):
            catalog.load(ipfs.cid(raw), None)

    def test_tracked_toml_can_be_larger_than_public_json(self):
        text = "[properties]\n" + "".join(
            f'{label} = {{ cid = "{CID}", source = "example.org" }}\n' for label in self.full)
        self.assertGreater(len(text), catalog.LIMIT)
        with tempfile.TemporaryDirectory() as work, patch.object(catalog, "FILE", Path(work) / "pcc.toml"):
            path = catalog.FILE
            path.write_text(text)
            self.assertEqual(catalog.local(path), (self.full, dict.fromkeys(self.full, "example.org")))
            with self.assertRaisesRegex(ValueError, "32 KiB"):
                catalog.edit("example.org", "extra", CID)
            self.assertEqual(path.read_text(), text)
            entry = f'\n[properties]\nx = "{CID}"\n'
            full = "#" * (catalog.LOCAL_LIMIT - len(entry)) + entry
            path.write_text(full)
            with self.assertRaisesRegex(ValueError, "256 KiB"):
                catalog.edit("example.org", "extra", CID)
            self.assertEqual(path.read_text(), full)
            path.write_text(full + "\n")
            with self.assertRaisesRegex(ValueError, "256 KiB"):
                catalog.local(path)
