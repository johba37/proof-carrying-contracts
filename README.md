# Proof-carrying contracts

The wallet sets a rule in Lean. The developer supplies a proof. The wallet checks it against the bytecode.

```sh
git clone https://github.com/johba37/proof-carrying-contracts.git
cd proof-carrying-contracts
```

The Lean demos below run locally with [Elan](https://lean-lang.org/install/) or Lean 4.36.0.

[Check a deployed contract using only a property CID and its address](IPFS.md) with Kubo and Foundry. Try a [new developer's implementation](examples/strict-exit/) with the same wallet.

```sh
./pcc demo ipfs       # Three bundled exit controllers
./pcc demo external   # StrictExit supplies its own Lean proof
```

## Right to exit

**If the vendor disappears, can I switch implementations and keep my address?**

```sh
./pcc exit 48   # Allow a 48-hour wait
./pcc exit 0    # Require an immediate switch
```

```mermaid
flowchart LR
    A["Owner requests a switch"] -->|ImmediateExit| B["Switch now"]
    A -->|DelayedExit| C["Wait 48 hours, then confirm"]
    A -->|VendorVeto| D["Stuck without vendor approval"]
```

[Exit rule in Lean](portable/ExitModel.lean#L100-L129) · [Solidity](demo/src/Exit.sol) · [How the proof works](EXIT.md)

## Account spoofing on restore

**Both accounts list my keys. Can someone else spend without me?**

An attacker registers your public keys on a second account and waits for you to deposit. Check whether `canWithdraw` requires your phone and laptop.

```sh
./pcc verify require-both-keys demo/runtime/PhoneFirst.hex
./pcc verify require-both-keys demo/runtime/Backdoor.hex
```

```mermaid
flowchart LR
    K["Keystore lists your keys"] -->|PhoneFirst| A["Phone + laptop"]
    K -->|Backdoor| B["(Phone + laptop) OR admin"]
    A --> P["PASS"]
    B --> F["FAIL · Admin alone"]
```

[Wallet theorem](demo/Demo.lean#L104-L116) · [Solidity](demo/src/Policies.sol) · [How the check works](PAYMENTS.md)

## Same rule, new implementation

```sh
# Developer creates a certificate
./pcc prove require-both-keys demo/runtime/LaptopFirst.hex LaptopFirst.pcc

# Wallet checks it against its own copy of the code
./pcc verify require-both-keys demo/runtime/LaptopFirst.hex LaptopFirst.pcc
```

[Run the tests](demo/test/) with `./pcc test` and [Foundry](https://getfoundry.sh/) · [Vault proof](VAULT.md)

---

**What if we could standardize behavior without standardizing implementations?**

Wallets publish security properties. Developers prove compliance. Anyone can verify it.

No implementation registry. No certification authority.

![In the proposed workflow, wallet vendors select properties suggested by the Ethereum Foundation. Developers supply Lean proofs that wallets check against the policy and deployed bytecode using a shared EVM model.](docs/proof-carrying-contracts.png)
