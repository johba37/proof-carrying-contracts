"""Run from the root with python3 -m unittest distribution.test_transport."""
from hashlib import sha256
from io import BytesIO
import json
import os
import subprocess
import unittest
from unittest.mock import patch
import zlib

import cli
from distribution import ipfs
from integration.local import swarm


class Transport(unittest.TestCase):
    def test_strict_raw_cid(self):
        key = ipfs.cid(b"helloworld")
        self.assertEqual(key, "bafkreietnimfzkvcm25zzpuyd2pals3yzvzswczsqdvzirasxnxy7dyhv4")
        for bad in (key.upper(), key + "/x", key[:-1] + "5", key.replace("bafk", "bafy")):
            self.assertFalse(ipfs.valid(bad))
        with patch.object(ipfs, "_run", return_value=b"other"), self.assertRaises(ValueError):
            ipfs.get(key)
        with patch.object(ipfs, "_run", return_value=b"helloworld"), self.assertRaises(ValueError):
            ipfs.get(key, 9)

    def test_policy_identity(self):
        raw = cli.policy(48)
        self.assertNotEqual(cli.policy(0), raw)
        self.assertEqual(json.loads(raw)["profile"], ipfs.cid(cli.profile()))
        for bad in (raw + b" ", raw.replace(b"172800", b"1"), raw.replace(b"172800", b"true"),
                    raw.replace(b"Exit.Policy", b"SomethingElse")):
            with patch.object(ipfs, "get", return_value=bad), self.assertRaises(ValueError):
                cli.fetch_policy(ipfs.cid(bad))
        with patch.object(ipfs, "get", side_effect=[raw, b"wrong"]), self.assertRaises(ValueError):
            cli.fetch_policy(ipfs.cid(raw))

    @patch.dict(os.environ, ETH_RPC_URL="http://localhost")
    def test_bad_rpc(self):
        for body in (b"{", b'{"jsonrpc":"2.0","id":true,"result":"0x1"}',
                     b'{"jsonrpc":"2.0","id":1,"error":{},"result":"0x1"}',
                     b'{"jsonrpc":"2.0","id":1,"result":"0x00"}', b"x"*4097):
            with patch.object(cli, "urlopen", return_value=BytesIO(body)), self.assertRaises(ValueError):
                cli.deployed("0x" + "00"*20)

    def test_checker_errors_are_unknown(self):
        for rc, text in [(1, b""), (0, b"FAIL\n"), (1, b"PASS\n"), (0, b"PASS\nerror")]:
            result = subprocess.CompletedProcess([], rc, text)
            with patch.object(subprocess, "run", return_value=result):
                self.assertEqual(cli.lean("verify", 48, b"x", b"bad"), 2)

    def test_strict_proof_stream(self):
        full = zlib.compress(b"x" * cli.MAX_PROOF)
        self.assertEqual(len(cli.unpack(full)), cli.MAX_PROOF)
        bad = [b"", b"bad", full[:-1], full + b"x", full + full, zlib.compress(b""),
               zlib.compress(b"x" * (cli.MAX_PROOF + 1))]
        for encoded in bad:
            with self.assertRaises((ValueError, zlib.error)):
                cli.unpack(encoded)

    @patch("cli.fetch_policy", return_value=48)
    @patch("cli.deployed", return_value=("0x1", b"x"))
    @patch("cli.ipfs.discover", return_value=["truncated", "invalid", "valid"])
    @patch("cli.ipfs.get", side_effect=[b"x", zlib.compress(b"bad"), zlib.compress(b"ok")])
    @patch("cli.lean", side_effect=[2, 0])
    def test_skip_corrupt_candidates(self, checker, *_):
        with patch("builtins.print"):
            self.assertEqual(cli.check("rule", "account"), 0)
        checker.assert_called_with("verify", 48, b"x", b"ok")

    def test_private_provider(self):
        with swarm(init=(str(cli.ROOT / "pcc"), "init", "--local")) as (pub, wallet):
            digest = sha256(b"runtime").hexdigest()
            with patch.dict(os.environ, pub, clear=True):
                with self.assertRaises(FileExistsError):
                    ipfs.init(local=True)
                prop = ipfs.put(cli.policy(48))
                first, second = ipfs.put(b"a"), ipfs.put(b"b")
                ipfs.announce(prop, digest, first)
                ipfs.announce(prop, digest, second)
            with patch.dict(os.environ, wallet, clear=True):
                self.assertEqual(list(ipfs.discover(prop, digest)), [second])
                self.assertEqual(ipfs.get(second), b"b")
                with self.assertRaises(ipfs.IpfsError):
                    ipfs.require_publisher()
            with patch.dict(os.environ, pub, clear=True):
                ipfs._run("name", "publish", f"/ipfs/{first}")
                with self.assertRaisesRegex(ipfs.IpfsError, "unrelated IPNS"):
                    ipfs.announce(prop, digest, second)

    def test_untrusted_ipns_proof_is_replayed(self):
        # A real provider supplies the right CID, policy and runtime in the header,
        # but the payload is just a number. Only the chain read is stubbed.
        setup = (str(cli.ROOT / "pcc"), "init", "--local")
        with swarm(init=setup, publishers=2) as (community, developer, wallet):
            with patch.dict(os.environ, community, clear=True):
                ipfs.put(cli.profile())
                prop = ipfs.put(cli.policy(48))
            with patch.dict(os.environ, developer, clear=True):
                bogus = zlib.compress(b"exit-v1 PASS 172800 1 0\nn 1\n")
                proof = ipfs.put(bogus)
                digest = sha256(b"\0").hexdigest()
                ipfs.announce(prop, digest, proof)
            with patch.dict(os.environ, wallet, clear=True):
                self.assertIn(proof, ipfs.discover(prop, digest))
                with patch.object(cli, "deployed", return_value=("0x1", b"\0")), \
                        patch.object(cli, "lean", wraps=cli.lean) as checker, patch("builtins.print"):
                    self.assertEqual(cli.check(prop, "0x" + "00"*20), 2)
                    checker.assert_called_once_with("verify", 48, b"\0", zlib.decompress(bogus))
