# Proof-carrying contracts

**Can my wallet recognize an account implementation that shipped after the wallet did?**

Imagine you restore two keys. Your wallet discovers an account built by a developer it has never heard of. Before showing it as yours, the wallet needs to decide whether **this implementation, with this configuration, meets the wallet's rules for recovery**.

One way to decide is to keep an allowlist of reviewed implementations. Here the wallet defines its allowlist **by behavior**. A developer can show that new code qualifies without asking the wallet vendor to add its address or code hash.

## See the wallet decide

This demo checks one condition for a two-key account. Both keys must approve the same payment. An administrator must have no way to substitute for either key.

Run from the repository root with [Elan](https://lean-lang.org/install/) or Lean 4.36.0 installed. Elan downloads the pinned version on first use.

```sh
./pcc demo
```

| What the wallet sees | Decision | Why |
| --- | --- | --- |
| [Hybrid](demo/src/Policies.sol) | **PASS** | Its bundled certificate checks out. |
| [Twin](demo/src/Twin.sol), a new implementation | **UNKNOWN** | The wallet has no evidence for these bytes yet. |
| The same Twin, now with the developer's certificate | **PASS** | Different bytecode, same two-key behavior. |
| [Backdoor](demo/src/Policies.sol) | **FAIL** | The admin can approve a payment without either key. |

**Only the evidence changed between the two Twin rows.** The wallet kept its rule and the account kept its code.

A real recovery wallet would also need authenticated chain data to establish which code is active, who holds the keys and who can upgrade the account. These examples have no mutable configuration. A pass establishes one condition for recovery. It cannot establish account ownership by itself.

## What security property does the wallet choose?

The wallet publishes [a rule named `both`](demo/Demo.lean#L12). The developer can inspect all eight cases with `./pcc property both`. For every combination of three approval results for one payment, the contract must give exactly this answer.

```solidity
canWithdraw(primary, second, admin) == (primary && second)
```

This checks both directions. An admin override fails because it lets someone else act. A frozen account fails because it refuses the user's valid approvals. The [wallet theorem](demo/Demo.lean#L132) proves that the same comparison works for any implementation whose certificate checks out.

## What does the account developer do?

Suppose you wrote [Twin](demo/src/Twin.sol). You check the second approval first, so your compiled code differs from Hybrid's. To qualify, build the runtime and produce evidence for the wallet's published rule. The build command uses [Foundry](https://getfoundry.sh/) and the [pinned Solidity settings](demo/foundry.toml). Without Foundry, skip the build and use `demo/runtime/Twin.hex` in place of `Twin.hex`.

```sh
./pcc build Twin > Twin.hex
./pcc prove both Twin.hex Twin.pcc
```

Give the wallet `Twin.pcc`. It contains a format identifier, the exact runtime bytes and eight answers. For a new policy, put its Solidity file in `demo/src/` and substitute its contract name for `Twin`. The CLI generates the evidence automatically for policies the small interpreter supports. If you try `./pcc prove both demo/runtime/Backdoor.hex Backdoor.pcc`, it prints the admin-only counterexample and writes no certificate.

## How does the wallet check the developer's work?

The wallet supplies its own rule and its own copy of the runtime. Here the checked-in fixture stands in for bytes obtained independently from the chain.

```sh
./pcc verify both demo/runtime/Twin.hex Twin.pcc
```

Try changing `both` to `primary`. The same evidence now produces a counterexample. A primary-only wallet expects the primary approval to suffice, and Twin refuses it.

## How far does this go?

The [Lean checker](demo/Demo.lean#L159) compares the bytes and replays all eight calls before using the answers. The `.pcc` file carries the table needed to reconstruct the proof. The wallet never executes developer-supplied Lean code. In this small example, replay costs about as much as generating the evidence.

`verify` returns **0** for agreement, **1** for a proven mismatch and **2** for missing, invalid or unsupported evidence. Run `./pcc test` to check the [Lean proofs](demo/Examples.lean) and independently [test the deployed bytes and all 32 calls](demo/test/Policies.t.sol) in Foundry.

The model covers canonical, zero-value calls to one pure function, up to 512 bytes of code and 128 steps. It assumes the approval results. It does not check signatures, follow every possible withdrawal path or prove that the interpreter matches the full EVM.

For a full account, the developer would also have to prove that every way to move funds or change authority obeys the policy. For a proxy, that includes the upgrade path. The proof would have to say which live values the wallet must check before it applies.

For a separate proof about actual balance changes, see the [30-byte vault](VAULT.md). Never fund these examples.
