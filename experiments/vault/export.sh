#!/usr/bin/env bash
# Run only on the local, reviewed project. The upstream exporter loads compiled Lean modules.
set -euo pipefail
exporter=$(realpath "${1:?usage: export.sh PATH_TO_QED_EXPORT OUTPUT_DIR}")
mkdir -p "${2:?expected output directory}"
out=$(realpath "$2")
cd "$(dirname "$0")"
# Same extra constants as QED's COMPARATOR_PRIMITIVES at 3258ea0.
args=()
for name in propext Classical.choice Quot.sound Quot Quot.mk Quot.lift Quot.ind \
    Nat.add Nat.sub Nat.mul Nat.pow Nat.gcd Nat.div Nat.mod Nat.beq Nat.ble Nat.land \
    Nat.lor Nat.xor Nat.shiftLeft Nat.shiftRight String.ofList Char.ofNat List \
    eagerReduce Nat String String.mk Char optParam autoParam semiOutParam outParam; do
    args+=(--also "$name")
done
for module in Challenge Certificate; do
    lake env "$exporter" --describe-out "$out/$module.jsonl" "${args[@]}" "$module" > "$out/$module.ndjson"
    sha256sum "$out/$module.ndjson"
done
