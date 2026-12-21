"""Small raw blocks and provider discovery using a local Kubo daemon."""
from base64 import b32encode, b32decode
from hashlib import sha256
from pathlib import Path
import fcntl
import os
import re
import subprocess
import time


class IpfsError(ValueError):
    pass


MAX_BLOCK = 1 << 20
RAW_SHA256 = b"\x01\x55\x12\x20"  # CIDv1, raw codec, sha2-256, 32 bytes


def cid(data: bytes) -> str:
    return "b" + b32encode(RAW_SHA256 + sha256(data).digest()).decode().lower().rstrip("=")


def valid(value: str) -> bool:
    if not isinstance(value, str) or not re.fullmatch("b[a-z2-7]{58}", value):
        return False
    data = b32decode(value[1:].upper() + "======")
    return data.startswith(RAW_SHA256) and b32encode(data).decode().lower().rstrip("=") == value[1:]


def _run(*args, data=b"", timeout=12, missing_ok=False):
    try:
        proc = subprocess.run(["ipfs", f"--timeout={timeout}s", *args], input=data,
                              capture_output=True, timeout=timeout + 2)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise IpfsError(f"Kubo unavailable: {e}") from e
    if proc.returncode:
        if missing_ok and proc.stderr.strip() == b"Error: could not resolve name":
            return b""
        raise IpfsError(proc.stderr.decode(errors="replace").strip()[:300] or "Kubo failed")
    return proc.stdout


def _text(*args, **kwargs):
    return _run(*args, **kwargs).decode("ascii").strip()


def put(data: bytes) -> str:
    if len(data) > MAX_BLOCK:
        raise IpfsError("Block exceeds 1 MiB")
    key = _text("block", "put", "--pin", "--cid-codec=raw", "--mhtype=sha2-256", data=data)
    if key != cid(data):
        raise IpfsError("Kubo returned an unexpected CID")
    return key


def get(key: str, limit: int = MAX_BLOCK) -> bytes:
    if not valid(key):
        raise IpfsError("Expected a raw CIDv1 with a SHA-256 digest")
    # Read a single Bitswap block. Never traverse a caller-supplied UnixFS tree.
    data = _run("block", "get", key)
    if len(data) > min(MAX_BLOCK, limit) or cid(data) != key:
        raise IpfsError("Oversized block or content does not match CID")
    return data


def _repo() -> Path:
    if not os.environ.get("IPFS_PATH"):
        raise IpfsError("Set IPFS_PATH to a dedicated PCC publisher repository")
    return Path(os.environ["IPFS_PATH"])


def init(local=False):
    repo = _repo()
    repo.mkdir(mode=0o700, parents=True, exist_ok=False)
    _run("init", *(["--profile=test"] if local else []))
    (repo / "pcc-publisher").write_text(_text("config", "Identity.PeerID"))


def marker(property_cid: str, runtime_sha256: str) -> bytes:
    if not valid(property_cid) or not re.fullmatch("[0-9a-f]{64}", runtime_sha256):
        raise IpfsError("Invalid discovery key")
    return b"pcc\0" + property_cid.encode() + bytes.fromhex(runtime_sha256)


def require_publisher():
    if not (_repo() / "pcc-publisher").is_file():
        raise IpfsError("Use a dedicated publisher created with pcc init")


def announce(property_cid: str, runtime_sha256: str, proof_cid: str) -> str:
    """Link the proof into our dedicated IPNS directory, announce a lookup marker."""
    token = marker(property_cid, runtime_sha256)
    if not valid(proof_cid):
        raise IpfsError("Invalid proof CID")
    with (_repo() / "pcc-publisher").open("r+") as state:
        fcntl.flock(state, fcntl.LOCK_EX)
        peer, _, last = state.read().partition("\n")
        if not peer or peer != _text("id", "--format=<id>"):
            raise IpfsError("Publisher daemon does not match PCC repository")
        current = _text("--offline", "name", "resolve", "--recursive=false", peer,
                        missing_ok=True)
        if current != last:
            raise IpfsError("Refusing to overwrite an unrelated IPNS record")
        key = put(token)
        # MFS adds only a link. Kubo stores and shards the directory as it grows.
        _run("files", "cp", "--parents", "--force", f"/ipfs/{proof_cid}", f"/pcc/{key}")
        root = _text("files", "stat", "--hash", "/pcc")
        _run("name", "publish", "--ttl=1m", f"/ipfs/{root}", timeout=30)
        state.seek(0)
        state.write(f"{peer}\n/ipfs/{root}")
        state.truncate()
        _run("provide", "once", key)
        return root


def discover(property_cid: str, runtime_sha256: str):
    """Yield untrusted proof CIDs. Never follow a provider's DNSLink or IPNS chain."""
    key = cid(marker(property_cid, runtime_sha256))
    # Kubo queues provider announcements, so a fresh publication may take a moment.
    for delay in (0, 0.2, 0.8):
        time.sleep(delay)
        peers = _text("routing", "findprovs", "-n=4", key).splitlines()
        if peers:
            break
    seen = set()
    for peer in peers[:4]:
        if not re.fullmatch(r"[a-zA-Z0-9]{32,100}", peer):
            continue
        try:
            root = _text("name", "resolve", "--recursive=false", "--nocache", peer,
                         timeout=5)
            if not re.fullmatch(r"/ipfs/[a-zA-Z0-9]{32,100}", root):
                continue
            path = _text("resolve", f"{root}/{key}", timeout=5)
            proof = path.removeprefix("/ipfs/")
            if path.startswith("/ipfs/") and valid(proof) and proof not in seen:
                seen.add(proof)
                yield proof
        except IpfsError:
            continue
