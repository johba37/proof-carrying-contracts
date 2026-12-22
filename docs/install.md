# Install PCC

On Linux, install Python 3.11+ and [Elan](https://lean-lang.org/install/). From this checkout run

```sh
./install
export PATH="$HOME/.local/bin:$PATH"
pcc --version
```

Keep the checkout in place. The installed command uses its pinned Lean toolchain. For the offline reference, run `man pcc`. For a local proof from an empty directory, run `pcc help tutorial`.

## Online checks

Use a running [Kubo](https://docs.ipfs.tech/install/command-line/) daemon for public properties and proofs. If you have an existing node, use its regular configuration. For a new node run `ipfs init` once and start `ipfs daemon`. Set `IPFS_PATH` if you use a nondefault repository.

Install BIND’s `delv` for DNS names such as `winterlock.app`. If your local resolver strips DNSSEC data, set `PCC_DNS_SERVER` to a validating recursive resolver. You can also use a [fixed catalog](../CATALOGS.md#winterlock-snapshot).

Set `ETH_RPC_URL` to your trusted Ethereum RPC endpoint to check a deployed address. To check code from your build, supply `--runtime runtime.hex` for rules that need no chain state.

[Proof indexes and mirrors](../IPFS.md#proof-indexes) · [Local proofs](local-proofs.md) · [Examples](examples.md)
