"""Run three isolated Kubo nodes and a local Ethereum chain. No public publication."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import tempfile
import zlib

from chain import chain, CONTROLLERS, rpc
from install_wallet import ROOT, install, validate
from local import run, swarm


def pcc(env, executable, *args, status=0):
    # No inherited publishing environment, no working directory in the source tree.
    result = subprocess.run([executable, *args], env=env, cwd=env["HOME"], capture_output=True,
                            timeout=180, text=True)
    if result.stderr:
        print(result.stderr.rstrip(), flush=True)
    output = result.stdout.strip()
    if result.returncode != status:
        raise RuntimeError(f"pcc {args[0]} returned {result.returncode}, expected {status}: {output}")
    return output


def received(env):
    stats = json.loads(run("ipfs", "stats", "bitswap", "--enc=json", env=env))
    return stats["DataReceived"]


def size(env, cid):
    return json.loads(run("ipfs", "block", "stat", "--enc=json", cid, env=env))["Size"]


def exercise(wallet, hours):
    verifier = wallet / "pcc"
    publisher = ROOT / "pcc"
    with chain() as (url, deployed, build), swarm((publisher, "init", "--local"), publishers=2) as nodes:
        community, developer, client = nodes
        client["ETH_RPC_URL"] = url
        print("Private loopback swarm:", run("ipfs", "version", env=client))
        for role, env in zip(("community", "developer", "wallet"), nodes):
            print(role, run("ipfs", "id", "--format=<id>", env=env))
        prop = pcc(client, verifier, "id", hours)
        if pcc(community, publisher, "publish", "property", hours) != prop:
            raise RuntimeError("published property differs from the wallet's local choice")
        print(f"Property {prop} ({size(community, prop)} bytes)", flush=True)

        block = rpc(url, "eth_blockNumber")
        # Even with bundled examples in this checkout, no published proof means UNKNOWN.
        missing = pcc(dict(community, ETH_RPC_URL=url), publisher, "check", prop,
                      deployed["ImmediateExit"], status=2)
        print(f"Before publication: {missing}", flush=True)
        if not missing.startswith(f"UNKNOWN block={block} no valid proof"):
            raise RuntimeError("expected missing evidence for the known runtime")

        published = {}
        for name in CONTROLLERS:
            cid = pcc(developer, publisher, "publish", "proof", prop, build / f"{name}.hex")
            data = subprocess.check_output([publisher, "fetch", cid], env=developer,
                                           cwd=developer["HOME"], timeout=30)
            print(f"{name}: {len(data)} compressed bytes, {len(zlib.decompress(data))} proof bytes", flush=True)
            published[name] = cid
        if not received(developer) or received(client):
            raise RuntimeError("expected developer downloads and a cold verifier")
        print(f"Developer received {received(developer)} bytes. Wallet starts at zero.")
        expected = {"ImmediateExit": 0, "DelayedExit": int(hours == "0"), "VendorVeto": 1, "Simple": 2}
        for name, status in expected.items():
            address = deployed[name]
            before = received(client)
            # Proof CIDs never enter the wallet. Compare its independent result only after it exits.
            print(f"$ pcc check {prop} {address}", flush=True)
            result = pcc(client, verifier, "check", prop, address, status=status)
            print(result, flush=True)
            fields = result.split()
            if fields[:2] != [("PASS", "FAIL", "UNKNOWN")[status], f"block={block}"]:
                raise RuntimeError(f"wrong verdict or block for {name}")
            if name in published:
                digest = sha256(bytes.fromhex((build / f"{name}.hex").read_text())).hexdigest()
                if f"proof={published[name]}" not in fields or f"runtime_sha256={digest}" not in fields:
                    raise RuntimeError(f"wallet did not identify the published proof and runtime for {name}")
            elif "no valid proof" not in result:
                raise RuntimeError(f"unexpected reason for UNKNOWN on {name}")
            print(f"{name}: {received(client) - before} new Bitswap bytes")
        if not received(client):
            raise RuntimeError("wallet verified without receiving any Bitswap data")
        print(f"Wallet received {received(client)} total Bitswap bytes. All verdicts matched.")


def main():
    parser = argparse.ArgumentParser(prog="./pcc demo ipfs", description=__doc__)
    parser.add_argument("--wallet-dir", type=Path, help="directory created by install_wallet.py")
    parser.add_argument("--hours", choices=["0", "48"], default="48")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="pcc-install-") as tmp:
        wallet = args.wallet_dir.absolute() if args.wallet_dir else install(Path(tmp) / "wallet")
        validate(wallet)
        exercise(wallet, args.hours)
        validate(wallet)


if __name__ == "__main__":
    main()
