import Std

/- One wallet question, three bundled examples and an external certificate format.
   Run with ./pcc demo. No Lake dependencies. -/
namespace Demo

inductive Requirement where
  | requirePhone
  | requireBothKeys

/-- The wallet fixes this rule before looking at a contract. -/
def expected (rule : Requirement) (phone laptop _admin : Bool) : Bool :=
  match rule with
  | .requirePhone => phone
  | .requireBothKeys => phone && laptop

/- A small interpreter for the paths exercised by these fixtures.
   Zero call value, canonical ABI inputs, no gas accounting. Unknown instructions,
   unsupported memory accesses, invalid outputs and fuel exhaustion give none. -/
structure Code where
  size : Nat
  bytes : Nat
  deriving DecidableEq

-- Cap the teaching interpreter at 512 bytes. Preserve leading zero bytes.
def parse (hex : String) : Code :=
  let chars := (hex.trimAscii.toString.dropPrefix "0x").toString.toList
  if chars.length > 1024 || chars.length % 2 != 0 ||
      !chars.all (fun c => c.isDigit || ('a' ≤ c && c ≤ 'f') || ('A' ≤ c && c ≤ 'F')) then
    ⟨0, 0⟩
  else
    let value := chars.foldl (fun acc c =>
      acc * 16 + (if c.isDigit then c.toNat - 48 else c.toLower.toNat - 87)) 0
    ⟨chars.length / 2, value⟩

def Code.read (c : Code) (pc width : Nat) : Nat :=
  (c.bytes >>> (8 * (c.size - (pc + width)))) % (256 ^ width)

-- A byte inside a PUSH operand cannot be a jump destination.
def Code.boundary (c : Code) (dst : Nat) : Nat → Nat → Bool
  | 0, _ => false
  | fuel + 1, pc =>
    if pc >= dst then pc == dst else
    let op := c.read pc 1
    let width := if 0x60 ≤ op && op ≤ 0x7f then op - 0x5f else 0
    c.boundary dst fuel (pc + 1 + width)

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
      if dst < c.size && c.read dst 1 == 0x5b && c.boundary dst (dst + 1) 0
      then exec c data fuel dst rest out else none
    match c.read pc 1, stack with
    | 0x01, x :: y :: t => next ((x + y) % modulus :: t) out
    | 0x03, x :: y :: t => next ((x + modulus - y) % modulus :: t) out
    | 0x10, x :: y :: t => next (bit (decide (x < y)) :: t) out
    | 0x12, x :: y :: t =>
      next (bit (decide ((x ^^^ (2^255)) < (y ^^^ (2^255)))) :: t) out
    | 0x14, x :: y :: t => next (bit (x == y) :: t) out
    | 0x15, x :: t => next (bit (x == 0) :: t) out
    | 0x19, x :: t => next ((modulus - 1 - x) :: t) out
    | 0x1c, x :: y :: t => next ((if x ≥ 256 then 0 else y >>> x) :: t) out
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
    | 0x60, t =>
      if pc + 2 ≤ c.size then exec c data fuel (pc + 2) (c.read (pc + 1) 1 :: t) out else none
    | 0x63, t =>
      if pc + 5 ≤ c.size then exec c data fuel (pc + 5) (c.read (pc + 1) 4 :: t) out else none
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

abbrev Decision := Bool → Bool → Bool → Bool

/-- A developer supplies the complete decision rule and proves it against the runtime. -/
def Implements (code : Code) (rule : Decision) : Prop :=
  ∀ p s a : Bool, run code p s a = some (rule p s a)

def Matches (rule : Requirement) (code : Code) : Prop :=
  Implements code (expected rule)

-- Replay checks the runtime against the table before the wallet compares policies.
structure Certificate (code : Code) where
  answer : Decision
  proof : Implements code answer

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
  | .requirePhone => "phone"
  | .requireBothKeys => "phone and laptop"

/-- Construct the proof by checking every case. The table comes from the
    developer. The wallet supplies the code and independently selects its rule. -/
def certify (code : Code) (answer : Decision) : Option (Certificate code) :=
  if h : ∀ p s a : Bool, run code p s a = some (answer p s a) then
    some ⟨answer, h⟩
  else none

-- Data only. There is no plugin or developer-supplied Lean program to execute.
def formatId := "pcc-canWithdraw-v1"

def replay (code : Code) (text : String) : Option (Certificate code) := do
  let [tag, bytes, results] := text.trimAscii.toString.splitOn "\n" | none
  guard (tag == formatId && code.size > 0 && decide (parse bytes = code))
  let bits := results.toList
  guard (bits.length == 8 && bits.all fun c => c == '0' || c == '1')
  certify code fun p s a => bits[4 * bit p + 2 * bit s + bit a]? == some '1'

-- Example evidence. A supplied certificate takes precedence over this cache.
def lookup (code : Code) : Option (Certificate code) :=
  [include_str "runtime/Simple.pcc", include_str "runtime/PhoneFirst.pcc",
    include_str "runtime/Backdoor.pcc"].findSome? (replay code)

def encode (hex : String) (code : Code) : Option String := do
  let hex := hex.trimAscii.toString
  let results ← inputs.mapM fun (p, s, a) => run code p s a
  let bits := String.ofList (results.map fun b => if b then '1' else '0')
  return s!"{formatId}\n{hex}\n{bits}\n"

def report (name : String) (rule : Requirement) {code : Code}
    (cert : Certificate code) : IO UInt32 := do
  let label := s!"{name}  [required: {rule.label}]"
  if let some (p, s, a) := mismatch cert rule then
    let actual := cert.answer p s a
    let wanted := expected rule p s a
    IO.println s!"FAIL     {label}"
    IO.println s!"         phone={p}, laptop={s}, admin={a} → returned {actual}, expected {wanted}"
    return 1
  IO.println s!"PASS     {label}  All 8 decisions match."
  return 0

def unknown (reason : String) : IO UInt32 := do
  IO.println s!"UNKNOWN  {reason}"
  return 2

def readSmall (path : String) : IO String := do
  let bytes ← IO.FS.withFile path .read fun h => h.read 4097
  if bytes.size > 4096 then throw (IO.userError s!"File too large: {path}")
  let some text := String.fromUTF8? bytes | throw (IO.userError s!"Invalid text: {path}")
  return text

def verify (rule : Requirement) (path : String) (proofFile : Option String) : IO UInt32 := do
  let code := parse (← readSmall path)
  if code.size == 0 then return ← unknown "Expected 1–512 bytes of runtime hex."
  if let some file := proofFile then
    let some cert := replay code (← readSmall file)
      | return ← unknown "Certificate invalid or for different bytes."
    return ← report path rule cert
  let some cert := lookup code
    | return ← unknown "No bundled certificate. Supply one as the last argument."
  report path rule cert

def prove (rule : Requirement) (path output : String) : IO UInt32 := do
  let hex := (← readSmall path).trimAscii.toString
  let code := parse hex
  if code.size == 0 then return ← unknown "Expected 1–512 bytes of runtime hex."
  let some text := encode hex code
    | return ← unknown "The interpreter could not establish all eight results."
  let some cert := replay code text
    | return ← unknown "The interpreter could not establish all eight results."
  if (mismatch cert rule).isSome then return ← report path rule cert
  if ← System.FilePath.pathExists output then
    throw (IO.userError s!"Choose a new certificate filename. {output} already exists.")
  IO.FS.writeFile output text
  IO.println s!"PASS     {path}  Wrote {output}"
  return 0

def property (rule : Requirement) : IO UInt32 := do
  IO.println s!"{formatId}  [required: {rule.label}]"
  IO.println " phone   laptop  admin  canWithdraw"
  for (p, s, a) in inputs do
    IO.println s!"   {bit p}        {bit s}       {bit a}        {bit (expected rule p s a)}"
  return 0

def demo : IO UInt32 := do
  IO.println "Wallet rule: phone and laptop must approve the same payment."
  let laptopFirstHex := (include_str "runtime/LaptopFirst.hex").trimAscii.toString
  let laptopFirst := parse laptopFirstHex
  let some phoneFirst := lookup (parse (include_str "runtime/PhoneFirst.hex"))
    | return ← unknown "Missing PhoneFirst certificate."
  let some backdoor := lookup (parse (include_str "runtime/Backdoor.hex"))
    | return ← unknown "Missing Backdoor certificate."
  let x ← report "PhoneFirst" .requireBothKeys phoneFirst
  if (lookup laptopFirst).isSome then return ← unknown "Expected a new implementation."
  IO.println "UNKNOWN  LaptopFirst  Waiting for a certificate."
  let some proof := encode laptopFirstHex laptopFirst | return ← unknown "Could not evaluate LaptopFirst."
  let some cert := replay laptopFirst proof | return ← unknown "Could not check LaptopFirst."
  let y ← report "LaptopFirst (developer certificate)" .requireBothKeys cert
  let z ← report "Backdoor" .requireBothKeys backdoor
  return if (x, y, z) == (0, 0, 1) then 0 else 1

end Demo

open Demo in
def main (args : List String) : IO UInt32 := do
  if args == ["demo"] then return ← demo
  let cmd :: name :: rest := args | return ← unknown "Run ./pcc --help"
  let some rule := (match name with
    | "require-both-keys" | "both" => some Requirement.requireBothKeys
    | "require-phone" | "primary" => some Requirement.requirePhone
    | _ => none) | return ← unknown "Choose require-phone or require-both-keys."
  try
    match cmd, rest with
    | "property", [] => property rule
    | "prove", [path, output] => prove rule path output
    | "verify", [path] => verify rule path none
    | "verify", [path, file] => verify rule path (some file)
    | _, _ => unknown "Run ./pcc --help"
  catch e => unknown e.toString
