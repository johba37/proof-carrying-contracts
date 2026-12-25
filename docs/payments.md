# Who can approve a payment?

[Proof-carrying contracts](../README.md)

**Can a wallet accept a new account implementation without a software update?**

Imagine your account uses two keys, one on your phone and one on your laptop. When you restore it, your wallet finds unfamiliar code. How can it tell whether that code requires both keys to approve every payment?

The wallet defines its **allowlist by behavior**. It publishes a security property. Any account developer can supply a certificate showing how their code behaves. The wallet checks the certificate against the deployed code. If permissions can change, the wallet also needs the current configuration.

```mermaid
sequenceDiagram
    participant D as Account developer
    participant W as Wallet
    participant E as Ethereum
    W->>D: Publish the two-key rule
    Note over D: Build code and certificate
    D->>W: Supply the certificate
    W->>E: Request code at the account address
    E-->>W: Deployed bytecode
    Note over W: Match the bytecode and check the rule
```

## Try the demo

Run `./demo/run payments` with [Elan](https://lean-lang.org/install/) or Lean 4.36.0. The demo uses local bytecode to check one function, `canWithdraw`. Its three inputs say whether the phone, laptop and admin each approved the same payment.

| Solidity implementation | Wallet decision |
| --- | --- |
| [TwoKeyPolicy](../demo/src/Policies.sol) checks `phone && laptop` | **PASS** with its bundled certificate |
| [ReorderedTwoKeyPolicy](../demo/src/ReorderedTwoKeyPolicy.sol) checks `laptop && phone` | **UNKNOWN** until the developer supplies a certificate |
| The same ReorderedTwoKeyPolicy code with its certificate | **PASS** under the same wallet rule |
| [TwoKeyOrAdminPolicy](../demo/src/Policies.sol) checks `(phone && laptop) \|\| admin` | **FAIL** because an admin can act alone |

The first two implementations check the approvals in a different order. They compile to different bytecode and give the same answers. You can sign in either order.

## The wallet defines the security property

`require-both-keys` means **allow a payment exactly when the phone and laptop keys both approve it**. An admin can neither substitute for a missing approval nor veto a valid payment.

```sh
./demo/run property require-both-keys
```

This prints the expected answer for all eight combinations of phone, laptop and admin approval. The [wallet theorem](../demo/Demo.lean#L104) shows why the same check works for any certified implementation.

## The account developer supplies a certificate

Suppose you wrote `ReorderedTwoKeyPolicy`. Build it with [Foundry](https://getfoundry.sh/) and generate the certificate with the same script.

```sh
./demo/run build ReorderedTwoKeyPolicy > ReorderedTwoKeyPolicy.hex
./demo/run prove require-both-keys ReorderedTwoKeyPolicy.hex ReorderedTwoKeyPolicy.pcc
```

Share `ReorderedTwoKeyPolicy.pcc`. It contains the format identifier, runtime bytecode and eight answers. To try your own implementation, put the Solidity file in `demo/src/` and use its contract name in the build command.

## The wallet checks the certificate

The wallet brings its own copy of the deployed code. The [Lean checker](../demo/Demo.lean#L131) matches the bytes, replays all eight calls and compares the results with the wallet's rule.

```sh
./demo/run verify require-both-keys demo/runtime/ReorderedTwoKeyPolicy.hex ReorderedTwoKeyPolicy.pcc
```

Try the same command with `require-phone`. The wallet now expects the phone alone to suffice. ReorderedTwoKeyPolicy refuses that payment, so the checker shows the exact input where they disagree.

[Lean proofs](../demo/Examples.lean) · [Foundry tests](../demo/test/Policies.t.sol) · [Separate proof about balance changes](https://github.com/johba37/proof-carrying-contracts/blob/35af92bce5e5a226d4bce829ecc0ef620926923a/experiments/vault/README.md)
