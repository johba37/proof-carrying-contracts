# Proof-carrying contracts

**Publish a rule once. Check it against contract bytecode with one command.**

PCC finds proofs on IPFS and verifies them locally with Lean. A property is a precise question about a contract. Its content identifier (CID) fixes the question and its definitions. Anyone can publish a proof or a refutation.

```mermaid
flowchart LR
    A["Property author"] -->|Lean rule| C["Catalog on IPFS"]
    D["Contract developer or reviewer"] -->|Proof or refutation| I["IPFS"]
    C -->|Property CID| V["pcc check"]
    I -->|Evidence| V
    E["Runtime bytecode + required inputs"] --> V
    V --> R["PASS · FAIL · UNKNOWN"]
```

**PASS** means the property holds. **FAIL** means a checked refutation establishes that it fails. **UNKNOWN** means PCC couldn't verify either answer. The exit codes are 0, 1 and 2 respectively. Invalid syntax exits 64 without a verdict.

## Get started

On Linux, install Python 3.11+ and [Elan](https://lean-lang.org/install/). From this checkout run

```sh
./install
export PATH="$HOME/.local/bin:$PATH"
pcc help tutorial
```

Keep the checkout in place. The tutorial takes you from an empty directory to a verified proof offline. Run `pcc help check` for command examples or `man pcc` for the installed reference.

Start with `pcc list` in an empty directory. It shows the bundled Winterlock catalog, other catalogs you have visited and [copies you fetched](docs/saving.md). This works offline. Inside a project, `pcc list` shows local names and `pcc list --all` opens the same overview.

For online access, install [Kubo](https://docs.ipfs.tech/install/command-line/) and BIND’s `delv`. Start `ipfs daemon` in another terminal. Run `ipfs init` first on a new node. Then refresh the [Winterlock catalog](examples/winterlock.toml) and inspect a rule.

```sh
catalog=winterlock.app
pcc list "$catalog"
pcc show "$catalog/restore-both-keys"
```

If your local resolver strips DNSSEC data, run `export PCC_DNS_SERVER=1.1.1.1` and retry. To run the same checks without DNS, use the [fixed snapshot](CATALOGS.md#winterlock-snapshot).

| What you want | Command |
| --- | --- |
| [Read and save a rule offline](docs/saving.md) | `pcc fetch winterlock.app/right-to-exit` creates `right-to-exit/statement.txt` and its checked data |
| [Keep a short name and track changes](CATALOGS.md#use-a-short-name) | `pcc add winterlock.app/right-to-exit` saves the CID in `pcc.toml` |
| [Inspect a definition](docs/lean-env.md) | `pcc show winterlock.app/right-to-exit --print Exit.ExitWithin` |
| [Prove a property locally](docs/local-proofs.md) | `pcc prove PROPERTY runtime.hex --init Proof.lean` |

The short explanations for these examples come from installed notes keyed by exact property CID. Lean checks the mathematical expression. Each check needs separate evidence for the contract bytecode.

## 1. Restore spoofing

Two accounts list the same phone and laptop keys. Which one requires **both** approvals? The second policy also lets an administrator approve a payment alone.

```sh
pcc check "$catalog/restore-both-keys" --runtime demo/runtime/PhoneFirst.hex  # PASS
pcc check "$catalog/restore-both-keys" --runtime demo/runtime/Backdoor.hex    # FAIL
```

The [rule](examples/restore/) checks all eight combinations of three approval flags for these two compiled policies. It assumes the approvals have already been authenticated.

For a [full recovery exercise](examples/recovery/), run `./tools/examples recovery`. It restores a test signer, checks three CREATE2 addresses before and after deployment, then tries signed ETH transfers. Two accounts have identical code. Only one of them allows a second signer.

For the [single-signer EVM proof](experiments/evm-lift/), run `./tools/examples lifecycle` with Kubo running. It fetches the proof from IPFS, verifies it in Lean, then prefunds a predicted address, deploys the account and withdraws its balance on Anvil. The first run builds a separate EVM model.

[Verify once and evaluate offline](docs/runtime.md) with `pcc prepare` and `pcc evaluate`. A wallet can reuse a checked predicate across deployments without running Lean during recovery.

## 2. Right to exit

Can the owner switch implementations within 48 hours if the vendor disappears?

```sh
pcc show "$catalog/right-to-exit"
pcc check "$catalog/right-to-exit" --runtime demo/runtime/ImmediateExit.hex  # PASS
pcc check "$catalog/right-to-exit" --runtime demo/runtime/VendorVeto.hex     # FAIL
```

`show` checks the property with Lean and prints its expression. In `Exit.Policy code 172800#256`, the budget is 172,800 seconds (48 hours) encoded as a 256-bit word.

The [exit rule](EXIT.md) also requires outsider calls to leave state unchanged and checks that calls preserve the stored timestamp bound. The first controller allows an immediate switch. In the second, a silent vendor can block it indefinitely.

## 3. Check a deployed Safe on Ethereum

Does the [Lido Lend Operational Committee Safe](examples/safe/) use the expected Safe 1.4.1 implementation?

```sh
export ETH_RPC_URL=https://ethereum-rpc.publicnode.com
pcc check "$catalog/safe-implementation" 0x4f29aA4c299e17176b48c41D67ee97aE673d29bC \
  --input implementation=0x41675C099F32341bf84BFc5382aF534df5C7461a
```

Add `--json` to a single check to record the property, target, public inputs, proof CID, runtime digest, checker build and block information. An UNKNOWN record includes a reason and may omit fields that PCC could not establish. Keep the invocation with your results, especially if lookup fails.

PCC reads the proxy bytecode and storage at one block from your RPC provider. The proof checks the chain, exact proxy bytes and implementation address. Owners, modules and the implementation's behavior are separate questions.

## Prove a property locally

```sh
mkdir my-rules && cd my-rules
pcc init
pcc build
printf '0x00\n' > runtime.hex
pcc prove size-limit runtime.hex --init Proof.lean
cat Proof.lean
```

The starter checks that the runtime is shorter than 512 bytes. Review the generated file before compiling it. Only compile trusted local Lean code.

```sh
pcc prove size-limit runtime.hex --lean Proof.lean
pcc check size-limit --runtime runtime.hex --proof runtime.pcc
```

The example works offline with the installed toolchain. Expect CHECKED when the certificate is created and PASS on replay. [Try your Solidity build](docs/local-proofs.md#use-your-solidity-build). Follow the [authoring guide](AUTHORING.md) to publish a property and prove it for your bytecode.

[DNS and ENS catalogs](CATALOGS.md) · [Proof discovery](IPFS.md) · [Offline verification](IPFS.md#verify-offline) · [Model assumptions](ASSUMPTIONS.md) · [More examples](docs/examples.md)
