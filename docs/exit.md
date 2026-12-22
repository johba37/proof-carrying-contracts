# Right to exit

[More examples](examples.md)

**If my wallet vendor disappears tomorrow, can I keep my address and switch the code that controls it?**

Imagine importing your key into a new wallet. You can sign, but the code controlling your account requires the old vendor to approve any change. You have the key and you're still stuck.

Here, **exit** means replacing the account's implementation, for example by switching back to a default implementation, without the old vendor's help. The address stays the same. You can leave your assets in place.

A protocol escape hatch would let you leave **after** getting stuck. This experiment asks what an independent signer can check **before** you delegate. Can it require a proof that the proposed code always leaves you a way out?

All three [Solidity controllers](../demo/src/Exit.sol) can demonstrate a successful switch during onboarding. Only two let the owner switch alone.

| How I switch | I accept up to 48 hours | I require zero wait |
| --- | :---: | :---: |
| **ImmediateExit** · I choose a replacement and switch in one call. | **PASS** | **PASS** |
| **DelayedExit** · I request a switch, wait 48 hours and confirm. | **PASS** | **FAIL** |
| **VendorVeto** · The vendor must approve my choice first. | **FAIL** | **FAIL** |

**VendorVeto** can pass a live demo if the vendor cooperates once. Lean proves that if there is no outstanding approval and the vendor stays silent, **no number of retries** can change the selected implementation.

## Who enforces the rule?

The wallet community can publish the rule in Lean. Each account developer supplies a proof for their own bytecode. A signer that adopts the rule can refuse to authorize a delegation if the proof fails or is missing.

```mermaid
flowchart TD
    R["Wallet community publishes the exit rule"] --> D["Developer proves it for their bytecode"]
    R --> S["Independent signer checks the rule, proof and proposed code"]
    D --> S
    S -->|PASS| A["Offer the delegation for approval"]
    S -->|FAIL or UNKNOWN| B["Decline under this policy"]
```

This requires a trusted signer that controls approval independently of the proposed wallet. A vendor that controls the only signer could skip the check.

## Try it

With [Lean, Kubo and Foundry](ipfs.md#run-the-whole-exchange-locally), run the same contracts against two rules on a private network.

```sh
./tools/examples ipfs --hours 48
./tools/examples ipfs --hours 0
```

The demo builds a [Lean predicate](../examples/wallet-rules/RightToExit.lean) for each deadline. Each developer supplies a proof or a refutation. The wallet checks the selected property CID against the deployed bytes. To try your own implementation, follow the [StrictExit example](../examples/strict-exit/).

## What the developer proves

The [shared Lean property](../portable/ExitModel.lean#L100-L129) asks whether, from **every valid starting state**, the owner can select **any different nonzero implementation address** and keep ownership. One owner call must suffice, or a second call must work once the allowed wait has elapsed, even if other people make arbitrary calls in between.

- [Immediate and delayed proofs](../demo/Exit.lean#L82-L122) cover existing requests too. The owner can replace an old request and start a fresh timer.
- [Vendor veto proof](../demo/Exit.lean#L125-L140) covers every finite sequence of calls without the vendor.
- [The checker](../portable/Verify.lean) binds each verdict to the exact runtime and the user's waiting period.

### What counts as a switch in this demo?

Lean executes the compiled instructions in a [small EVM model](../portable/ExitModel.lean#L25-L89). A switch succeeds when storage slot 1 points to the chosen implementation. The [Foundry test](../demo/test/Exit.t.sol) shows the same controller address selecting a different payment policy after a switch. The wait measures contract delay and assumes advancing chain time, enough gas and transaction inclusion.

For a real account, a signer would also need to verify that this pointer actually controls execution, that no other path can rewrite the controller's state, and that the user can call as the recorded owner. For example, these constructors record the deployer as owner. If a factory deployed the controller, the signer would have to check who controls the factory.
