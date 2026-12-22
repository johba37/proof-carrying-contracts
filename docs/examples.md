# More examples

[Back to the developer preview](../README.md)

From the checkout, run `./tools/examples --help` for the full list. Try the [offline quickstart](../examples/quickstart/) with `./tools/examples quickstart`. Run `./tools/examples test` to check the Lean and Solidity fixtures.

## Wallet checks

- [Recovery](../examples/recovery/) checks CREATE2 predictions and storage proofs against signed transfers on Anvil.
- [StrictExit](../examples/strict-exit/) supplies its own proof to an unchanged wallet.
- [Owner checks](../examples/owner-check/) reuse a proof when the owner changes in storage.
- [Composition](../examples/composition/) checks 100 proxies with the same pair of runtimes.
- [Shared proofs](../examples/graph/) reuse an intermediate result across two branches of a proof.
- [Lean Account](../examples/lean-account/) checks the proxy, expected bootloader, verifier and signer.
- [Right to exit](exit.md) compares three controllers against two deadlines.

## Earlier experiments

### Account spoofing on restore

An attacker registers your public keys on a second account and waits for you to deposit. Both accounts list your keys. Does `canWithdraw` require both your phone and laptop?

```mermaid
flowchart LR
    K["Keystore lists your keys"] -->|PhoneFirst| A["Phone + laptop"]
    K -->|Backdoor| B["Phone + laptop OR admin"]
    A --> P["PASS"]
    B --> F["FAIL · Admin alone"]
```

Run these from the checkout. The second verification returns exit code 1.

```sh
./tools/examples verify require-both-keys demo/runtime/PhoneFirst.hex
./tools/examples verify require-both-keys demo/runtime/Backdoor.hex
```

A different developer can supply evidence for the same payment rule.

```sh
./tools/examples prove require-both-keys demo/runtime/LaptopFirst.hex LaptopFirst.pcc
./tools/examples verify require-both-keys demo/runtime/LaptopFirst.hex LaptopFirst.pcc
```

[Wallet theorem](../demo/Demo.lean#L104-L116) · [Solidity](../demo/src/Policies.sol) · [Payment demo](payments.md) · [Vault proof](../experiments/vault/README.md)

![Wallet vendors choose properties, developers supply proofs, and wallets check the policy and deployed bytecode against a shared model.](proof-carrying-contracts.png)
