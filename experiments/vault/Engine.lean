import Ethereum.Semantics

/- A small rule for reasoning forward from the actual EVMLean execution loop.
   It forgets the gas quantity only after successful exception checks. -/
namespace Sweep
open Ethereum Ethereum.EVM
set_option maxHeartbeats 3200000
set_option maxRecDepth 8192

variable {f : Fork} {j : Array UInt256} {s t : State} {w : Operation}
  {a : Option (UInt256 × Nat)} {cost : Nat}

def gas (s : State) (g : Sat256) : State :=
  {s with machineState.gasAvailable := g}

private theorem skipError {p : Prop} [Decidable p] {x : Except ExecutionException (State × ℕ)}
    {e : ExecutionException} (h : (if p then .error e else x) = .ok (t, cost)) :
    x = .ok (t,cost) := by
  split at h
  · contradiction
  · exact h

theorem checked (ok : Z f j w s = .ok (t, cost)) :
    ∃ g, t = gas s g := by
  unfold Z at ok
  dsimp only at ok
  repeat replace ok := skipError ok
  injection ok with eq
  exact ⟨_, (congrArg Prod.fst eq).symm⟩

abbrev Ret := Option (HaltCause × ByteArray)
def finish (w : Operation) (u : State) : Ret :=
  if w ∈ [.RETURN, .REVERT] then
    some (if w == .REVERT then .revert else .success, u.machineState.H_return)
  else if w ∈ [.STOP, .SELFDESTRUCT] then some (.success, .empty)
  else none

theorem single {ret : Ret}
    (hd : decode s.executionEnv.code s.machineState.pc = some (w,a))
    (ok : Xstep f j s = .ok (t,ret)) :
    ∃ g c u, step f c (w,a) (gas s g) = .ok u ∧
      t = {u with executionEnv := s.executionEnv} ∧ ret = finish w u := by
  rw [Xstep.eq_def] at ok
  simp only [hd, Option.getD_some] at ok
  cases hz : Z f j w s with
  | error e => simp [hz] at ok
  | ok pair =>
    obtain ⟨z,c⟩ := pair
    obtain ⟨g, rfl⟩ := checked hz
    simp only [hz] at ok
    cases hs : step f c (w,a) (gas s g) with
    | error e =>
      unfold gas at *
      simp [hs, Bind.bind, Except.bind] at ok
    | ok u =>
      refine ⟨g,c,u,hs,?_⟩
      unfold gas at *
      simp only [hs, Bind.bind, Except.bind] at ok
      unfold finish
      split_ifs at * <;> simp_all

abbrev Post := AccountMap → Substate → Prop
def Ensures (f : Fork) (s : State) (P : Post) : Prop :=
  ∀ n j t o, X f n j s = .ok (.success t o) → P t.accountMap t.substate

theorem advance {P : Post}
    (hd : decode s.executionEnv.code s.machineState.pc = some (w,a))
    (next : ∀ g c u, step f c (w,a) (gas s g) = .ok u →
      match finish w u with
      | none => Ensures f {u with executionEnv := s.executionEnv} P
      | some _ => P u.accountMap u.substate) : Ensures f s P := by
  intro n j t o success
  rw [X.eq_def] at success
  cases n with
  | zero => contradiction
  | succ n =>
    cases h : Xstep f j s with
    | error e => simp [h, Bind.bind, Except.bind] at success
    | ok pair =>
      obtain ⟨v, ret⟩ := pair
      obtain ⟨g,c,u,hs,rfl,rfl⟩ := single hd h
      specialize next g c u hs
      cases he : finish w u with
      | none =>
        rw [he] at h next
        simp only [h, Bind.bind, Except.bind] at success
        exact next n j t o success
      | some pair =>
        obtain ⟨reason, out⟩ := pair
        rw [he] at h next
        cases reason <;> simp [h, Bind.bind, Except.bind] at success
        rw [← success.1]
        exact next

end Sweep
