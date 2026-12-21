"""Publish an independent developer's exit proof to an unchanged wallet."""
import argparse
from hashlib import sha256
from pathlib import Path
import shutil
import tempfile

from chain import anvil, deploy, rpc
from e2e import pcc, received, size
from install_wallet import ROOT, install, snapshot
from local import run, swarm


def prepare(tmp):
    # No producer fixtures or bundled proof modules in the developer toolkit.
    tools = install(tmp / "developer")
    for name in ("export", "Prove.lean"):
        shutil.copy(ROOT / "portable" / name, tools / "portable" / name)
    project = tmp / "strict-exit"
    (project / "src").mkdir(parents=True)
    for name in ("foundry.toml", "src/StrictExit.sol", "Proof.lean"):
        shutil.copyfile(ROOT / "examples/strict-exit" / name, project / name)
    return tools / "pcc", project


def negative_tests(developer, publisher, prop, runtime):
    def state():
        pins = run("ipfs", "pin", "ls", "--type=recursive", "-q", env=developer)
        return sorted(pins.splitlines()), (Path(developer["IPFS_PATH"]) / "pcc-publisher").read_bytes()

    original = state()
    for label, declaration in [
        ("unrelated theorem", "theorem certificate : True := trivial"),
        ("sorry", "theorem certificate : Exit.Policy Target.runtime Target.budget := by sorry"),
    ]:
        source = runtime.parent / "Invalid.lean"
        source.write_text(f"import Target\n{declaration}\n", encoding="utf-8")
        out = pcc(developer, publisher, "publish", "proof", prop, runtime, "--lean", source, status=2)
        if out or state() != original:
            raise RuntimeError(f"Rejected {label} produced a CID, pin or publication")
        print(f"Rejected {label} without publication.")


def exercise(wallet, publisher, project, negatives):
    verifier = wallet / "pcc"
    with anvil(project) as url, swarm((publisher, "init", "--local"), publishers=2) as nodes:
        community, developer, client = nodes
        client["ETH_RPC_URL"] = url
        first = rpc(url, "eth_accounts")[1]
        address = deploy(url, project, "StrictExit", first, source="StrictExit.sol")
        runtime = project / "StrictExit.hex"
        prop = pcc(community, publisher, "publish", "property", "48")
        if prop != pcc(client, verifier, "id", "48"):
            raise RuntimeError("The wallet and developer target different properties")
        if negatives:
            negative_tests(developer, publisher, prop, runtime)

        print(f"$ pcc check {prop} {address}")
        block = rpc(url, "eth_blockNumber")
        missing = pcc(client, verifier, "check", prop, address, status=2)
        print(missing)
        if not missing.startswith(f"UNKNOWN block={block} no valid proof"):
            raise RuntimeError("Expected no evidence for the new contract")

        print(f"$ pcc publish proof {prop} StrictExit.hex --lean Proof.lean")
        proof = pcc(developer, publisher, "publish", "proof", prop, runtime, "--lean", project / "Proof.lean")
        before = received(client)
        print(f"$ pcc check {prop} {address}")
        result = pcc(client, verifier, "check", prop, address)
        print(result)
        # Compare evidence only after the wallet discovers and verifies it.
        digest = sha256(bytes.fromhex(runtime.read_text())).hexdigest()
        if result.split() != ["PASS", f"block={block}", f"proof={proof}", f"runtime_sha256={digest}"]:
            raise RuntimeError("The wallet did not verify the expected proof and runtime")
        delta = received(client) - before
        if delta < size(developer, proof):
            raise RuntimeError("Expected the wallet to retrieve the proof via Bitswap")
        print(f"PASS with {delta} new Bitswap bytes.")


def main():
    parser = argparse.ArgumentParser(prog="./pcc demo external", description=__doc__, allow_abbrev=False)
    parser.add_argument("--negative-tests", action="store_true", help="Also compile two invalid proof attempts")
    parser.add_argument("--wallet-dir", type=Path, help="Run an explicitly trusted, preinstalled wallet")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="pcc-external-") as directory:
        tmp = Path(directory)
        wallet = args.wallet_dir.absolute() if args.wallet_dir else install(tmp / "wallet")
        original = snapshot(wallet)
        # A previous release can use older CLI entry points. The verification
        # model, kernel replay and dependency files must still match exactly.
        for name, data in original.items():
            if name not in ("pcc", "cli.py") and data != (ROOT / name).read_bytes():
                raise RuntimeError(f"Different checker file: {name}")
        publisher, project = prepare(tmp)
        exercise(wallet, publisher, project, args.negative_tests)
        if snapshot(wallet) != original:
            raise RuntimeError("The wallet installation changed")
        print("Wallet installation unchanged.")


if __name__ == "__main__":
    main()
