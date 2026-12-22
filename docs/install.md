# Install PCC

On Linux, install Python 3.11+ and [Elan](https://lean-lang.org/install/). From this checkout run

```sh
./install
export PATH="$HOME/.local/bin:$PATH"
pcc --version
```

Keep the checkout in place. The installed command uses its pinned Lean toolchain. For the offline reference, run `man pcc`. For a local proof from an empty directory, run `pcc help tutorial`.

## Online checks

PCC reads public catalogs, properties and certificates through HTTPS gateways by default. You can inspect a rule, save it, prove it locally and verify a certificate without installing IPFS. PCC checks each block against its content identifier before use.

Install BIND’s `delv` for DNS names such as `winterlock.app`. If your local resolver strips DNSSEC data, choose a DNSSEC-capable resolver, for example `export PCC_DNS_SERVER=1.1.1.1`. You can also use a [fixed catalog](catalogs.md#winterlock-snapshot).

Set `ETH_RPC_URL` to your trusted Ethereum RPC endpoint to check a deployed address. To check code from your build, supply `--runtime runtime.hex` for rules that need no chain state.

## Publishing and private networks

`pcc publish` and `pcc init --index` require [Kubo](https://docs.ipfs.tech/install/command-line/). Use an existing node or run `ipfs init` once and start `ipfs daemon`. To read through Kubo as well, set `IPFS_PATH` to its repository, for example `export IPFS_PATH="$HOME/.ipfs"`. Set this before using private content. PCC then makes no public gateway requests.

[Gateway settings](ipfs.md#reading-through-https) · [Proof indexes and mirrors](ipfs.md#proof-indexes) · [Local proofs](local-proofs.md) · [Examples](examples.md)
