import Demo

/- Independent kernel reductions for the Solidity fixtures. Run ./demo/run test. -/
namespace Demo.Examples

def oneKeyPolicy := runtime% "runtime/OneKeyPolicy.hex"
def twoKeyPolicy := runtime% "runtime/TwoKeyPolicy.hex"
def twoKeyOrAdminPolicy := runtime% "runtime/TwoKeyOrAdminPolicy.hex"

def reorderedTwoKeyPolicy := runtime% "runtime/ReorderedTwoKeyPolicy.hex"

set_option maxRecDepth 8192
set_option maxHeartbeats 4000000

theorem oneKeyPolicyMatches : Matches .requirePhone oneKeyPolicy := by
  intro p s a
  cases p <;> cases s <;> cases a <;> decide +kernel

theorem twoKeyPolicyMatches : Matches .requireBothKeys twoKeyPolicy := by
  intro p s a
  cases p <;> cases s <;> cases a <;> decide +kernel

def withOverride : Decision := fun p s a => (p && s) || a

theorem twoKeyOrAdminPolicyBehavior : Implements twoKeyOrAdminPolicy withOverride := by
  intro p s a
  cases p <;> cases s <;> cases a <;> decide +kernel

theorem adminAlone : run twoKeyOrAdminPolicy false false true = some true :=
  twoKeyOrAdminPolicyBehavior false false true

theorem twoKeyOrAdminPolicyFails : ¬ Matches .requireBothKeys twoKeyOrAdminPolicy := by
  intro h
  have wrong := h false false true
  rw [adminAlone] at wrong
  contradiction

theorem reorderedTwoKeyPolicyMatches : Matches .requireBothKeys reorderedTwoKeyPolicy := by
  intro p s a
  cases p <;> cases s <;> cases a <;> decide +kernel

example : reorderedTwoKeyPolicy ≠ twoKeyPolicy := by decide +kernel

-- Exercise the external path, including a forged table and a valid proof
-- for a different implementation of the very same rule.
def reorderedTwoKeyPolicyHex := include_str "runtime/ReorderedTwoKeyPolicy.hex"
def reorderedTwoKeyPolicyEvidence := (encode reorderedTwoKeyPolicyHex reorderedTwoKeyPolicy).getD ""
#guard (lookup reorderedTwoKeyPolicy).isNone
#guard (lookup oneKeyPolicy).isSome
#guard (replay reorderedTwoKeyPolicy reorderedTwoKeyPolicyEvidence).isSome
#guard (replay twoKeyPolicy reorderedTwoKeyPolicyEvidence).isNone
#guard (replay reorderedTwoKeyPolicy (reorderedTwoKeyPolicyEvidence.replace "00000011" "01000011")).isNone
#guard (replay reorderedTwoKeyPolicy (reorderedTwoKeyPolicyEvidence.replace formatId "other")).isNone
#guard (replay reorderedTwoKeyPolicy (reorderedTwoKeyPolicyEvidence ++ "extra")).isNone
#guard ((replay reorderedTwoKeyPolicy reorderedTwoKeyPolicyEvidence).map fun cert => mismatch cert .requireBothKeys) == some none
#guard ((replay reorderedTwoKeyPolicy reorderedTwoKeyPolicyEvidence).map fun cert => mismatch cert .requirePhone) ==
  some (some (true, false, false))
#guard ((lookup twoKeyOrAdminPolicy).map fun cert => mismatch cert .requireBothKeys) ==
  some (some (false, false, true))

-- Jump into a PUSH operand, truncated PUSH, unsupported opcode, infinite loop.
#guard (run (parse "600456605b5f60805260206080f3") false false false).isNone
#guard (run (parse "63ab") false false false).isNone
#guard (run (parse "ff") false false false).isNone
#guard (run (parse "5b5f56") false false false).isNone

end Demo.Examples
