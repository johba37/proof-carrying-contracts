import Bytecode

namespace Exit
open Demo (Code)

abbrev Word := BitVec 256

structure State where
  owner : Word
  active : Word
  pending : Word := 0
  since : Word := 0
  vendor : Word := 0
  deriving DecidableEq, Repr

structure Call where
  sender : Word
  time : Word
  value : Word := 0
  size : Word := 20
  data : Word := 0  -- CALLDATALOAD(0), including any padding

def Call.target (c : Call) : Word := c.data >>> 96

-- Reverts roll back. Unsupported instructions or exhausted fuel yield none.
-- We observe storage, so the getter's memory output can be discarded.
namespace VM

def load (s : State) : Nat → Option Word
  | 0 => some s.owner
  | 1 => some s.active
  | 2 => some s.pending
  | 3 => some s.since
  | 4 => some s.vendor
  | _ => none

def store (s : State) (x : Word) : Nat → Option State
  | 1 => some {s with active := x}
  | 2 => some {s with pending := x}
  | 3 => some {s with since := x}
  | _ => none

def flag (b : Prop) [Decidable b] : Word := if b then 1 else 0

def exec (code : Code) (orig : State) (c : Call) :
    Nat → Nat → List Word → State → Option State
  | 0, _, _, _ => none
  | fuel + 1, pc, stack, s =>
    if pc >= code.size then none else
    let atPc := exec code orig c fuel
    let next := atPc (pc+1)
    let push := fun width =>
      if pc + 1 + width ≤ code.size then
        atPc (pc+1+width) (BitVec.ofNat 256 (code.read (pc+1) width) :: stack) s
      else none
    match code.read pc 1, stack with
    | 0x00, _ => some s
    | 0x03, x :: y :: t => next ((x - y) :: t) s
    | 0x10, x :: y :: t => next (flag (x < y) :: t) s
    | 0x14, x :: y :: t => next (flag (x = y) :: t) s
    | 0x15, x :: t => next (flag (x = 0) :: t) s
    | 0x1c, x :: y :: t => next ((y >>> x.toNat) :: t) s
    | 0x33, t => next (c.sender :: t) s
    | 0x34, t => next (c.value :: t) s
    | 0x35, x :: t => if x = 0 then next (c.data :: t) s else none
    | 0x36, t => next (c.size :: t) s
    | 0x42, t => next (c.time :: t) s
    | 0x52, _ :: _ :: t => next t s
    | 0x54, x :: t => (load s x.toNat).bind fun v => next (v :: t) s
    | 0x55, x :: y :: t => (store s y x.toNat).bind fun updated => next t updated
    | 0x57, dst :: cond :: t =>
      if cond ≠ 0 then
        if dst.toNat < code.size && code.read dst.toNat 1 == 0x5b &&
            code.boundary dst.toNat (dst.toNat + 1) 0 then atPc dst.toNat t s
        else none
      else next t s
    | 0x5b, t => next t s
    | 0x5f, _ => push 0
    | 0x60, _ => push 1
    | 0x62, _ => push 3
    | 0x80, x :: t => next (x :: x :: t) s
    | 0x81, x :: y :: t => next (y :: x :: y :: t) s
    | 0xf3, _ :: _ :: _ => some s
    | 0xfd, _ :: _ :: _ => some orig
    | _, _ => none

end VM

def run (code : Code) (s : State) (c : Call) := VM.exec code s c 64 0 [] s

def immediate := runtime% "runtime/ImmediateExit.hex"
def delayed := runtime% "runtime/DelayedExit.hex"
def veto := runtime% "runtime/VendorVeto.hex"

set_option maxRecDepth 8192
set_option maxHeartbeats 2400000
open VM (flag)

theorem imm_raw (s : State) (c : Call) :
    run immediate s c =
      if c.value ≠ 0 then some s
      else if flag (c.size = 0) ≠ 0 then some s
      else if c.sender - s.owner ≠ 0 then some s
      else if flag (c.target = 0) ≠ 0 then some s
      else some {s with active := c.target} := by rfl

def waitSeconds : Nat := 172800

theorem delayed_raw (s : State) (c : Call) :
    run delayed s c =
      if c.value ≠ 0 then some s
      else if flag (c.size = 0) ≠ 0 then some s
      else if c.sender - s.owner ≠ 0 then some s
      else if flag (c.target = 0) ≠ 0 then some s
      else if c.target - s.pending ≠ 0 then some {s with pending := c.target, since := c.time}
      else if flag (c.time - s.since < (172800 : Word)) ≠ 0 then some s
      else some {s with active := c.target, pending := 0} := by rfl

theorem veto_raw (s : State) (c : Call) :
    run veto s c =
      if c.value ≠ 0 then some s
      else if flag (c.size = 0) ≠ 0 then some s
      else if flag (c.sender = s.vendor) ≠ 0 then some {s with pending := c.target}
      else if c.sender - s.owner ≠ 0 then some s
      else if flag (c.target = 0) ≠ 0 then some s
      else if s.pending - c.target ≠ 0 then some s
      else some {s with active := c.target, pending := 0} := by rfl

@[simp] theorem flag_true (p : Prop) [Decidable p] : flag p ≠ 0 ↔ p := by
  by_cases h : p <;> simp [flag,h]

@[simp] theorem sub_ne (x y : Word) : x - y ≠ 0 ↔ x ≠ y := by
  simp [Ne, BitVec.sub_eq_iff_eq_add]

def request (owner dest time : Word) : Call :=
  { sender := owner, time := time, data := dest <<< 96 }

def Address (a : Word) := a.toNat < 2^160

theorem target_ok {dest : Word} (h : Address dest) (owner time : Word) :
    (request owner dest time).target = dest := by
  unfold Call.target request
  apply BitVec.toNat_inj.mp
  rw [BitVec.toNat_ushiftRight, BitVec.toNat_shiftLeft, Nat.shiftLeft_eq, Nat.shiftRight_eq_div_pow]
  have lt : dest.toNat * 2^96 < 2^256 :=
    Nat.mul_lt_mul_of_pos_right (show dest.toNat < 2^160 from h) (by decide)
  rw [Nat.mod_eq_of_lt lt, Nat.mul_div_cancel _ (by decide)]

def trace (code : Code) (s : State) : List Call → Option State
  | [] => some s
  | c :: tail => (run code s c).bind fun next => trace code next tail

def NoOutsiderWrites (code : Code) : Prop :=
  ∀ s c, c.sender ≠ s.owner → run code s c = some s

theorem unchanged {code : Code} (safe : NoOutsiderWrites code) {s : State}
    (calls : List Call) (outside : ∀ c ∈ calls, c.sender ≠ s.owner) :
    trace code s calls = some s := by
  induction calls with
  | nil => rfl
  | cons c cs ih =>
    rw [trace, safe s c (outside c (by simp))]
    exact ih fun a ha => outside a (by simp [ha])

def finished (s : State) (owner target : Word) : Prop :=
  s.owner = owner ∧ s.active = target

/-- A wallet's exit requirement. The owner picks any nonzero replacement.
    Either one call switches the pointer, or one more call suffices after
    the wait, despite any finite sequence of calls by other parties. -/
def ExitWithin (code : Code) (budget : Word) : Prop :=
  ∀ (s : State) (now dest : Word), s.since ≤ now →
    now.toNat + budget.toNat < 2^256 →
    Address dest → dest ≠ 0 → dest ≠ s.active →
    ∃ mid, run code s (request s.owner dest now) = some mid ∧
      (finished mid s.owner dest ∨
       ∀ (other : List Call) (later : Word),
         (∀ c ∈ other, c.sender ≠ s.owner) →
         now.toNat + budget.toNat ≤ later.toNat →
         ∃ last, ((trace code mid other).bind fun u =>
           run code u (request s.owner dest later)) = some last ∧ finished last s.owner dest)

theorem immediate_safe : NoOutsiderWrites immediate := by
  intro s c outside
  rw [imm_raw]
  simp only [sub_ne]
  rw [ite_eq_left outside]
  simp

theorem delayed_safe : NoOutsiderWrites delayed := by
  intro s c outside
  rw [delayed_raw]
  simp only [sub_ne]
  rw [ite_eq_left outside]
  simp

theorem immediate_exit (budget : Word) : ExitWithin immediate budget := by
  intro s now dest _ _ addr nz _
  refine ⟨{s with active := dest}, ?_, Or.inl ⟨rfl, rfl⟩⟩
  rw [imm_raw, target_ok addr]
  simp only [flag_true, sub_ne, ite_eq_right nz]
  simp [request]

theorem delayed_exit {budget : Word} (ok : waitSeconds ≤ budget.toNat) :
    ExitWithin delayed budget := by
  intro s now dest past _ addr nz _
  have step (u : State) (time : Word) (owner : u.owner = s.owner) :
      run delayed u (request s.owner dest time) =
        if dest ≠ u.pending then some {u with pending := dest, since := time}
        else if time - u.since < (172800 : Word) then some u
        else some {u with active := dest, pending := 0} := by
    rw [delayed_raw, target_ok addr]
    simp only [flag_true, sub_ne, ite_eq_right nz]
    simp [request, owner]
  have finish (u : State) (owner : u.owner = s.owner)
      (pending : u.pending = dest) (started : u.since ≤ now)
      (other : List Call) (later : Word) (outside : ∀ c ∈ other, c.sender ≠ s.owner)
      (elapsed : now.toNat + budget.toNat ≤ later.toNat) :
      ∃ last, ((trace delayed u other).bind fun z =>
        run delayed z (request s.owner dest later)) = some last ∧ finished last s.owner dest := by
    rw [unchanged delayed_safe other (by rw [owner]; exact outside)]
    rw [BitVec.le_def] at started
    have age : u.since ≤ later := by rw [BitVec.le_def]; omega
    have ready : ¬ later - u.since < (172800 : Word) := by
      rw [BitVec.lt_def, BitVec.toNat_sub_of_le age]
      change ¬ later.toNat - u.since.toNat < waitSeconds
      omega
    refine ⟨{u with active := dest, pending := 0}, ?_, owner, rfl⟩
    simp only [Option.bind_some, step u later owner, pending, ne_eq, not_true_eq_false, ite_false, ite_eq_right ready]
  rw [step s now rfl]
  split
  · exact ⟨_, rfl, Or.inr (finish _ rfl rfl (by exact BitVec.le_refl _))⟩
  · rename_i same
    have h : s.pending = dest := (Classical.byContradiction same).symm
    split
    · exact ⟨_, rfl, Or.inr (finish _ rfl h past)⟩
    · exact ⟨_, rfl, Or.inl ⟨rfl, rfl⟩⟩

-- With no prior consent, even arbitrarily many retries cannot help.
theorem veto_stuck {s : State} (empty : s.pending = 0) (c : Call)
    (silent : c.sender ≠ s.vendor) : run veto s c = some s := by
  rw [veto_raw]
  simp only [flag_true, sub_ne, ite_eq_right silent, empty]
  by_cases z : c.target = 0
  · simp only [ite_eq_left z, ite_self]
  · simp only [ite_eq_left (Ne.symm z), ite_self]

theorem vendor_can_block {s : State} (empty : s.pending = 0)
    (calls : List Call) (silent : ∀ c ∈ calls, c.sender ≠ s.vendor) :
    trace veto s calls = some s := by
  induction calls with
  | nil => rfl
  | cons c cs ih =>
    rw [trace, veto_stuck empty c (silent c (by simp))]
    exact ih fun a ha => silent a (by simp [ha])

-- One valid initial state is enough to disprove a universal guarantee.
def initial : State := {owner := 0x1111, active := 0x2222, vendor := 0x3333}
def replacement : Word := 0x4444

theorem missed_deadline {code : Code} {budget : Word} {mid : State}
    (first : run code initial (request initial.owner replacement 0) = some mid)
    (unchangedActive : mid.active = initial.active)
    (retry : run code mid (request initial.owner replacement budget) = some mid) :
    ¬ ExitWithin code budget := by
  intro good
  obtain ⟨after, step, exit⟩ := good initial 0 replacement (by decide)
    (by change 0 + budget.toNat < 2^256; omega) (by unfold Address; decide) (by decide) (by decide)
  rw [first] at step
  cases Option.some.inj step
  have stuck : ¬ finished mid initial.owner replacement := by
    intro h
    exact (by decide : initial.active ≠ replacement) (unchangedActive.symm.trans h.2)
  rcases exit with done | later
  · exact stuck done
  obtain ⟨last, step', done⟩ := later [] budget (by simp) (by simp)
  change run code mid (request initial.owner replacement budget) = some last at step'
  rw [retry] at step'
  cases Option.some.inj step'
  exact stuck done

theorem veto_fails (budget : Word) : ¬ ExitWithin veto budget := by
  have stay (t : Word) : run veto initial (request initial.owner replacement t) = some initial :=
    veto_stuck rfl _ (by change initial.owner ≠ initial.vendor; decide)
  exact missed_deadline (stay 0) rfl (stay budget)

theorem delayed_minimum {budget : Word} (early : budget.toNat < waitSeconds) :
    ¬ ExitWithin delayed budget := by
  refine missed_deadline (mid := {initial with pending := replacement}) (by rfl) rfl ?_
  have h : budget < (172800 : Word) := early
  rw [delayed_raw]
  have age : (request initial.owner replacement budget).time - initial.since < (172800 : Word) := by
    change budget - 0 < (172800 : Word)
    simpa using h
  simp only [flag_true, ite_eq_left age, sub_ne]
  simp [request, Call.target, replacement]

-- A cooperative vendor can make a single demonstration look successful.
example : trace veto initial [request initial.vendor replacement 0,
    request initial.owner replacement 0] = some {initial with active := replacement} := by rfl

-- The timestamp premise holds initially (slot 3 is zero) and survives
-- every call as long as chain time never moves backwards.
def PreservesTime (code : Code) : Prop :=
  ∀ (s : State) (c : Call) (next : State), s.since ≤ c.time →
    run code s c = some next → next.since ≤ c.time

theorem immediate_time : PreservesTime immediate := by
  intro s c next past step
  rw [imm_raw] at step
  repeat' split at step
  all_goals cases Option.some.inj step; exact past

theorem delayed_time : PreservesTime delayed := by
  intro s c next past step
  rw [delayed_raw] at step
  repeat' split at step
  all_goals cases Option.some.inj step
  all_goals first | exact past | exact BitVec.le_refl _

-- The policy and runtime are fixed before selecting a proof.
inductive Verdict (code : Code) (budget : Word) where
  | pass (exit : ExitWithin code budget) (safe : NoOutsiderWrites code)
      (time : PreservesTime code)
  | fail (blocked : ¬ ExitWithin code budget)

def check (code : Code) (budget : Word) : Option (Verdict code budget) :=
  if h : code = immediate then
    some (h.symm ▸ Verdict.pass (immediate_exit budget) immediate_safe immediate_time)
  else if h : code = delayed then
    if ok : waitSeconds ≤ budget.toNat then
      some (h.symm ▸ Verdict.pass (delayed_exit ok) delayed_safe delayed_time)
    else
      some (h.symm ▸ Verdict.fail (delayed_minimum (Nat.lt_of_not_ge ok)))
  else if h : code = veto then
    some (h.symm ▸ Verdict.fail (veto_fails budget))
  else none

def result (code : Code) (budget : Word) : UInt32 :=
  match check code budget with
  | some (.pass ..) => 0
  | some (.fail ..) => 1
  | none => 2

#guard result immediate 0 == 0
#guard result delayed 172799 == 1
#guard result delayed 172800 == 0
#guard result veto 172800 == 1
#guard result (Demo.parse "00") 172800 == 2

def report (code : Code) (budget : Word) : IO UInt32 := do
  let status := result code budget
  let label := if status == 0 then "PASS   " else if status == 1 then "FAIL   " else "UNKNOWN"
  let reason :=
    if code = immediate then "ImmediateExit   Owner can switch in one call."
    else if code = delayed then "DelayedExit     Owner requests a switch, waits 48 hours, then confirms."
    else if code = veto then "VendorVeto      Vendor can withhold consent forever."
    else "No bundled proof for these bytes."
  IO.println s!"{label}  {reason}"
  return status

end Exit

open Exit in
def main (args : List String) : IO UInt32 := do
  let some hours := (args.headD "48").toNat?
    | IO.eprintln "Expected a whole number of hours."; return 2
  if hours * 3600 ≥ 2^256 || args.length > 2 then
    IO.eprintln "Usage: ./pcc exit [MAX_WAIT_HOURS [runtime.hex]]"
    return 2
  let budget := BitVec.ofNat 256 (hours * 3600)
  IO.println s!"Wallet rule: owner can switch without help. Maximum required wait: {hours} hours."
  if let some path := args[1]? then
    try
      return ← report (Demo.parse (← Demo.readSmall path)) budget
    catch err =>
      IO.eprintln s!"UNKNOWN  {err}"
      return 2
  for code in [immediate, delayed, veto] do
    discard <| report code budget
  return 0
