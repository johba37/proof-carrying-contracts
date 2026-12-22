"""Install only the trusted checker and its model in a new directory."""
from pathlib import Path
import argparse
import shutil

ROOT = Path(__file__).resolve().parents[1]
VERIFIER = (
    "distribution/composition.py", "distribution/content.py", "distribution/identity.py",
    "distribution/inputs.py", "distribution/models.py", "distribution/verifier.py", "distribution/predicate.py",
    "portable/modules.py", "portable/runtime.py", "lean-toolchain", "demo/Bytecode.lean",
    "portable/ExitModel.lean", "portable/PccCodec.lean", "portable/Predicate.lean", "portable/pcc", "portable/Verify.lean",
)
FILES = VERIFIER + (
    "pcc", "distribution/cli.py", "distribution/commands.py", "distribution/ipfs.py",
    "distribution/domains.py", "distribution/catalog.py", "distribution/gateway.py",
    "distribution/project.py", "distribution/ethereum.py", "distribution/property_dag.py",
    "distribution/resolver.py", "distribution/lean_env.py", "distribution/bundle.py",
    "distribution/display.py", "distribution/proving.py", "distribution/library.py",
)


def snapshot(directory, files=FILES):
    if directory.is_symlink() or not directory.is_dir():
        raise ValueError(f"expected a trusted wallet directory at {directory}")
    allowed = {directory / name for name in files}
    folders = {f.parent for f in allowed}
    for path in directory.rglob("*"):
        if path.is_symlink() or path not in (folders if path.is_dir() else allowed):
            raise ValueError(f"unexpected file or link in wallet: {path}")
    for name in files:
        path = directory / name
        if not path.is_file():
            raise ValueError(f"missing wallet file: {name}")
    return {name: (directory / name).read_bytes() for name in files}


def validate(directory, files=FILES):
    for name, data in snapshot(directory, files).items():
        if data != (ROOT / name).read_bytes():
            raise ValueError(f"wallet differs from the trusted checker: {name}")


def install_verifier(target):
    return install(target, VERIFIER)


def install(target, files=FILES):
    target.mkdir(mode=0o700)
    for name in files:
        path = target / name
        path.parent.mkdir(exist_ok=True)
        shutil.copy(ROOT / name, path)
    validate(target, files)
    return target


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    install(parser.parse_args().destination)
