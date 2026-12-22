# Proof-carrying contracts

**A certificate of behaviour lets a wallet check a contract implementation it has never seen before.**

The wallet vendor defines a rule. The contract developer supplies a mathematical proof that their bytecode satisfies it. PCC verifies the proof locally with Lean. The wallet can enforce one rule across many implementations without maintaining an allowlist.

## Wallet vendors

An account found during recovery can list both of the user's keys and still let an administrator spend alone. A wallet can require proof that every payment needs **both approvals**. It can also require a **right to exit** so the owner can switch implementations within 48 hours without the vendor's help.

Choose a published rule and share its exact identifier with developers.

```sh
pcc list winterlock.app
property=$(pcc id winterlock.app/right-to-exit)
pcc show "$property"
echo "$property"
```

Check the certificate against the account at `$address`. PCC reads the deployed bytecode and any required state at the same block.

```sh
pcc check "$property" "$address" --proof "$certificate" --json
```

| Verdict | Meaning | Exit code |
|---|---|---|
| PASS | The rule holds. | 0 |
| FAIL | The rule is refuted. | 1 |
| UNKNOWN | The evidence is insufficient. | 2 |

## Contract developers

Prove the rule once for the runtime bytecode in `runtime.hex`. Every wallet that adopts the rule can verify the same certificate.

```sh
pcc prove "$property" runtime.hex --init Proof.lean
```

Complete the proof in `Proof.lean`. Publish the certificate and return its identifier to the wallet.

```sh
certificate=$(pcc publish proof "$property" runtime.hex --lean Proof.lean)
echo "$certificate"
```

![Three layers of the proposed workflow. Wallet vendors choose a security property, developers prove it for their bytecode, and wallets check the certificate using the Lean EVM model, deployed code and policy settings.](docs/proof-carrying-contracts.png)

[Install the CLI](docs/install.md) · [Define a rule](docs/authoring.md) · [Documentation](docs/)
