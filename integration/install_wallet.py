"""Install only the trusted checker and its model in a new directory."""
from pathlib import Path
import argparse
import shutil

ROOT = Path(__file__).resolve().parents[1]
FILES = (
    "pcc", "cli.py", "distribution/ipfs.py", "lean-toolchain", "demo/Bytecode.lean",
    "portable/ExitModel.lean", "portable/pcc", "portable/Verify.lean",
)


def snapshot(directory):
    if directory.is_symlink() or not directory.is_dir():
        raise ValueError(f"expected a trusted wallet directory at {directory}")
    allowed = {directory / name for name in FILES}
    folders = {f.parent for f in allowed}
    for path in directory.rglob("*"):
        if path.is_symlink() or path not in (folders if path.is_dir() else allowed):
            raise ValueError(f"unexpected file or link in wallet: {path}")
    for name in FILES:
        path = directory / name
        if not path.is_file():
            raise ValueError(f"missing wallet file: {name}")
    return {name: (directory / name).read_bytes() for name in FILES}


def validate(directory):
    for name, data in snapshot(directory).items():
        if data != (ROOT / name).read_bytes():
            raise ValueError(f"wallet differs from the trusted checker: {name}")


def install(target):
    target.mkdir(mode=0o700)
    for name in FILES:
        path = target / name
        path.parent.mkdir(exist_ok=True)
        shutil.copy(ROOT / name, path)
    validate(target)
    return target


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    install(parser.parse_args().destination)
