# Which account should a wallet offer on restore?

Suppose a registry lists your phone and laptop keys for two accounts. Someone else could have registered your public keys on an account whose code also accepts an administrator acting alone. A wallet can check the payment rule before showing either candidate as a match.

The [wallet rule](RequireBoth.lean) asks whether `canWithdraw` returns **exactly** `phone && laptop` for every combination of three approval flags. An administrator can neither replace a missing approval nor veto a valid pair.

| [Compiled policy](../../demo/src/Policies.sol) | Wallet result | Evidence |
| --- | --- | --- |
| `PhoneFirst` | PASS | [Proof](PhoneFirst.lean) by checking all eight inputs |
| `Backdoor` | FAIL | [Refutation](Backdoor.lean) with phone false, laptop false, admin true |

For a separate rule covering a single recovered signer, [try the CREATE2 exercise](../recovery/). It reads authenticated storage and tests signed payments on a local chain.

## Check the runtime bytes

Run from the repository root. PCC retrieves the [published property and proofs](../../docs/ipfs.md) over HTTPS by default. The wallet needs the property CID and its own copy of the runtime bytes.

```sh
rule=bafyreid4tb5quskz6k42hsodn6loms2evh6zqxws3uwikwyo34dwthf42e
./pcc check "$rule" --runtime demo/runtime/PhoneFirst.hex
./pcc check "$rule" --runtime demo/runtime/Backdoor.hex
```

The second command should exit with status 1 for a verified refutation. Unavailable evidence yields UNKNOWN (2). The demonstration uses [local runtime fixtures](../../demo/runtime/). For a deployed policy, supply the address in place of `--runtime FILE` and set `ETH_RPC_URL`.

## Reproduce the property and evidence

Run from the repository root. Building and computing the CID work offline.

```sh
(cd examples/restore && ../../pcc build)
rule=$(cd examples/restore && ../../pcc id restore-both-keys)
echo "$rule"
```

Use a running Kubo node and share the [index name](../../docs/ipfs.md#proof-indexes) with readers via `PCC_INDEXES`. These commands publish to the configured IPFS network.

```sh
# Wallet rule author
(cd examples/restore && ../../pcc publish property restore-both-keys)

# Developer proving the rule, or a reviewer refuting it
index=$(./pcc init --index)
echo "$index"
export PCC_PUBLISH_INDEX="$index"
./pcc publish proof "$rule" demo/runtime/PhoneFirst.hex --lean examples/restore/PhoneFirst.lean
./pcc publish proof "$rule" demo/runtime/Backdoor.hex --lean examples/restore/Backdoor.lean
```

## What this establishes

The [model](RequireBoth.lean) checks every byte of the two supported Solidity layouts and follows their branches one basic block at a time. It covers zero-value calls with the canonical selector and three ABI Boolean words, ignoring gas. Any other layout gives `none`. We checked that this model agrees with the [instruction interpreter](../../demo/Demo.lean) on all eight inputs for each fixture.

The flags stand for independently authenticated approvals of the same payment. The examples are pure policy contracts. They do not authenticate signatures or move funds. A wallet would still need evidence that the account uses this policy for every withdrawal, that the two flags correspond to the recovered keys, and that other code cannot bypass it.
