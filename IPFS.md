# Check a deployed contract from a property CID and an address

[Back to the demos](README.md) · [The exit rule](EXIT.md)

**Can I switch implementations within 48 hours if the vendor disappears?**

The wallet chooses the rule, reads the deployed runtime from its Ethereum node and checks a proof it discovers over IPFS. It needs no proof CID or Solidity source from the developer.

```sh
property=$(./pcc id 48)
./pcc check "$property" "$address"
```

This assumes a running Kubo node at `IPFS_PATH`, a trusted chain endpoint at `ETH_RPC_URL`, and an address with published evidence. To try it from scratch, run the private test below.

```mermaid
flowchart LR
    C["Community"] -->|Rule and model| I["IPFS"]
    D["Developer"] -->|Proof and IPNS index| I
    I -->|Candidate evidence| W["Wallet checks with Lean"]
    E["Ethereum RPC"] -->|Deployed bytes| W
```

## Run the whole exchange locally

Use a reviewed checkout on Linux with Python 3.10+, Lean 4.36.0, Kubo (`ipfs`) and Foundry (`forge` and `anvil`). Forge needs Solidity 0.8.33 in its local cache for offline compilation. Tested with Kubo 0.43.1 and Foundry 1.9.0.

The test starts a fresh Anvil chain and three temporary Kubo nodes with separate identities, homes and blockstores. They connect only over loopback with a fresh private swarm key. No public bootstrap peers or existing IPFS repositories are used.

```sh
./pcc demo ipfs
./pcc demo ipfs --hours 0
```

| Deployed contract | 48 hours | 0 hours | 48h proof bytes, raw → compressed |
| --- | --- | --- | ---: |
| ImmediateExit | PASS | PASS | 39,585 → 14,403 |
| DelayedExit | PASS | FAIL | 90,868 → 32,365 |
| VendorVeto | FAIL | FAIL | 31,241 → 11,766 |
| Simple, an unrelated contract | UNKNOWN | UNKNOWN | — |

The 48-hour property occupies 112 bytes. Its shared Lean profile occupies 6,825 bytes. The table shows measured sizes from one run, excluding discovery and network overhead.

The test also checks that ImmediateExit returns UNKNOWN before publication. It prints addresses, runtime hashes and Bitswap payload sizes, then removes the temporary chain and nodes.

To inspect the wallet separately, install it from a trusted copy of the same revision **before** starting the publishers. The [installer](integration/install_wallet.py) copies the checker, model and tooling without producer proofs, contract fixtures or compiled modules.

```sh
wallet=$(mktemp -d)/wallet
python3 integration/install_wallet.py "$wallet"
"$wallet/pcc" id 48
python3 integration/e2e.py --wallet-dir "$wallet"
```

## Add a new implementation

```sh
./pcc demo external
```

[StrictExit](examples/strict-exit/) accepts only a packed 20-byte replacement address. The same wallet checks the deployed controller before and after the developer publishes a proof. Its result changes from `UNKNOWN` to `PASS` without installing any new code.

The developer uses the following command on a dedicated publisher node with the published property CID and compiled runtime. The [example proof](examples/strict-exit/Proof.lean) imports the generated target and proves `Exit.Policy Target.runtime Target.budget`.

```sh
./pcc publish proof "$property" runtime.hex --lean Proof.lean
```

Pass only trusted local source to `--lean`. The developer compiles it locally. The wallet checks proof data against its existing model without loading the developer's source. Omitting `--lean` selects the bundled proofs for ImmediateExit, DelayedExit and VendorVeto.

## What each participant does

These are the commands the test coordinates on separate nodes. Each publisher starts with a new dedicated `IPFS_PATH` initialized with `./pcc init --local`. The [harness](integration/local.py) sets up the private network before starting their daemons. Publishing updates the developer node's IPNS name, so keep its repository dedicated to this demo.

1. The community runs `./pcc publish property 48`. The property CID commits to the claim, wait in seconds, and a profile containing the Lean version and [model](portable/ExitModel.lean).
2. The developer runs `./pcc publish proof "$property" runtime.hex` with the compiled runtime, and publishes a zlib-compressed proof of the property or its negation. The publisher announces a lookup key derived from the property CID and SHA-256 of the raw runtime bytes. Its IPNS directory maps that key to the proof CID.
3. The wallet computes the expected property CID offline with `./pcc id 48`. It can inspect the published JSON with `./pcc fetch "$property"`. The [check command](cli.py) looks up providers, resolves their directories and verifies candidate proofs against the bytes read at the reported block number.

## What the result means

**PASS (0)** proves the [policy](portable/ExitModel.lean#L100-L129) in the installed model. **FAIL (1)** proves its negation. **UNKNOWN (2)** means the check could not establish either result. Missing, invalid or unavailable evidence must never count as approval.

The wallet trusts its installed Lean toolchain, [proof checker](portable/Verify.lean), model and Ethereum RPC endpoint. The downloaded profile must match the installed copy. The kernel checks the proof against the exact statement the wallet builds from the runtime and policy. No downloaded Lean source runs. Providers can withhold evidence or delay discovery. A block number alone does not establish finality or authenticate chain data.

This prototype covers the [exit controllers and assumptions](EXIT.md#what-counts-as-a-switch-in-this-demo). It checks the ability to change a pointer, assumes the user can act as owner, and does not establish how a real wallet routes calls through that pointer.
