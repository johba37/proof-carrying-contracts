# Proof-carrying contracts

**A contract can ship with a proof about its deployed bytecode. A wallet can check that proof itself, even for code it has never seen before.**

1. **The wallet chooses a rule**, for example "nobody can pay without both of my keys". It is a precise statement in [Lean](https://lean-lang.org/).
2. **The developer proves it** for the exact runtime bytecode. The contract does not change.
3. **The wallet checks the proof** on its own machine. It needs no allowlist and does not have to trust the developer.

## Check two contracts

```sh
npm install -g ethotype
git clone https://github.com/johba37/proof-carrying-contracts && cd proof-carrying-contracts
```

[Two contracts](demo/src/Policies.sol) have the same Solidity interface, and a test that approves with both keys passes on both. A rule tells them apart:

```sh
# TwoKeyPolicy: return phone && laptop;
ethotype check wallet.winterlock.app/sole-spending-permission demo/runtime/TwoKeyPolicy.hex
# PASS

# TwoKeyOrAdminPolicy: return (phone && laptop) || admin;
ethotype check wallet.winterlock.app/sole-spending-permission demo/runtime/TwoKeyOrAdminPolicy.hex
# FAIL: the admin can pay alone
```

Each command fetches the rule and a proof for these exact bytes from IPFS and checks the proof on your machine. A rule reads like a Foundry invariant, but it is proved for every input and checked against the deployed bytecode, without the source.

## More rules

List the published rules, and read one before you rely on it:

```sh
ethotype list wallet.winterlock.app
ethotype list lending.winterlock.app
ethotype list dex.winterlock.app

ethotype show wallet.winterlock.app/sole-spending-permission
```

Does a DAI transfer move exactly the amount you ask for? This checks the live contract:

```sh
ethotype check lending.winterlock.app/exact-transfer 0x6B175474E89094C44Da98b954EedeAC495271d0F
# PASS
```

Can the owner alone switch the implementation within 48 hours, even if the vendor disappears?

```sh
ethotype check wallet.winterlock.app/sole-exit-permission-48h demo/runtime/ImmediateExit.hex
# PASS

ethotype check wallet.winterlock.app/sole-exit-permission-48h demo/runtime/VendorApprovedExit.hex
# FAIL: the vendor must approve first

ethotype check wallet.winterlock.app/sole-exit-permission-48h demo/runtime/DelayedExit.hex
# UNKNOWN: nobody has published a proof
```

## Write your own rule

```sh
mkdir my-rule && cd my-rule

ethotype init
# a starter rule: the bytecode is smaller than 512 bytes

ethotype prove size-limit ../demo/runtime/TwoKeyPolicy.hex
# writes a starter proof and checks it

ethotype check size-limit ../demo/runtime/TwoKeyPolicy.hex
# PASS
```

- The tool is [Ethotype](https://www.npmjs.com/package/ethotype). Its documentation covers proving a real contract and publishing rules and proofs under your own name or organization.
- A larger proof: [Can I withdraw from an address that has no code yet?](https://github.com/winterlock-eth/ethotype/tree/main/experiments/evm-lift)

![Three steps. The wallet chooses a rule. The developer proves it for the exact runtime bytecode. The wallet checks the proof against the deployed bytecode, on its own machine.](docs/proof-carrying-contracts.svg)

[GNU AGPL](LICENSE), version 3 or later. Files with their own SPDX notice, such as the Solidity contracts, keep that license.
