"""Bounded raw and DAG-CBOR blocks and proof indexes via Kubo."""
from pathlib import Path
import fcntl
import json
import os
import re
import secrets
import subprocess

from .content import DAG, PB, RAW, cid, valid


class IpfsError(ValueError):
    pass


MAX_BLOCK = 1 << 20


def _run(*args, data=b"", timeout=12):
    try:
        proc = subprocess.run(["ipfs", f"--timeout={timeout}s", *args], input=data,
                              capture_output=True, timeout=timeout + 2)
    except FileNotFoundError as e:
        raise IpfsError("Install Kubo and start ipfs daemon, or try pcc help tutorial offline.") from e
    except (OSError, subprocess.TimeoutExpired) as e:
        raise IpfsError(f"Kubo unavailable: {e}") from e
    if proc.returncode:
        if b"no IPFS repo found" in proc.stderr:
            raise IpfsError("Set IPFS_PATH to a running Kubo repository. For a new reader, "
                            "run ipfs init and then ipfs daemon.")
        raise IpfsError(proc.stderr.decode(errors="replace").strip()[:300] or "Kubo failed")
    return proc.stdout


def _text(*args, **kwargs):
    return _run(*args, **kwargs).decode("ascii").strip()


def put(data: bytes, codec=RAW) -> str:
    if len(data) > MAX_BLOCK:
        raise IpfsError("Block exceeds 1 MiB")
    key = _text("block", "put", "--pin", f"--cid-codec={codec}", "--mhtype=sha2-256", data=data)
    if key != cid(data, codec):
        raise IpfsError("Kubo returned an unexpected CID")
    return key


def get(key: str, limit: int = MAX_BLOCK) -> bytes:
    codec = DAG if valid(key, DAG) else RAW
    if not valid(key, codec):
        raise IpfsError("Expected a raw or DAG-CBOR CIDv1 with a SHA-256 digest")
    # Read a single Bitswap block. Never traverse a caller-supplied UnixFS tree.
    data = _run("block", "get", key, timeout=75)
    if len(data) > min(MAX_BLOCK, limit) or cid(data, codec) != key:
        raise IpfsError("Oversized block or content does not match CID")
    return data


def marker(property_cid: str, runtime_sha256: str) -> bytes:
    if not valid(property_cid, DAG) or not re.fullmatch("[0-9a-f]{64}", runtime_sha256):
        raise IpfsError("Invalid discovery key")
    return b"pcc\0" + property_cid.encode() + bytes.fromhex(runtime_sha256)


# The existing Winterlock proof directory, addressed by content even if its
# original publisher disappears. Its UnixFS links use the same lookup keys.
WINTERLOCK = "bafybeifo44wje3g36midckboudqoqcqr344pfo7xgxolvollwty7fwhukq"
NAME = re.compile(r"k51[a-z0-9]{59}")
MAX_INDEXES = 32
MAX_ENTRIES = 8192


def _snapshot(entries):
    # Direct IPLD links let a mirror retain the index and proofs with one pin.
    data = json.dumps({"format": "pcc-index-v1", **entries}).encode()
    root = _text("dag", "put", "--pin", "--store-codec=dag-cbor", data=data)
    if not valid(root, DAG):
        raise IpfsError("Expected a DAG-CBOR proof index")
    return root


def _publish(label, root):
    _run("name", "publish", f"--key={label}", "--ttl=1m", f"/ipfs/{root}", timeout=120)


def init_index():
    """Create a new secondary IPNS name. Never publish under the node identity."""
    label = "pcc-" + secrets.token_hex(16)
    name = _text("key", "gen", "--type=ed25519", label)
    if not NAME.fullmatch(name):
        raise IpfsError("Unexpected IPNS key identifier")
    _publish(label, _snapshot({}))
    return name


def publisher_label(name):
    if not NAME.fullmatch(name):
        raise IpfsError("Set PCC_PUBLISH_INDEX to the name printed by pcc init --index")
    keys = json.loads(_run("key", "ls", "--enc=json"))["Keys"]
    for key in keys:
        if key["Id"] == name and re.fullmatch(r"pcc-[a-f0-9]{32}", key["Name"]):
            return key["Name"]
    raise IpfsError("PCC_PUBLISH_INDEX must be a secondary key created by pcc init --index on this node")


def _entries(name):
    # Read the last locally signed version, even after a network timeout.
    path = _text("--offline", "name", "resolve", "--recursive=false", name)
    root = path.removeprefix("/ipfs/")
    if path != f"/ipfs/{root}" or not valid(root, DAG):
        raise IpfsError("Refusing to overwrite an unrelated IPNS record")
    obj = json.loads(_run("--offline", "dag", "get", root))
    if (not isinstance(obj, dict) or obj.pop("format", None) != "pcc-index-v1"
            or any(not valid(key) or not isinstance(link, dict) or set(link) != {"/"}
                   or not valid(link["/"]) for key, link in obj.items())):
        raise IpfsError("Refusing to overwrite an unrelated IPNS record")
    return obj


def announce(property_cid: str, runtime_sha256: str, proof_cid: str) -> str:
    """Pin an immutable index. Updating a separate publisher name is opt-in."""
    key = cid(marker(property_cid, runtime_sha256))
    if not valid(proof_cid):
        raise IpfsError("Invalid proof CID")
    name = os.environ.get("PCC_PUBLISH_INDEX")
    if name is None:
        return _snapshot({key: {"/": proof_cid}})
    label = publisher_label(name)
    # Serialize read/modify/publish across this user's concurrent CLI processes.
    state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "pcc"
    state.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (state / (name + ".lock")).open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        entries = _entries(name)
        entries[key] = {"/": proof_cid}
        if len(entries) > MAX_ENTRIES:
            raise IpfsError("Proof index is full. Start another with pcc init --index")
        root = _snapshot(entries)
        _publish(label, root)
        return root


def indexes():
    sources = os.environ.get("PCC_INDEXES", WINTERLOCK).split(",")
    if len(sources) > MAX_INDEXES or any(
            not (valid(x, DAG) or valid(x, PB) or NAME.fullmatch(x)) for x in sources):
        raise IpfsError("Set PCC_INDEXES to 1–32 comma-separated index CIDs or IPNS names")
    return tuple(dict.fromkeys(sources))


def discover(property_cid: str, runtime_sha256: str):
    """Read one direct link per index. Only the verifier accepts a proof."""
    key = cid(marker(property_cid, runtime_sha256))
    seen = set()
    for source in indexes():
        try:
            if NAME.fullmatch(source):
                path = _text("name", "resolve", "--recursive=false", "--nocache", source, timeout=15)
                root = path.removeprefix("/ipfs/")
                if path != f"/ipfs/{root}" or not (valid(root, DAG) or valid(root, PB)):
                    continue
            else:
                root = source
            path = _text("resolve", f"/ipfs/{root}/{key}", timeout=15)
            proof = path.removeprefix("/ipfs/")
            if path == f"/ipfs/{proof}" and valid(proof) and proof not in seen:
                seen.add(proof)
                yield proof
        except IpfsError:
            continue
