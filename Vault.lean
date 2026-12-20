import Engine

namespace Sweep
open Ethereum Ethereum.EVM
set_option maxHeartbeats 3200000
set_option maxRecDepth 8192

abbrev word := UInt256.ofNat
abbrev addr (a : AccountAddress) := word a.val

/-- All bytes, including the owner operand, are read by EVMLean's decoder. -/
def Layout (b : ByteArray) (owner : AccountAddress) : Prop :=
  b.size = 30 ∧
  decode b (word 0) = some (.CALLER, none) ∧
  decode b (word 1) = some (.Push .PUSH20, some (addr owner, 20)) ∧
  decode b (word 22) = some (.EQ, none) ∧
  decode b (word 23) = some (.Push .PUSH1, some (word 27,1)) ∧
  decode b (word 25) = some (.JUMPI, none) ∧
  decode b (word 26) = some (.STOP, none) ∧
  decode b (word 27) = some (.JUMPDEST, none) ∧
  decode b (word 28) = some (.CALLER, none) ∧
  decode b (word 29) = some (.SELFDESTRUCT, none)

set_option synthInstance.maxSize 4096 in
instance (b : ByteArray) (o : AccountAddress) : Decidable (Layout b o) := by
  unfold Layout
  infer_instance

abbrev st (σ : AccountMap) (A : Substate) (I : ExecutionEnv) (m : MachineState)
    (pc : ℕ) (xs : List UInt256) : State :=
  ⟨σ,A,I,{m with pc := word pc, stack := xs}⟩

abbrev charged (m : MachineState) (g : Sat256) (cost : ℕ) : MachineState :=
  {m with execLength := m.execLength + 1, gasAvailable := g.subNat cost}

variable {f : Fork} {σ : AccountMap} {A : Substate} {I : ExecutionEnv} {m : MachineState}
  {owner : AccountAddress} {P : Post}

theorem addr_eq {x y : AccountAddress} : addr x = addr y ↔ x = y := by
  constructor
  · intro h
    have fits (k : AccountAddress) : k.val < UInt256.size :=
      Nat.lt_trans k.isLt (by decide : AccountAddress.size < UInt256.size)
    have h' := congrArg UInt256.toNat h
    rw [UInt256.toNat_ofNat_of_lt (fits x), UInt256.toNat_ofNat_of_lt (fits y)] at h'
    exact Fin.ext h'
  · exact congrArg addr

theorem asAddress (x : AccountAddress) : AccountAddress.ofUInt256 (addr x) = x := by
  apply Fin.ext
  change ((addr x).toNat % AccountAddress.size) % AccountAddress.size = x.val
  rw [UInt256.toNat_ofNat_of_lt (Nat.lt_trans x.isLt (by decide : AccountAddress.size < UInt256.size))]
  simp [Nat.mod_eq_of_lt x.isLt]

/-- Post-state of the authorized branch for two existing distinct accounts. -/
def paid (σ : AccountMap) (vault owner : AccountAddress) (v o : Account) : AccountMap :=
  (σ.insert owner {o with balance := o.balance + v.balance}).insert vault {v with balance := ⟨0⟩}

def touched (A : Substate) (owner : AccountAddress) : Substate :=
  {A with accessedAccounts := A.accessedAccounts.insert owner}

theorem sweep {v o : Account}
    (hd : decode I.code (word 29) = some (.SELFDESTRUCT, none))
    (prior : A.createdAccounts.contains I.codeOwner = false)
    (diff : owner ≠ I.codeOwner)
    (vault : σ.get? I.codeOwner = some v) (payee : σ.get? owner = some o)
    (goal : P (paid σ I.codeOwner owner v o) (touched A owner)) :
    Ensures f (st σ A I m 29 [addr owner]) P := by
  refine advance (s := st σ A I m 29 [addr owner]) hd ?_
  intro g c u hs
  rw [step.eq_def] at hs
  simp only [gas, Stack.pop, asAddress, prior, Bool.false_eq_true, ite_false,
    State.lookupAccount, vault, payee, Ne, diff, not_false_eq_true, ite_true] at hs
  injection hs with eq
  subst u
  exact goal

/-- Each continuation is proved at the exact next PC and stack. Only gas
    and the irrelevant machine fields are universally quantified again. -/
theorem through {pc pc' : ℕ} {xs ys : List UInt256} {w : Operation}
    {a : Option (UInt256 × Nat)}
    (hd : decode I.code (word pc) = some (w,a))
    (eval : ∀ g c, step f c (w,a) (gas (st σ A I m pc xs) g) =
      .ok (st σ A I (charged m g c) pc' ys))
    (live : ∀ u, finish w u = none)
    (rest : ∀ m', Ensures f (st σ A I m' pc' ys) P) :
    Ensures f (st σ A I m pc xs) P := by
  refine advance (s := st σ A I m pc xs) hd ?_
  intro g c u hs
  rw [eval] at hs
  injection hs with eq
  subst u
  rw [live]
  exact rest (charged m g c)

theorem stop (hd : decode I.code (word 26) = some (.STOP, none))
    (goal : P σ A) : Ensures f (st σ A I m 26 []) P := by
  refine advance (s := st σ A I m 26 []) hd ?_
  intro g c u hs
  rw [step.eq_def] at hs
  injection hs with eq
  subst u
  exact goal

theorem dispatch (layout : Layout I.code owner)
    (hit : I.source = owner → ∀ m', Ensures f (st σ A I m' 29 [addr owner]) P)
    (miss : I.source ≠ owner → P σ A) : Ensures f (st σ A I m 0 []) P := by
  obtain ⟨_,h0,h1,h22,h23,h25,h26,h27,h28,_⟩ := layout
  refine through (pc' := 1) (ys := [addr I.source]) h0 ?_ (fun _ => rfl) ?_
  · intro g c; rw [step.eq_def]; rfl
  intro m1
  refine through (pc' := 22) (ys := [addr owner,addr I.source]) h1 ?_ (fun _ => rfl) ?_
  · intro g c; rw [step.eq_def]; rfl
  intro m2
  let flag := UInt256.eq (addr owner) (addr I.source)
  refine through (pc' := 23) (ys := [flag]) h22 ?_ (fun _ => rfl) ?_
  · intro g c; rw [step.eq_def]; rfl
  intro m3
  refine through (pc' := 25) (ys := [word 27,flag]) h23 ?_ (fun _ => rfl) ?_
  · intro g c; rw [step.eq_def]; rfl
  intro m4
  by_cases same : I.source = owner
  · have one : flag = word 1 := by simp [flag, UInt256.eq, same, UInt256.fromBool, word]
    rw [one]
    refine through (pc' := 27) (ys := []) h25 ?_ (fun _ => rfl) ?_
    · intro g c; rw [step.eq_def]; rfl
    intro m5
    refine through (pc' := 28) (ys := []) h27 ?_ (fun _ => rfl) ?_
    · intro g c; rw [step.eq_def]; rfl
    intro m6
    refine through (pc' := 29) (ys := [addr I.source]) h28 ?_ (fun _ => rfl) ?_
    · intro g c; rw [step.eq_def]; rfl
    rw [same]
    exact hit same
  · have zero : flag = word 0 := by
      have neq := mt addr_eq.mp (Ne.symm same)
      simp [flag, UInt256.eq, neq, UInt256.fromBool, word]
    rw [zero]
    refine through (pc' := 26) (ys := []) h25 ?_ (fun _ => rfl) ?_
    · intro g c; rw [step.eq_def]; rfl
    exact fun _ => stop h26 (miss same)

/-- Lift the full code execution function to a postcondition. Its initial
    stack and program counter are supplied by the semantics itself. -/
theorem enter {g g' : UInt256} {σ' A' out}
    (run : Ξ f σ g A I = .ok (.success (σ',g',A') out))
    (goal : ∀ m, Ensures f (st σ A I m 0 []) P) : P σ' A' := by
  let m₀ : MachineState := { (default : MachineState) with gasAvailable := .ofUInt256 g }
  rw [Ξ.eq_def] at run
  change (do
      let result ← X f (g.toNat + 1) (D_J I.code 0) (st σ A I m₀ 0 [])
      match result with
      | .success t o => .ok (ExecutionResult.success (t.accountMap,t.machineState.gasAvailable.toUInt256,t.substate) o)
      | .revert gas' o => .ok (ExecutionResult.revert gas' o)) = _ at run
  cases h : X f (g.toNat + 1) (D_J I.code 0) (st σ A I m₀ 0 []) with
  | error e => rw [h] at run; contradiction
  | ok result =>
    rw [h] at run
    cases result with
    | revert => simp [Bind.bind, Except.bind] at run
    | success t o =>
      simp only [Bind.bind, Except.bind, Except.ok.injEq, ExecutionResult.success.injEq,
        Prod.mk.injEq] at run
      rw [← run.1.1, ← run.1.2.2]
      exact goal m₀ _ _ t o h

/-- All successful runs on this layout have one of two exact post-states.
    Includes all calldata, gas budgets, static modes, stacks at entry as
    specified by Ξ, and any preexisting balances or storage. -/
theorem exactPost {v o : Account} {g g' : UInt256} {σ' A' out}
    (layout : Layout I.code owner)
    (prior : A.createdAccounts.contains I.codeOwner = false)
    (diff : owner ≠ I.codeOwner)
    (vault : σ.get? I.codeOwner = some v) (payee : σ.get? owner = some o)
    (run : Ξ f σ g A I = .ok (.success (σ',g',A') out)) :
    (I.source = owner ∧ σ' = paid σ I.codeOwner owner v o ∧ A' = touched A owner) ∨
    (I.source ≠ owner ∧ σ' = σ ∧ A' = A) := by
  refine enter (P := fun post sub =>
    (I.source = owner ∧ post = paid σ I.codeOwner owner v o ∧ sub = touched A owner) ∨
    (I.source ≠ owner ∧ post = σ ∧ sub = A)) run ?_
  intro m
  refine dispatch layout ?_ (fun h => .inr ⟨h,rfl,rfl⟩)
  intro h m'
  exact sweep layout.2.2.2.2.2.2.2.2.2 prior diff vault payee (.inl ⟨h,rfl,rfl⟩)

#print axioms exactPost
end Sweep
