import Demo
import Lean.Elab.BuiltinTerm

/- Independent kernel reductions for the Solidity fixtures. Run ./pcc test. -/
namespace Demo.Examples

-- Embed the exact byte length and integer as literals for kernel reduction.
open Lean Elab Term in
elab "runtime% " path:str : term => do
  let lit ← elabTerm (← `(include_str $path)) (some (mkConst ``String))
  let .lit (.strVal hex) := lit | throwError "expected hex text"
  let c := parse hex
  if c.size == 0 then throwError "invalid or empty bytecode"
  return mkApp2 (mkConst ``Code.mk) (mkNatLit c.size) (mkNatLit c.bytes)

def simple := runtime% "runtime/Simple.hex"
def hybrid := runtime% "runtime/Hybrid.hex"
def backdoor := runtime% "runtime/Backdoor.hex"

def twin := runtime% "runtime/Twin.hex"

set_option maxRecDepth 8192
set_option maxHeartbeats 4000000

theorem simpleMatches : Matches .primary simple := by
  intro p s a
  cases p <;> cases s <;> cases a <;> decide +kernel

theorem hybridMatches : Matches .both hybrid := by
  intro p s a
  cases p <;> cases s <;> cases a <;> decide +kernel

def withOverride : Decision := fun p s a => (p && s) || a

theorem backdoorBehavior : Implements backdoor withOverride := by
  intro p s a
  cases p <;> cases s <;> cases a <;> decide +kernel

theorem adminAlone : run backdoor false false true = some true :=
  backdoorBehavior false false true

theorem backdoorFails : ¬ Matches .both backdoor := by
  intro h
  have wrong := h false false true
  rw [adminAlone] at wrong
  contradiction

theorem twinMatches : Matches .both twin := by
  intro p s a
  cases p <;> cases s <;> cases a <;> decide +kernel

example : twin ≠ hybrid := by decide +kernel

-- Exercise the external path, including a forged table and a valid proof
-- for a different implementation of the very same rule.
def twinHex := include_str "runtime/Twin.hex"
def twinEvidence := (encode twinHex twin).getD ""
#guard (lookup twin).isNone
#guard (lookup simple).isSome
#guard (replay twin twinEvidence).isSome
#guard (replay hybrid twinEvidence).isNone
#guard (replay twin (twinEvidence.replace "00000011" "01000011")).isNone
#guard (replay twin (twinEvidence.replace formatId "other")).isNone
#guard (replay twin (twinEvidence ++ "extra")).isNone
#guard ((replay twin twinEvidence).map fun cert => mismatch cert .both) == some none
#guard ((replay twin twinEvidence).map fun cert => mismatch cert .primary) ==
  some (some (true, false, false))
#guard ((lookup backdoor).map fun cert => mismatch cert .both) ==
  some (some (false, false, true))

-- Jump into a PUSH operand, truncated PUSH, unsupported opcode, infinite loop.
#guard (run (parse "600456605b5f60805260206080f3") false false false).isNone
#guard (run (parse "63ab") false false false).isNone
#guard (run (parse "ff") false false false).isNone
#guard (run (parse "5b5f56") false false false).isNone

end Demo.Examples
