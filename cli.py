"""Publish a fixed Lean profile and exit proof, or verify deployed code via IPFS."""
import argparse
from hashlib import sha256
from http.client import HTTPException
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zlib
from urllib.request import Request, urlopen

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))
from distribution import ipfs

MAX_PROOF = 262144  # Same limit as the Lean verifier.


def canonical(obj):
    return json.dumps(obj, sort_keys=True, separators=(",", ":")).encode("ascii")


def profile():
    modules = [ROOT / "demo/Bytecode.lean", ROOT / "portable/ExitModel.lean"]
    return canonical({
        "lean": (ROOT / "lean-toolchain").read_text(encoding="utf-8").strip(),
        "modules": {p.stem: p.read_text(encoding="utf-8") for p in modules},
    })


def policy(hours):
    if not 0 <= hours * 3600 < 2**256:
        raise ValueError("Maximum wait must fit in uint256 seconds")
    return canonical({"profile": ipfs.cid(profile()), "claim": "Exit.Policy",
                      "seconds": hours * 3600})


def fetch_policy(key):
    raw = ipfs.get(key, 512)
    obj = json.loads(raw)
    if not isinstance(obj, dict) or type(obj.get("seconds")) is not int:
        raise ValueError("Expected an exit policy")
    hours = obj["seconds"] // 3600
    if policy(hours) != raw:
        raise ValueError("Unsupported policy or verification profile")
    # Match the installed checker exactly. No remote Lean code is executed.
    if ipfs.get(obj["profile"]) != profile():
        raise ValueError("Verification profile mismatch")
    return hours


def runtime(text):
    if not re.fullmatch(r"0x(?:[a-fA-F0-9]{2}){1,512}", text):
        raise ValueError("Expected 1–512 bytes of runtime code")
    return bytes.fromhex(text[2:])


def rpc(method, params):
    url = os.environ.get("ETH_RPC_URL", "")
    if not url.startswith(("http://", "https://")):
        raise ValueError("Set ETH_RPC_URL to the chain's HTTP RPC endpoint")
    req = Request(url, canonical({"jsonrpc": "2.0", "id": 1, "method": method,
                                  "params": params}), {"Content-Type": "application/json"})
    with urlopen(req, timeout=10) as response:
        raw = response.read(4097)
    if len(raw) > 4096:
        raise ValueError("Oversized RPC response")
    obj = json.loads(raw)
    if (not isinstance(obj, dict) or obj.get("jsonrpc") != "2.0"
            or type(obj.get("id")) is not int or obj["id"] != 1
            or "error" in obj or not isinstance(obj.get("result"), str)):
        raise ValueError(f"{method} failed")
    return obj["result"]


def deployed(address):
    if not re.fullmatch(r"0x[a-fA-F0-9]{40}", address):
        raise ValueError("Expected a 20-byte contract address")
    block = rpc("eth_blockNumber", [])
    if not re.fullmatch(r"0x(?:0|[1-9a-fA-F][a-fA-F0-9]{0,63})", block):
        raise ValueError("Invalid RPC block number")
    return block, runtime(rpc("eth_getCode", [address, block]))


def lean(mode, hours, code, proof=None, *, trusted_source=None):
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp).resolve()
        source, evidence = path / "code.hex", path / "evidence.pcc"
        source.write_text(code.hex(), encoding="ascii")
        if proof is not None:
            evidence.write_bytes(proof)
        if trusted_source is not None:
            # Only an explicit developer request can compile a local Lean file.
            command = [ROOT / "portable/export", str(hours), source, trusted_source, evidence]
            proc = subprocess.run(command, capture_output=True, timeout=150)
            if proc.returncode or proc.stdout not in (b"PASS\n", b"FAIL\n"):
                detail = proc.stderr.decode(errors="replace").strip()[-1000:]
                raise ValueError(f"Local proof rejected. {detail}".rstrip())
            return evidence.read_bytes()
        proc = subprocess.run([ROOT / "portable/pcc", mode, str(hours), source, evidence],
                              capture_output=True, timeout=120)
        if mode == "prove":
            if proc.returncode:
                raise ValueError("No proof produced for this runtime")
            return evidence.read_bytes()
        # A shell or compiler failure may also exit 1. Only a verified refutation
        # can yield FAIL, and the checker must confirm it on stdout.
        return {(0, b"PASS\n"): 0, (1, b"FAIL\n"): 1}.get((proc.returncode, proc.stdout), 2)


def unpack(data):
    # Exactly one complete zlib stream. Never flush potentially unbounded output.
    stream = zlib.decompressobj()
    raw = stream.decompress(data, MAX_PROOF + 1)
    if not stream.eof or stream.unused_data or not 0 < len(raw) <= MAX_PROOF:
        raise ValueError("Invalid or oversized proof stream")
    return raw


def publish(label, data):
    key = ipfs.put(data)
    print(f"{label} {key} ({len(data)} bytes)", file=sys.stderr)
    return key


def publish_proof(prop, path, trusted_source):
    if trusted_source is not None:
        if trusted_source.suffix != ".lean" or not trusted_source.is_file():
            raise ValueError("--lean requires a trusted local .lean file")
        trusted_source = trusted_source.resolve(strict=True)
    hours = fetch_policy(prop)
    with path.open("rb") as source:
        raw = source.read(4097)
    if len(raw) > 4096:
        raise ValueError("Runtime file too large")
    code = runtime("0x" + raw.decode("ascii").strip().removeprefix("0x"))
    raw_proof = lean("prove", hours, code, trusted_source=trusted_source)
    if not 0 < len(raw_proof) <= MAX_PROOF:
        raise ValueError("Empty proof or proof exceeds 256 KiB")
    proof = publish("proof", zlib.compress(raw_proof, level=6))
    ipfs.announce(prop, sha256(code).hexdigest(), proof)
    return proof


def check(prop, address):
    hours = fetch_policy(prop)
    block, code = deployed(address)
    digest = sha256(code).hexdigest()
    for candidate in ipfs.discover(prop, digest):
        try:
            proof = unpack(ipfs.get(candidate))
            status = lean("verify", hours, code, proof)
        except (ValueError, zlib.error, subprocess.TimeoutExpired):
            continue
        if status in (0, 1):
            verdict = "PASS" if status == 0 else "FAIL"
            print(f"{verdict} block={block} proof={candidate} runtime_sha256={digest}")
            return status
    print(f"UNKNOWN block={block} no valid proof found")
    return 2


def main():
    parser = argparse.ArgumentParser(prog="pcc")
    cmds = parser.add_subparsers(dest="cmd", required=True)
    cmds.add_parser("init").add_argument("--local", action="store_true")
    cmds.add_parser("id").add_argument("hours", type=int)
    cmds.add_parser("fetch").add_argument("cid")
    publish_cmd = cmds.add_parser("publish").add_subparsers(dest="kind", required=True)
    publish_cmd.add_parser("property").add_argument("hours", type=int)
    proof = publish_cmd.add_parser("proof", allow_abbrev=False)
    proof.add_argument("property")
    proof.add_argument("runtime", type=Path)
    proof.add_argument("--lean", metavar="Proof.lean", type=Path,
                       help="Compile and check a trusted local Lean source file")
    verify = cmds.add_parser("check")
    verify.add_argument("property")
    verify.add_argument("address")
    args = parser.parse_args()
    if args.cmd == "init":
        ipfs.init(args.local)
    elif args.cmd == "id":
        print(ipfs.cid(policy(args.hours)))
    elif args.cmd == "fetch":
        sys.stdout.buffer.write(ipfs.get(args.cid))
    elif args.cmd == "publish":
        ipfs.require_publisher()
        if args.kind == "property":
            raw = policy(args.hours)
            publish("profile", profile())
            print(publish("property", raw))
        else:
            print(publish_proof(args.property, args.runtime, args.lean))
    else:
        return check(args.property, args.address)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, HTTPException, ValueError, RecursionError, subprocess.SubprocessError) as err:
        checking = sys.argv[1:2] == ["check"]
        print("UNKNOWN" if checking else "ERROR", err, file=sys.stdout if checking else sys.stderr)
        sys.exit(2)
