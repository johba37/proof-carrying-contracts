import Certificate

namespace Sweep.Example
open Ethereum Ethereum.EVM

def owner : AccountAddress := 0x9858effd232b4033e47d90003d41ec34ecaeda94
def vault : AccountAddress := 0x1234
def other : AccountAddress := 0x4321
def runtime : ByteArray :=
  ⟨#[0x33,0x73,0x98,0x58,0xef,0xfd,0x23,0x2b,0x40,0x33,0xe4,0x7d,0x90,0x00,0x3d,
     0x41,0xec,0x34,0xec,0xae,0xda,0x94,0x14,0x60,0x1b,0x57,0x00,0x5b,0x33,0xff]⟩

set_option maxRecDepth 8192
set_option maxHeartbeats 2400000
theorem exampleChecked : check runtime owner owner = true := by
  rw [check_iff]
  exact ⟨by decide +kernel, rfl⟩

#print axioms exampleChecked
#guard !check runtime owner other
#guard !check runtime other other
#guard (List.range 30).all fun i => !check (runtime.set! i (runtime[i]! ^^^ 1)) owner owner

-- Drive the same execution function as in the theorem on real inputs.
def balances (sender : AccountAddress) (budget : Nat) : Option (Nat × Nat) := do
  let accounts : AccountMap := ((∅ : AccountMap).insert vault
    { (default : Account) with code := runtime, balance := word 42 }).insert owner
    { (default : Account) with balance := word 7 }
  let env : ExecutionEnv := { (default : ExecutionEnv) with
    codeOwner := vault, source := sender, code := runtime, perm := true }
  let .ok (.success (out,_,_) _) := Ξ .prague accounts (word budget) (A0 .prague) env | none
  return ((← out.get? vault).balance.toNat, (← out.get? owner).balance.toNat)

#guard balances owner 50000 == some (0,49)
#guard balances other 50000 == some (42,7)
#guard balances owner 1 == none

end Sweep.Example
