# Proof-carrying contracts

**If my wallet vendor disappears tomorrow, can I keep my address and switch the code that controls it?**

Imagine importing your key into a new wallet. You can sign, but the code controlling your account requires the old vendor to approve any change. You have the key and you're still stuck.

## Right to exit

Here, **exit** means replacing the account's implementation, for example by switching back to a default implementation, without the old vendor's help. The address stays the same. You can leave your assets in place.

A protocol escape hatch would let you leave **after** getting stuck. This experiment asks what an independent signer can check **before** you delegate. Can it require a proof that the proposed code always leaves you a way out?

All three [Solidity controllers](demo/src/Exit.sol) can demonstrate a successful switch during onboarding. Only two let the owner switch alone.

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

With [Elan](https://lean-lang.org/install/) or Lean 4.36.0, run the same code against two policies.

```sh
git clone https://github.com/johba37/proof-carrying-contracts.git
cd proof-carrying-contracts
./pcc exit 48
./pcc exit 0
```

To check a single runtime, give the checker an independent copy of the bytes. This example uses [Foundry](https://getfoundry.sh/) to rebuild them.

```sh
./pcc build DelayedExit > delayed.hex
./pcc exit 48 delayed.hex
./pcc test
```

The exit demo bundles proofs for three exact runtimes. For a single file, the CLI returns **PASS** (0) for a proof, **FAIL** (1) for a proven violation and **UNKNOWN** (2) for unrecognized bytes. The test suite also compares each deployed runtime with the bytes Lean checked.

## What the developer proves

The [shared Lean property](demo/Exit.lean#L171-L181) asks whether, from **every valid starting state**, the owner can select **any different nonzero implementation address** and keep ownership. One owner call must suffice, or a second call must work once the allowed wait has elapsed, even if other people make arbitrary calls in between.

- [Immediate and delayed proofs](demo/Exit.lean#L197-L237) cover existing requests too. The owner can replace an old request and start a fresh timer.
- [Vendor veto proof](demo/Exit.lean#L239-L255) covers every finite sequence of calls without the vendor.
- [The checker](demo/Exit.lean#L321-L337) binds each verdict to the exact runtime and the user's waiting period.

### What counts as a switch in this demo?

Lean executes the compiled instructions in a [small EVM model](demo/Exit.lean#L25-L89). A switch succeeds when storage slot 1 points to the chosen implementation. The [Foundry test](demo/test/Exit.t.sol) shows the same controller address selecting a different payment policy after a switch. The wait measures contract delay and assumes advancing chain time, enough gas and transaction inclusion.

For a real account, a signer would also need to verify that this pointer actually controls execution, that no other path can rewrite the controller's state, and that the user can call as the recorded owner. For example, these constructors record the deployer as owner. If a factory deployed the controller, the signer would have to check who controls the factory.

## Another rule, same CLI

[Can an admin bypass a two-key payment rule?](PAYMENTS.md) Run `./pcc demo` to see an unfamiliar implementation go from **UNKNOWN** to **PASS** when its developer supplies a certificate. This example includes the commands to create and verify a separate certificate.

[Balance changes and the vault proof](VAULT.md)
