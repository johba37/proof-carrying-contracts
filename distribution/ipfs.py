"""Bounded raw and DAG-CBOR blocks and provider discovery via Kubo."""
from pathlib import Path
import fcntl
import os
import re
import subprocess
import time

from .content import DAG, RAW, cid, valid


class IpfsError(ValueError):
    pass


MAX_BLOCK = 1 << 20


def _run(*args, data=b"", timeout=12, missing_ok=False):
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
                            "run ipfs init and then ipfs daemon. See pcc help init for publishing.")
        # A DHT lookup can find a provider and then time out waiting for more.
        # Only these untrusted candidate names may survive a partial command.
        if (args[:2] == ("routing", "findprovs") and proc.stdout.strip()
                and (b"context deadline exceeded" in proc.stderr or b"timed out" in proc.stderr)):
            return proc.stdout
        if missing_ok and proc.stderr.strip() == b"Error: could not resolve name":
            return b""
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
    if not valid(property_cid, DAG) or not re.fullmatch("[0-9a-f]{64}", runtime_sha256):
        raise IpfsError("Invalid discovery key")
    return b"pcc\0" + property_cid.encode() + bytes.fromhex(runtime_sha256)


def require_publisher():
    if not (_repo() / "pcc-publisher").is_file():
        raise IpfsError("Use a dedicated publisher created with pcc init --ipfs")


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
        path = f"/ipfs/{root}"
        try:
            _run("name", "publish", "--ttl=1m", path, timeout=120)
        finally:
            # Kubo may persist the new local record before network publication
            # times out. Reconcile only the exact root we just constructed.
            observed = _text("--offline", "name", "resolve", "--recursive=false", peer,
                             missing_ok=True)
            if observed == path:
                state.seek(0)
                state.write(f"{peer}\n{path}")
                state.truncate()
        if observed != path:
            raise IpfsError("Publisher did not retain the expected IPNS root")
        _run("provide", "once", key)
        return root


def _providers(key, limit):
    # On a public DHT waiting for four peers can time out even when one responds
    # immediately. Ask for the rest only if the caller needs another candidate.
    for delay in (0, 0.2, 0.8):
        time.sleep(delay)
        first = _text("routing", "findprovs", "-n=1", key).splitlines()
        if first:
            break
    if not first:
        return
    yield first[0]
    if limit > 1:
        peers = _text("routing", "findprovs", f"-n={limit}", key).splitlines()
        for peer in list(dict.fromkeys([first[0], *peers]))[1:limit]:
            yield peer


def discover(property_cid: str, runtime_sha256: str):
    """Yield untrusted proof CIDs. Never follow a provider's DNSLink or IPNS chain."""
    key = cid(marker(property_cid, runtime_sha256))
    count = os.environ.get("PCC_MAX_PROVIDERS", "4")
    if not re.fullmatch(r"[1-9][0-9]?", count) or int(count) > 32:
        raise IpfsError("PCC_MAX_PROVIDERS must be an integer from 1 to 32")
    limit = int(count)
    seen = set()
    for peer in _providers(key, limit):
        if not re.fullmatch(r"[a-zA-Z0-9]{32,100}", peer):
            continue
        try:
            root = _text("name", "resolve", "--recursive=false", "--nocache", peer,
                         timeout=15)
            if not re.fullmatch(r"/ipfs/[a-zA-Z0-9]{32,100}", root):
                continue
            path = _text("resolve", f"{root}/{key}", timeout=15)
            proof = path.removeprefix("/ipfs/")
            if path.startswith("/ipfs/") and valid(proof) and proof not in seen:
                seen.add(proof)
                yield proof
        except IpfsError:
            continue
