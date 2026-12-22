# Check a deployed contract from a property CID and an address

[Back to the demos](README.md) · [Author a property](AUTHORING.md) · [DNS and ENS catalogs](CATALOGS.md) · [The exit rule](EXIT.md)

**Can I switch implementations within 48 hours if the vendor disappears?**

The wallet chooses the rule, reads the deployed runtime from its Ethereum node and checks a proof it discovers over IPFS. It needs no proof CID or Solidity source from the developer.

```sh
property=bafyreic747h3bqm26rrealdkcn2ioe3bqtqx7cflwf7qxm6qj2sywfv6q4
./pcc check "$property" "$address"
```

This assumes a running Kubo node at `IPFS_PATH`, a trusted RPC at `ETH_RPC_URL` supporting canonical block-hash reads, and an address with published evidence. To try it from scratch, run the private test below.

```mermaid
flowchart LR
    C["Community"] -->|Rule and model| I["IPFS"]
    D["Developer"] -->|Proof and IPNS index| I
    I -->|Candidate evidence| W["Wallet checks with Lean"]
    E["Ethereum RPC"] -->|Deployed bytes| W
```

## Check values that can change

A property can name storage slots, the deployed address, the chain ID and values supplied by the wallet. These sources belong to the property CID. Their current values stay out of IPFS. One developer proof can therefore cover different owners of the same runtime. Try the [live input demo](examples/owner-check/).

```sh
./tools/examples inputs
```

The wallet asks its trusted RPC for the latest block hash and uses that hash with `requireCanonical` when reading code and storage. An unsupported RPC or missing input yields UNKNOWN. Each verified address result includes the block number and hash. Rules in one catalog check share that block and reuse repeated reads of the same slot. A new check starts with a fresh snapshot. The same proof can give a different verdict at a later block.

## Discover a proof graph

Run [the proxy example](examples/composition/) with `./tools/examples composition` or [the shared proof example](examples/graph/) with `./tools/examples graph`. The wallet starts with the property CID, target address and any named inputs. It reads all code paths declared by that property at one block hash.

A link proof names the property and code positions for each premise. Position 0 is the target of that proof. Further positions follow its declared code inputs. The wallet resolves each premise by property CID and observed runtime digest, repeating until it reaches ordinary positive proofs. It checks each distinct claim once per graph, even when two branches need it. Supplying `--proof` chooses the final proof only.

Each compressed proof is an independent raw IPFS block. Link headers contain text references. Pin the properties and their evidence separately. A developer can publish a replacement implementation proof without republishing the composition theorem. Link proofs from the earlier fixed-pair experiment need to be rebuilt with [indexed references](AUTHORING.md#compose-proofs). Existing property CIDs and ordinary proofs are unchanged.

## Verify offline

```mermaid
flowchart LR
    W["Wallet chooses property CID"] --> R["Resolver"]
    W --> V["Offline verifier"]
    E["Ethereum RPC + wallet values"] --> R
    I["IPFS properties + proofs"] --> R
    R -->|Code bytes, values, claims| V
    V --> D["PASS / FAIL / UNKNOWN"]
```

A wallet can call the [verifier](distribution/verifier.py) directly. Here is the internal Python interface for a property with a wallet input named `owner`. The wallet chooses `prop`, `address` and an integer `owner`.

```python
from distribution import ethereum, inputs, property_dag, resolver, verifier

# Online
rule = property_dag.fetch(prop)
snapshot = ethereum.subject(address)
codes, addresses, rows = resolver.observe([snapshot], inputs.names(rule), {"owner": owner})
candidates = resolver.resolve(prop, rule, codes)
claims = next(candidates, ())

# Offline, with the pinned Lean toolchain and reviewed local model
statuses = verifier.verify(prop, codes, rows, claims)
```

`codes` starts with the target runtime, followed by the declared code inputs. Each row holds one account's scalar observations. Each claim contains code positions, a predicate table and its compressed proof. The verifier recomputes the property CIDs, reconstructs the graph and runs Lean. A status of 0 means PASS, 1 means FAIL and 2 means UNKNOWN. The CLI tries further candidates when a check returns UNKNOWN.

A replay answers the question for the supplied bytes and values. The wallet remains responsible for authenticating them and deciding whether its snapshot is fresh enough. Keep the block hash and addresses with the wallet's record of the check. A new block may change the result.

Run `./tools/examples graph` to see the same six claims checked in a [separate installation](integration/install_wallet.py) with only the verifier and its dependencies. The [test](integration/offline.py) uses a private network namespace when available on Linux. The interface stays internal. There is no new file format or publication step.

## Check bytes from another source

A companion app can obtain the runtime independently and supply a hex file, optionally prefixed with `0x`. The portable verifier accepts 1–24,576 bytes and preserves leading zeroes.

```sh
./pcc check "$property" --runtime runtime.hex
./pcc check "$property" --runtime runtime.hex --proof "$proof_cid"
```

With a property CID these checks need only IPFS and the installed verifier. A result marked `source=runtime` applies to the supplied bytes. The caller must establish which contract or deployment those bytes belong to. A rule using the exit interpreter still assumes its EVM semantics.

Use `--proof CID` for one known proof. The checker fetches the block directly from IPFS and performs the same kernel check. Otherwise it searches up to four providers by default. Set `PCC_MAX_PROVIDERS` to an integer from 1 to 32 to change that budget. More providers may improve availability and increase latency.

## Retrieve the mathematical definitions

Reproduce the example CID offline from the [wallet rules](examples/wallet-rules/). Then use a Kubo node with access to the published blocks to inspect what that CID commits to.

```sh
(cd examples/wallet-rules && ../../pcc build)
property=$(cd examples/wallet-rules && ../../pcc id right-to-exit)
./pcc show "$property"
./pcc fetch --predicate "$property" > rule.expr
./pcc fetch --definitions "$property" > model.ndjson
./pcc fetch --raw "$property" > property.cbor
```

Each property links a Lean expression and one [installed model](distribution/models.py). For the exit example the model is [ExitModel](portable/ExitModel.lean). The 48-hour deadline lives in [the expression](examples/wallet-rules/RightToExit.lean). `show` renders it in Lean. `fetch --definitions` checks all five blocks and emits the shared export of 694 declarations (1,298,108 bytes).

```mermaid
flowchart TD
    A["Right to exit · 99 B"] --> P["Predicate · 194 B"]
    B["No outsider writes · 99 B"] --> Q["Predicate · 300 B"]
    A --> C["Definitions · 122 B"]
    B --> C
    C --> D["Model · 188,641 B"]
    C --> E["Exit rules · 6,576 B"]
```

The root and definitions index use DAG-CBOR. Each predicate is a raw expression table. The two compressed definition blocks are zlib streams. The entire right-to-exit graph occupies 195,632 bytes. Adding the second property costs 399 bytes. Pin each root recursively to retain all its dependencies.

A rule like `code.size < 512` uses the smaller Bytecode model. Its graph consists of a 99-byte root, a 180-byte predicate, a 76-byte index and one 54,761-byte compressed block. That totals 55,116 bytes. Other bytecode rules reuse the index and model. The two environments have separate exports, so a catalog using both pins both sets of blocks.

[Rebuild and check the exported definitions](tools/exit-model/README.md) with the pinned QED reader. QED checks the reconstructed declaration hashes and axiom sets at build time. The CID identifies an exact encoding, so changing serialization or compression can change it. Wallets compare the property to the reviewed model locally and can check a runtime without downloading the exported definitions, Rust or QED.

The compact `proof-v2` format requires rebuilding and reannouncing earlier proofs. This proof format change preserves property CIDs. The two rules in [wallet-rules](examples/wallet-rules/) keep their existing CIDs. Bytecode-only predicates previously linked to ExitModel now have new CIDs. Rebuild and republish those properties, proof announcements and affected catalogs. Review the new CIDs before updating wallet pins.

## Run the whole exchange locally

Use a reviewed checkout on Linux with Python 3.11+, Lean 4.36.0, Kubo (`ipfs`) and Foundry (`forge` and `anvil`). Run `(cd demo && forge build)` once to cache Solidity 0.8.33 for offline compilation. Tested with Kubo 0.43.1 and Foundry 1.9.0.

The test starts a fresh Anvil chain and three temporary Kubo nodes with separate identities, homes and blockstores. They connect only over loopback with a fresh private swarm key. No public bootstrap peers or existing IPFS repositories are used.

```sh
./tools/examples ipfs
./tools/examples ipfs --hours 0
```

| Deployed contract | 48 hours | 0 hours | 48-hour proof bytes, raw → compressed |
| --- | --- | --- | ---: |
| ImmediateExit | PASS | PASS | 39,450 → 14,390 |
| DelayedExit | PASS | FAIL | 90,602 → 32,313 |
| VendorVeto | FAIL | FAIL | 30,986 → 11,712 |
| Simple, an unrelated contract | UNKNOWN | UNKNOWN | — |

These measurements exclude discovery and network overhead. In the 48-hour run the developer fetched 293 bytes for the property. The fresh wallet received 59,318 bytes over Bitswap for all four checks.

The test also checks that ImmediateExit returns UNKNOWN before publication. It prints addresses, runtime hashes and Bitswap payload sizes, then removes the temporary chain and nodes.

To inspect the wallet separately, install it from a trusted copy of the same revision **before** starting the publishers. The [installer](integration/install_wallet.py) copies the checker, model and tooling without producer proofs, contract fixtures or compiled modules.

```sh
wallet=$(mktemp -d)/wallet
python3 integration/install_wallet.py "$wallet"
./tools/examples ipfs --wallet-dir "$wallet"
```

## Add a new implementation

```sh
./tools/examples external
```

[StrictExit](examples/strict-exit/) accepts only a packed 20-byte replacement address. The same wallet checks the deployed controller before and after the developer publishes a proof. Its result changes from `UNKNOWN` to `PASS` without installing any new code.

The developer uses the following command on a dedicated publisher node with the published property CID and compiled runtime. The [example proof](examples/strict-exit/Proof.lean) imports the generated target and proves `Target.property Target.runtime`.

```sh
./pcc publish proof "$property" runtime.hex --lean Proof.lean
```

Pass only trusted local source to `--lean`. The developer compiles it locally. The wallet checks proof data against its existing model without loading the developer's source.

## What each participant does

These are the commands the test coordinates on separate nodes. Each publisher starts with a new dedicated `IPFS_PATH` initialized with `./pcc init --ipfs --local`. The [harness](integration/local.py) sets up the private network before starting their daemons. Publishing updates the developer node's IPNS name, so keep its repository dedicated to this demo.

1. The community runs `pcc build` and `pcc publish --expect "$reviewed"` in its project. A catalog lists the property CIDs. For a single property, `pcc publish property right-to-exit` pins the same graph without the catalog.
2. The developer runs `pcc publish proof "$property" runtime.hex --lean Proof.lean`. The publisher announces a lookup key derived from the property CID and SHA-256 of the runtime bytes. Its IPNS directory maps that key to the compressed proof CID.
3. The wallet selects the property CID, for example from a reviewed catalog. The [check command](cli.py) looks up providers, resolves their directories and verifies candidate proofs against the bytes and any required storage words read at the selected block hash.

## What the result means

**PASS (0)** proves the selected property in the installed model. **FAIL (1)** proves its negation. **UNKNOWN (2)** means the check could not establish either result. Missing, invalid or unavailable evidence must never count as approval.

The wallet trusts its installed Lean toolchain, [proof checker](portable/Verify.lean), model and Ethereum RPC endpoint. The checker requires an exact match to the expected property encoding and checks the installed toolchain file and model sources against recorded hashes. The kernel checks the proof against the exact statement the wallet builds from the runtime and policy. No downloaded Lean source runs. Providers can withhold evidence or delay discovery. A block number alone does not establish finality or authenticate chain data.

The [right-to-exit example](EXIT.md#what-counts-as-a-switch-in-this-demo) checks the ability to change a pointer, assumes the user can act as owner, and does not establish how a real wallet routes calls through that pointer.
