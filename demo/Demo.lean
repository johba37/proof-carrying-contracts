import Lean.Elab.BuiltinTerm
import Std

/- One wallet question, three compiled Solidity policies.
   Run with ./pcc demo. No Lake dependencies. -/
namespace Demo

inductive Requirement where
  | primary
  | both

/-- The wallet fixes this rule before looking at a contract. -/
def expected (rule : Requirement) (primary second _admin : Bool) : Bool :=
  match rule with
  | .primary => primary
  | .both => primary && second

/- A small interpreter for the paths exercised by these fixtures.
   Zero call value, canonical ABI inputs, no gas accounting. Unknown instructions,
   unsupported memory accesses, invalid outputs and fuel exhaustion give none. -/
structure Code where
  size : Nat
  bytes : Nat
  deriving DecidableEq

def parse (hex : String) : Code :=
  let chars := (hex.trimAscii.toString.toLower.dropPrefix "0x").toString.toList
  let value := chars.foldl (fun acc c =>
    acc * 16 + (if c.isDigit then c.toNat - 48 else c.toNat - 87)) 0
  if chars.length % 2 == 0 && chars.all (fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')) then
    ⟨chars.length / 2, value⟩
  else ⟨0, 0⟩

def Code.read (c : Code) (pc width : Nat) : Nat :=
  (c.bytes >>> (8 * (c.size - (pc + width)))) % (256 ^ width)

-- Embed the exact byte length and integer as literals for kernel reduction.
open Lean Elab Term in
elab "runtime% " path:str : term => do
  let lit ← elabTerm (← `(include_str $path)) (some (mkConst ``String))
  let .lit (.strVal hex) := lit | throwError "expected hex text"
  let c := parse hex
  if c.size == 0 then throwError "invalid or empty bytecode"
  return mkApp2 (mkConst ``Code.mk) (mkNatLit c.size) (mkNatLit c.bytes)

def bit (b : Bool) : Nat := if b then 1 else 0
def modulus := 2 ^ 256

-- canWithdraw(bool,bool,bool) with three 32-byte ABI words.
def load (p s a : Bool) : Nat → Option Nat
  | 0 => some (0x79c5e034 <<< 224)
  | 4 => some (bit p)
  | 36 => some (bit s)
  | 68 => some (bit a)
  | _ => none

def exec (c : Code) (data : Nat → Option Nat) :
    Nat → Nat → List Nat → Option Nat → Option Bool
  | 0, _, _, _ => none
  | fuel + 1, pc, stack, out =>
    if pc >= c.size then none else
    let next := exec c data fuel (pc + 1)
    let jump := fun dst rest =>
      if dst < c.size && c.read dst 1 == 0x5b then exec c data fuel dst rest out else none
    match c.read pc 1, stack with
    | 0x01, x :: y :: t => next ((x + y) % modulus :: t) out
    | 0x03, x :: y :: t => next ((x + modulus - y) % modulus :: t) out
    | 0x10, x :: y :: t => next (bit (decide (x < y)) :: t) out
    | 0x12, x :: y :: t =>
      next (bit (decide ((x ^^^ (2^255)) < (y ^^^ (2^255)))) :: t) out
    | 0x14, x :: y :: t => next (bit (x == y) :: t) out
    | 0x15, x :: t => next (bit (x == 0) :: t) out
    | 0x19, x :: t => next ((modulus - 1 - x) :: t) out
    | 0x1c, x :: y :: t => next ((y >>> x) :: t) out
    | 0x34, t => next (0 :: t) out
    | 0x35, x :: t => (data x).bind fun v => next (v :: t) out
    | 0x36, t => next (100 :: t) out
    | 0x50, _ :: t => next t out
    | 0x52, 64 :: _ :: t => next t out
    | 0x52, 128 :: x :: t => next t (some x)
    | 0x56, dst :: t => jump dst t
    | 0x57, dst :: x :: t => if x == 0 then next t out else jump dst t
    | 0x5b, t => next t out
    | 0x5f, t => next (0 :: t) out
    | 0x60, t => exec c data fuel (pc + 2) (c.read (pc + 1) 1 :: t) out
    | 0x63, t => exec c data fuel (pc + 5) (c.read (pc + 1) 4 :: t) out
    | 0x80, x :: t => next (x :: x :: t) out
    | 0x81, x :: y :: t => next (y :: x :: y :: t) out
    | 0x82, x :: y :: z :: t => next (z :: x :: y :: z :: t) out
    | 0x83, x :: y :: z :: w :: t => next (w :: x :: y :: z :: w :: t) out
    | 0x90, x :: y :: t => next (y :: x :: t) out
    | 0x91, x :: y :: z :: t => next (z :: y :: x :: t) out
    | 0x92, x :: y :: z :: w :: t => next (w :: y :: z :: x :: t) out
    | 0x93, x :: y :: z :: w :: v :: t => next (v :: y :: z :: w :: x :: t) out
    | 0xf3, 128 :: 32 :: _ =>
      match out with
      | some 0 => some false
      | some 1 => some true
      | _ => none
    | _, _ => none

def run (code : Code) (p s a : Bool) : Option Bool :=
  exec code (load p s a) 128 0 [] none

def simple := runtime% "runtime/Simple.hex"
def hybrid := runtime% "runtime/Hybrid.hex"
def backdoor := runtime% "runtime/Backdoor.hex"

abbrev Decision := Bool → Bool → Bool → Bool

/-- A developer supplies the complete decision rule and proves it against the runtime. -/
def Implements (code : Code) (rule : Decision) : Prop :=
  ∀ p s a : Bool, run code p s a = some (rule p s a)

def Matches (rule : Requirement) (code : Code) : Prop :=
  Implements code (expected rule)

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

-- Proofs are erased at execution. The wallet only compares bytes and truth tables.
structure Certificate (code : Code) where
  answer : Decision
  proof : Implements code answer

def lookup (code : Code) : Option (Certificate code) :=
  if h : code = simple then some ⟨expected .primary, h.symm ▸ simpleMatches⟩
  else if h : code = hybrid then some ⟨expected .both, h.symm ▸ hybridMatches⟩
  else if h : code = backdoor then some ⟨withOverride, h.symm ▸ backdoorBehavior⟩
  else none

def inputs : List (Bool × Bool × Bool) :=
  let bits := [false, true]
  bits.flatMap fun p => bits.flatMap fun s => bits.map fun a => (p, s, a)

def mismatch {code : Code} (cert : Certificate code) (rule : Requirement) :=
  inputs.find? fun (p, s, a) => cert.answer p s a != expected rule p s a

/-- The same wallet check works for every certified implementation. -/
theorem wallet {code : Code} (cert : Certificate code) (rule : Requirement) :
    mismatch cert rule = none ↔ Matches rule code := by
  rw [mismatch, List.find?_eq_none]
  constructor
  · intro h p s a
    have mem : (p, s, a) ∈ inputs := by
      cases p <;> cases s <;> cases a <;> decide
    rw [cert.proof]
    simpa using h (p, s, a) mem
  · intro h input _
    obtain ⟨p, s, a⟩ := input
    have eq := (cert.proof p s a).symm.trans (h p s a)
    simp [Option.some.inj eq]

theorem counterexample {code : Code} (cert : Certificate code) (rule : Requirement)
    {p s a : Bool} (h : mismatch cert rule = some (p, s, a)) :
    run code p s a ≠ some (expected rule p s a) := by
  rw [cert.proof]
  simpa using List.find?_some (show inputs.find?
    (fun (x, y, z) => cert.answer x y z != expected rule x y z) = some (p, s, a) from h)

def Requirement.label : Requirement → String
  | .primary => "primary"
  | .both => "primary + second"

def report (name : String) (rule : Requirement) (code : Code) : IO UInt32 := do
  let label := s!"{name}  [required: {rule.label}]"
  let some cert := lookup code | do
    IO.println s!"UNKNOWN  {label}  No certificate for these bytes."
    return 2
  if let some (p, s, a) := mismatch cert rule then
    let actual := cert.answer p s a
    let wanted := expected rule p s a
    IO.println s!"FAIL     {label}"
    IO.println s!"         canWithdraw({p}, {s}, {a}) returned {actual}, expected {wanted}"
    return 1
  IO.println s!"PASS     {label}  All 8 decisions match."
  return 0

end Demo

open Demo in
def main (args : List String) : IO UInt32 := do
  match args with
  | ["demo"] =>
    IO.println "canWithdraw(primary, second, admin)"
    let x ← report "Simple" .primary simple
    let y ← report "Hybrid" .both hybrid
    let z ← report "Backdoor" .both backdoor
    return if (x, y, z) == (0, 0, 1) then 0 else 1
  | ["verify", rule, path] =>
    if rule == "primary" || rule == "both" then
      let code := parse (← IO.FS.readFile path)
      return ← report path (if rule == "both" then .both else .primary) code
    IO.eprintln "Choose primary or both."
    return 2
  | _ =>
    IO.eprintln "Usage: ./pcc demo | ./pcc verify (primary|both) FILE.hex"
    return 2
