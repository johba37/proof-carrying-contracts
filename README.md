# Proof-carrying contracts

**A contract can ship with a proof about its deployed bytecode. A wallet can check that proof itself, even for code it has never seen before.**

1. **The wallet chooses a rule.** It is a precise statement in [Lean](https://lean-lang.org/), for example "nobody can pay without both of my keys".
2. **The developer proves it** for the exact runtime bytecode. The proof is separate data, so the contract does not change.
3. **The wallet checks it** on its own machine against the deployed bytecode. A proof for other bytes or another rule is not accepted.

The wallet needs no allowlist and does not have to trust the developer.

## Check two contracts

You need [Node.js](https://nodejs.org/) 18 or later and [Foundry](https://getfoundry.sh/). Run the commands from a clone of this repository.

```sh
npm install -g ethotype
ethotype setup                                             # once: downloads Lean

export ETH_RPC_URL=https://ethereum-rpc.publicnode.com     # or your own mainnet node
export ETHOTYPE_INDEXES=bafyreid2ca3d4tnlie6iptq5zyxlc2p4ruohvo3hehjkdqwz34odnr4mqq,bafybeifo44wje3g36midckboudqoqcqr344pfo7xgxolvollwty7fwhukq

ethotype list johba37.eth                                  # the published rules
ethotype show johba37.eth/exclusive-spending-permission    # read a rule before you rely on it
```

The second `export` says where the proofs are listed.

[Two contracts](demo/src/Policies.sol) have the same Solidity interface, and a test that approves with both keys passes on both. Two rules tell them apart:

- `full-spending-permission`: your two keys are enough. Nobody can refuse a payment.
- `exclusive-spending-permission`: your two keys are required. Nobody can pay without them.

| Contract | Pays when | `full-spending-permission` | `exclusive-spending-permission` |
| --- | --- | --- | --- |
| `TwoKeyPolicy` | `phone && laptop` | PASS | PASS |
| `TwoKeyOrAdminPolicy` | `(phone && laptop) \|\| admin` | PASS | FAIL: the admin can pay alone |

Each cell is one command. It fetches the rule and a proof for the exact bytes in the file from IPFS and checks the proof on your machine.

```sh
ethotype check johba37.eth/full-spending-permission      --runtime demo/runtime/TwoKeyPolicy.hex          # PASS
ethotype check johba37.eth/exclusive-spending-permission --runtime demo/runtime/TwoKeyPolicy.hex          # PASS
ethotype check johba37.eth/full-spending-permission      --runtime demo/runtime/TwoKeyOrAdminPolicy.hex   # PASS
ethotype check johba37.eth/exclusive-spending-permission --runtime demo/runtime/TwoKeyOrAdminPolicy.hex   # FAIL
```

A rule reads like a Foundry invariant, but it is proved for every input and checked against the deployed bytecode, without the source.

## More rules

```sh
# Can the owner switch the implementation within 48 hours, even if the vendor disappears?
ethotype check johba37.eth/right-to-exit --runtime demo/runtime/ImmediateExit.hex         # PASS
ethotype check johba37.eth/right-to-exit --runtime demo/runtime/VendorApprovedExit.hex    # FAIL: the vendor must approve first
ethotype check johba37.eth/right-to-exit --runtime demo/runtime/DelayedExit.hex           # UNKNOWN: nobody has published a proof

# Does a deployed Safe 1.4.1 proxy on mainnet point to the implementation you expect?
ethotype check johba37.eth/safe-implementation 0xYOUR_SAFE \
  --input implementation=0x41675C099F32341bf84BFc5382aF534df5C7461a
```

## Write your own rule

```sh
mkdir my-rule && cd my-rule
ethotype init                      # writes ethotype.toml and SizeLimit.lean
ethotype build
echo 0x00 > runtime.hex
ethotype prove size-limit runtime.hex --init Proof.lean
ethotype prove size-limit runtime.hex --lean Proof.lean
ethotype check size-limit --runtime runtime.hex --proof runtime.pcc     # PASS
```

The tool is [Ethotype](https://github.com/winterlock-eth/ethotype). Its documentation covers proving a real contract and publishing rules and proofs under your own name. A larger proof takes [one account from deployment to its first signed payment](https://github.com/winterlock-eth/ethotype/tree/main/experiments/evm-lift), with `ecrecover`, nonces and gas.

![Three layers of the proposed workflow. Wallet vendors choose a security property, developers prove it for their bytecode, and wallets check the certificate using the Lean EVM model, deployed code and policy settings.](docs/proof-carrying-contracts.png)

## License

[GNU AGPL](LICENSE), version 3 or later. Files with their own SPDX notice, such as the Solidity contracts, keep that license.
