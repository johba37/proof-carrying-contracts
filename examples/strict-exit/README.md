# StrictExit

[StrictExit](src/StrictExit.sol) lets the owner change the implementation immediately. Send exactly 20 bytes containing a nonzero address. An empty call reads the current address. A 32-byte ABI word or a valid address with trailing bytes reverts.

## Build and prove locally

From the repository root, use Foundry with Solidity 0.8.33 installed, Python 3 and the repository's pinned Lean 4.36.0 toolchain.

```sh
cd examples/strict-exit
forge test --offline
forge inspect --offline StrictExit deployedBytecode > runtime.hex
../../portable/export 48 runtime.hex Proof.lean strict.pcc
../../portable/pcc verify 48 runtime.hex strict.pcc
```

The [exporter](../../portable/export) generates a temporary `Target.lean` from the 51-byte runtime and the 48-hour budget. It compiles [Proof.lean](Proof.lean) and rechecks the resulting proof before writing `strict.pcc`. Both commands should print `PASS`. Compile only trusted local Lean source.

The proof reduces the instructions for arbitrary calls and starting states. It shows the owner can switch in one call, outsiders cannot change storage, and the timestamp invariant holds. The wallet verifies the same [exit policy](../../portable/ExitModel.lean#L100-L129) used by other implementations. The [tests](test/StrictExit.t.sol) also check the getter and input lengths. This controller only stores a pointer. It does not forward transactions.

## Publish and discover

From the repository root run `./pcc demo external` for the [private IPFS workflow](../../IPFS.md). The wallet checks the same address twice. It reports `UNKNOWN` before the developer publishes a proof and `PASS` after discovering and verifying it.
