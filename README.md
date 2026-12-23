# Proof-carrying contracts

**A contract can ship with a proof about its deployed bytecode. A wallet can check that proof itself, even for code it has never seen before.**

Suppose you restore a wallet and it finds a smart account that lists both of your keys. The code behind it may still let an administrator spend alone, or need the old vendor's approval before you can switch implementations.

One answer is an allowlist: someone reviews each implementation, and the wallet accepts only those. A proof-carrying contract works differently. The wallet chooses the property it needs. The developer supplies a mathematical proof that this exact bytecode has it.

![Three layers of the proposed workflow. Wallet vendors choose a security property, developers prove it for their bytecode, and wallets check the certificate using the Lean EVM model, deployed code and policy settings.](docs/proof-carrying-contracts.png)

1. **The wallet chooses a property.** It is a precise statement in [Lean](https://lean-lang.org/), a language for writing and checking proofs. For example, "a payment is allowed exactly when the phone and laptop keys both approve it."
2. **The developer proves it.** The proof is about the runtime bytecode, not the source code. It is separate data, so the contract does not change. Every wallet that asks for the same property can use the same proof.
3. **The wallet checks it.** It reads the deployed bytecode from its Ethereum node and checks the proof locally with Lean. A proof for different bytes or a different property is not accepted.

The wallet needs no allowlist and does not have to trust the developer. Anyone with the property, the bytecode and the proof can repeat the check.

| Result | Meaning |
| --- | --- |
| PASS | A valid proof shows that the bytecode has the property. |
| FAIL | A valid proof shows that it does not. |
| UNKNOWN | Neither was established, for example because the proof is missing or invalid. This never counts as approval. |

## What a PASS does not cover

- **Anything outside the property.** If the property leaves something out, so does the proof.
- **The whole EVM.** Proofs are about a model of the EVM written in Lean. The models in `demo/` are small and leave out gas and transaction inclusion.
- **Keys and changing state.** The proof does not say who holds a key. If the answer depends on storage, the wallet must read that too, and the result holds only for the block it read.
- **The checker's own setup.** The wallet still trusts its Lean installation, proof checker, EVM model and Ethereum node. The check must also run somewhere the account's vendor does not control.

## Examples

- [Who can approve a payment?](docs/payments.md) Two contracts with different bytecode pass the same two-key rule. A third fails because an admin can act alone.
- [Right to exit.](docs/exit.md) Can you switch implementations within 48 hours if your wallet vendor disappears?
- [Who can empty a 30-byte vault?](experiments/vault/README.md) A separate proof about balances.

The contracts are toys built for these examples. With Lean 4.36.0, `./demo/run payments` checks the payment rule. With [Foundry](https://getfoundry.sh/) as well, `./demo/run test` checks the payment and exit proofs and runs the Solidity tests.

## The tool

[Ethotype](https://github.com/winterlock-eth/ethotype) is the command-line tool for publishing proofs and checking deployed contracts. It started here and now has its own repository.

## License

[GNU AGPL](LICENSE), version 3 or later. Files with their own SPDX notice, such as the Solidity contracts, keep that license.
