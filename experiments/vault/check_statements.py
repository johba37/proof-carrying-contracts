"""Cross-check a reviewed fixture with QED's local inspector. No proof checking here."""

import argparse
import json
import re
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
STANDARD = {"propext", "Classical.choice", "Quot.sound"}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def verify_report(report, expected, module):
    found = {}
    for line in report.splitlines():
        # qed-verify inspect (3258ea0) emits one unindented summary per requested name.
        match = re.fullmatch(
            r"(\S+): theorem type [0-9a-f]{64} statement ([0-9a-f]{64}) closure [0-9a-f]{64} local [0-9a-f]{64} axioms (\[.*\])",
            line,
        )
        if not match:
            continue
        name, statement, axioms = match.groups()
        require(name not in found, f"{module} duplicate {name}")
        found[name] = statement
        extra = set(json.loads(axioms)) - STANDARD
        require(
            extra == ({"sorryAx"} if module == "Challenge" else set()),
            f"{module} {name} unexpected axioms {extra}",
        )
    require(found == expected, f"{module} statement mismatch or unreadable report")


def check(program, exports):
    config = json.loads((HERE / "comparator.json").read_bytes())
    expected = dict(row.split() for row in (HERE / "statements.tsv").read_text().splitlines())
    require(sorted(config["theorem_names"]) == sorted(expected), "target set changed")
    require(set(config["permitted_axioms"]) == STANDARD, "axiom policy changed")
    for module in ("Challenge", "Certificate"):
        records = [
            json.loads(line) for line in (exports / f"{module}.jsonl").read_bytes().splitlines()
        ]
        for n in expected:
            owners = [r["module"] for r in records if r["name"] == n and r["kind"] == "theorem"]
            require(owners == [module], f"{n} missing or ambiguous in {module}")
        report = subprocess.run(
            [program, "inspect", exports / f"{module}.ndjson", *expected],
            check=True,
            capture_output=True,
            text=True,
        )
        verify_report(report.stdout, expected, module)
        print(f"{module} matched {len(expected)} statement hashes and expected axiom policy")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("qed_verify", type=Path)
    parser.add_argument("exports", type=Path)
    args = parser.parse_args()
    check(args.qed_verify.resolve(), args.exports)
