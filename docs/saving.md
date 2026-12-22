# Keep a property for offline inspection

Use `pcc fetch` to take a copy of one rule with you. To remember just its name and CID in a working directory, use [`pcc add`](../CATALOGS.md#use-a-short-name).

With a running IPFS node and access to Winterlock's catalog, run these commands in a directory you can write to.

```sh
pcc list winterlock.app
pcc fetch winterlock.app/right-to-exit
cd right-to-exit
cat statement.txt
```

To choose a different directory, use `pcc fetch winterlock.app/right-to-exit --out review`. The destination must be new, and its parent must exist. The short name stays `right-to-exit` even if you rename the directory.

## Find saved copies and catalogs

Run `pcc list` outside a project, or `pcc list --all` anywhere. The overview includes a command to reopen each fetched directory. If you move a directory or have a copy from an earlier release, run `pcc list` inside it once to remember its location. Missing copies disappear from the overview. PCC only looks at recorded paths.

Winterlock comes with the CLI. After a successful DNS or ENS catalog lookup, PCC remembers the latest list of names and CIDs it saw for that domain. Use `pcc list DOMAIN` to refresh it. The offline overview is for discovery. A full reference such as `winterlock.app/right-to-exit` still resolves online and checks never fall back to a cached selection. Use `pcc add` to pin a choice or `pcc fetch` to keep the rule itself.

For scripts, `pcc list --all --json` returns `catalogs` and `fetched`. A single catalog or project listing with `--json` returns its name-to-CID map.

PCC stores catalog snapshots and absolute directory paths in `$XDG_CACHE_HOME/pcc/library`, normally `~/.cache/pcc/library`. Clearing that directory leaves fetched files and project choices in place. `PCC_NO_CACHE=1` skips the browsing history and the Lean module cache.

## Reopen the copy

Move the whole directory to a machine with the same reviewed PCC installation and its pinned Lean toolchain already installed. Inside the copy, these commands work without DNS, IPFS or an Ethereum node.

```sh
pcc list
pcc id right-to-exit
pcc show right-to-exit
```

Use the short name here. The full name `winterlock.app/right-to-exit` asks the domain for its current choice. Compare the ID with the property CID you recorded during review. Someone who replaces an entire directory can replace its recorded ID too.

## What's in the directory?

| File | Purpose |
| --- | --- |
| `pcc.toml` | Identifies this as a saved copy and records one local name and a fixed property CID. |
| `statement.txt` | Readable rendering saved at download time. Use `pcc show` to regenerate the expression from the checked data. |
| `property.cbor` | The exact property block linking the predicate to the reviewed model. |
| `predicate.expr` | The portable Lean expression table, including input declarations. |
| `definitions.ndjson` | The model's exported declarations in decompressed form. |

PCC checks that the expression and model produce the recorded CID, compares the descriptor byte for byte and validates the export against the reviewed model's digest. The checker uses its installed model. It never runs code from the saved directory or trusts the text preview as evidence.

The copy contains the rule. Checking a specific contract also requires its bytecode and proof data, plus access to any required chain observations. See the [right-to-exit walkthrough](../EXIT.md) for what the rule covers and the [offline quickstart](../examples/quickstart/) for an example with supplied proofs.

## Export a single file

For scripts, select a format explicitly and redirect the output to a new file. These examples use the local copy above. The shell can overwrite an existing file when you use `>`.

```sh
pcc fetch --raw right-to-exit > ../exit.cbor
pcc fetch --predicate right-to-exit > ../exit.expr
pcc fetch --definitions right-to-exit > ../exit.ndjson
```

The 99-byte `exit.cbor` descriptor contains two links. Keep the whole directory to reopen the property offline.
