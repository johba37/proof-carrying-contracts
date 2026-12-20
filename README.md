# Proof-carrying contracts

**You restore two keys. Your wallet finds an account that recognizes both. Can an admin still withdraw without you?**

Compare two [Solidity policies](demo/src/Policies.sol) with the same interface. Both let you withdraw when your two keys approve.

```solidity
// Hybrid
return primary && second;

// Backdoor
return (primary && second) || admin;
```

Try `canWithdraw(false, false, true)`. The first says **no**. The second says **yes**. A wallet that only tries your own keys misses the difference.

The idea is to let the **wallet choose the rule** and have the **developer prove how the compiled code behaves**. The wallet can then check whether the two agree.

## Try it

With [Elan](https://lean-lang.org/install/) or Lean 4.36.0 installed, run this from the repository root. Elan downloads the pinned toolchain on first use. No chain, keys or package build required.

```sh
./pcc demo
```

```text
canWithdraw(primary, second, admin)
PASS     Simple  [required: primary]  All 8 decisions match.
PASS     Hybrid  [required: primary + second]  All 8 decisions match.
FAIL     Backdoor  [required: primary + second]
         canWithdraw(false, false, true) returned true, expected false
```

**Change the wallet rule.** Keep the exact same contract. A single-key wallet accepts Simple. A wallet requiring both keys rejects it because the primary key can act alone.

```sh
./pcc verify primary demo/runtime/Simple.hex
./pcc verify both demo/runtime/Simple.hex
```

`verify` returns 0 for agreement, 1 for a counterexample and 2 for unknown bytecode. The demo bundles three proofs. Change a byte in a **copy** of a runtime and verify that copy. The wallet reports `UNKNOWN`.

## What did we prove?

The three booleans stand for approval results for one payment. In this example, “hybrid” means two independent approvals. Lean checks the [compiled runtimes](demo/runtime) on every combination in a small interpreter. The [wallet theorem](demo/Demo.lean#L163) says the check passes exactly when the contract gives the wallet's expected answer on all eight inputs. Even a contract that always says no would fail.

Each CLI run rechecks the bundled proofs. The wallet check itself only compares the bytes and the eight answers.

The backdoor has a valid proof of its behavior. **That proof is what lets the wallet reject it.**

This example isolates the decision. Anyone can supply the booleans. It does not verify signatures, transfer funds or prove that every withdrawal goes through this function. The interpreter covers these calls and has no proof of equivalence to the full EVM.

## Check the Solidity independently

With Foundry, run `(cd demo && forge test)`. The [tests](demo/test/Policies.t.sol) compile Solidity 0.8.33, check the deployed bytes against the files Lean read, and run all 24 calls on an EVM.

For a proof about **actual balance changes**, see the separate [30-byte vault and offline replay](VAULT.md). That example uses EVMLean and quantifies over callers and balances. Never fund these examples.
