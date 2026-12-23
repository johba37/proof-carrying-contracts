# Who can empty a 30-byte vault?

[Proof-carrying contracts](../../README.md)

**A recovery registry can list your key while the contract still lets someone else withdraw. How can a wallet tell?**

This ERC-8499 experiment uses a 30-byte Ethereum vault. The wallet chooses a precise question about the bytecode. The developer supplies a Lean proof. Anyone can check the proof locally. A registry can help find the account, but it never gets to choose what counts as control.

[Read the question](Challenge.lean#L22) · [Read the proof](Certificate.lean#L68) · [Download the replay ZIP (16 MB)](https://raw.githubusercontent.com/johba37/proof-carrying-contracts/main/experiments/vault/sweep-replay.zip)

## Who can withdraw?

The [runtime](runtime.hex) compares `CALLER` with an address embedded in the code. For a successful direct call under the [assumptions below](#what-the-proof-covers), only that caller can empty the vault. Here is what the [executable examples](Tests.lean) check with a vault holding 42 wei and a payee holding 7 wei.

| Immediate caller | Vault afterwards | Payee afterwards |
| --- | ---: | ---: |
| Embedded address | 0 wei | 49 wei |
| Another address | 42 wei | 7 wei |

The proof quantifies over callers and balances. A recovering wallet still has to check the actual runtime, compare the embedded address with the recovered address, and check the fork and account state. **Never fund this test vault.**

## Replay without building the project

Run the commands below from `experiments/vault/`. On Linux with Lean 4.36.0, Lake and bubblewrap (`bwrap` on PATH), download the ZIP above or use the copy in the repository. The archive contains both exports and their definitions. Replay works offline once the toolchain is installed.

```sh
unzip sweep-replay.zip
cd sweep
sha256sum -c SHA256SUMS
lake comparator --config comparator.json \
  --challenge-from-export Challenge.ndjson \
  --solution-from-export Certificate.ndjson
```

Look for `Your solution is okay!` and exit status zero. To see the checker reject an unfinished proof, use `Challenge.ndjson` as the solution too. It fails on `sorryAx`.

The ZIP is a self-contained demonstration. Its checksums detect corruption. For an independent decision, the wallet must pin its own question and [comparison policy](comparator.json) before receiving a proof. Replay checks the exported mathematics. It does not read a live account or establish that a source checkout produced those exports.

## Build from source

From `experiments/vault/` on Linux with Git, Elan and bubblewrap (`bwrap` on PATH), run the following commands on a reviewed copy. The initial fetch uses GitHub. All ten dependency revisions are locked in [lake-manifest.json](lake-manifest.json).

```sh
lake build
lake build +Challenge +Certificate
lake comparator --paranoid
```

The first command builds the proof and runs the concrete examples. The second builds the two comparison modules separately. They declare the same names, so keep them out of each other's imports. The three `sorry` warnings in Challenge are intentional. The solution must provide proofs. The last command asks the bundled checkers and Lean kernel to check the solution under [comparator.json](comparator.json). Expect a zero exit status and `Your solution is okay!` on success.

The direct dependency is [EVMLean](https://github.com/lefterislazar/EVMLean/tree/771bd5bfa1043f8bfec69bba2f6f4c71e12fdcc0). It pulls in Mathlib. The first build can take several minutes. Lake manages the pinned dependencies. You can run this example without an Ethereum node, wallet, registry account or signing key.

## What the proof covers

The verifier must fix the question and comparator policy independently of the solution. A publisher who can substitute both can prove a different claim. The supplied hashes in [statements.tsv](statements.tsv) are regression vectors for this example. They are useful as trust anchors only when obtained independently.

| Obligation | Meaning |
| --- | --- |
| `Sweep.check_iff` | Acceptance means the code matches the layout and the recovered address equals the embedded caller. |
| `Sweep.noBypass` | A successful execution by another caller leaves the account map and substate unchanged relative to code entry. |
| `Sweep.wallet` | Under the listed Prague preconditions, a successful direct withdrawal pays the full balance to the embedded caller. It specifies the resulting map and substate. |

[Engine.lean](Engine.lean) and [Vault.lean](Vault.lean) connect the code to EVMLean execution. [Tests.lean](Tests.lean) checks a matching runtime, both address mismatches, a one-bit mutation of each byte, payouts and insufficient gas. The example uses a funded, ordinary account outside creation with a distinct existing payee. Code entry is after any incoming value transfer. The claim excludes transaction fees and outer-frame rollback. It does not prove who controls the caller, guarantee that a transaction succeeds or authenticate live chain data. This fixture uses SELFDESTRUCT under Prague rules. Never fund it.

## Optional QED interoperability check

The solution in the ZIP was exported locally with [QED](https://github.com/stubbi/qed). The bundled challenge was reconstructed from the [public question](https://gateway.pinata.cloud/ipfs/bafybeieao5mdg2yw73a77s2jsd3nsymipqbtko3ybkktzzcbpq2oeywqgu/Property.lean). The comparator checks agreement on the selected statements and their definitions. Equivalent exports can differ at the byte level. This example has no hosted QED verdict.

Use the QED sources at commit `3258ea0314c556c3054c4c5a085b7ae2c7da7548`. This check requires Bash, Python 3, Rust and QED's build dependencies. Run from `experiments/vault/` after the Lake builds. Keep the tool checkout outside the project.

```sh
tools=$(mktemp -d)
git clone https://github.com/stubbi/qed.git "$tools/qed"
git -C "$tools/qed" checkout --detach 3258ea0314c556c3054c4c5a085b7ae2c7da7548
sh "$tools/qed/deploy/lean/build.sh" leanprover/lean4:v4.36.0 "$tools/exporter"
(cd "$tools/qed" && CARGO_PROFILE_DEV_DEBUG=0 cargo build --locked --bin qed-verify)
bash export.sh "$tools/exporter/bin/qed-export" exports
python3 check_statements.py "$tools/qed/target/debug/qed-verify" exports
lake comparator --challenge-from-export exports/Challenge.ndjson \
  --solution-from-export exports/Certificate.ndjson
```

The exporter writes local declaration ownership records and Lean exports. The Python check reads the three targeted declarations through `qed-verify inspect`, checks their defining modules and compares the six statement hashes and axiom sets against the fixture policy. The final comparator command checks the supplied exports. Files generated in `exports/` include the solution. These commands do not upload them, run QED's full worker pipeline, or obtain a registry verdict.
