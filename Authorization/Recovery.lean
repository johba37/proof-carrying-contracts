import Authorization.Policy

/- One action, in one fixed state. A set lists available approvals for that
   action. Extra credentials may always be left unused. No key derivation,
   signature generation, or authority over future states is assumed. -/
namespace Auth.Recovery

abbrev Keys := Key → Bool

/-- A monotone policy. The proof lets the wallet check two maximal sets
    instead of enumerating all signing combinations. -/
structure Rule where
  accepts : Keys → Bool
  mono : ∀ {s t : Keys}, (∀ k, s k = true → t k = true) →
    accepts s = true → accepts t = true

namespace Rule

def disabled : Rule := ⟨fun _ => false, fun _ => id⟩

def allOf (ks : List Key) : Rule where
  accepts s := !ks.isEmpty && ks.all s
  mono := by
    intro s t bigger ok
    simp only [Bool.and_eq_true, List.all_eq_true] at ok ⊢
    exact ⟨ok.1, fun k hk => bigger k (ok.2 k hk)⟩

def both (a b : Rule) : Rule where
  accepts s := a.accepts s && b.accepts s
  mono := by
    intro s t bigger ok
    simp only [Bool.and_eq_true] at ok ⊢
    exact ⟨a.mono bigger ok.1, b.mono bigger ok.2⟩

def either (a b : Rule) : Rule where
  accepts s := a.accepts s || b.accepts s
  mono := by
    intro s t bigger ok
    simp only [Bool.or_eq_true] at ok ⊢
    exact ok.imp (a.mono bigger) (b.mono bigger)

/-- A malformed quorum is unknown. A duplicate cannot count as two votes. -/
def threshold (n : Nat) (ks : List Key) : Option Rule :=
  if 0 < n ∧ n ≤ ks.length ∧ ks.Nodup then
    some {
      accepts := fun s => decide (n ≤ ks.countP s)
      mono := by
        intro s t bigger ok
        simp only [decide_eq_true_eq] at ok ⊢
        exact Nat.le_trans ok (List.countP_mono_left fun k _ => bigger k)
    }
  else none

end Rule

def Necessary (p : Rule) (r : Keys) : Prop :=
  ∀ s, p.accepts s = true → ∃ k, s k = true ∧ r k = true

def Sufficient (p : Rule) (r : Keys) : Prop :=
  ∃ s, (∀ k, s k = true → r k = true) ∧ p.accepts s = true

def Exclusive (p : Rule) (r : Keys) : Prop := Necessary p r ∧ Sufficient p r

def outside (r : Keys) : Keys := fun k => !r k

theorem necessary_iff (p : Rule) (r : Keys) :
    Necessary p r ↔ p.accepts (outside r) = false := by
  constructor
  · intro h
    apply Bool.eq_false_iff.mpr
    intro h'
    obtain ⟨k, out, inside⟩ := h _ h'
    simp [outside, inside] at out
  · intro h s ok
    apply Classical.byContradiction
    intro disjoint
    have can := p.mono (t := outside r) (by
      intro k hs
      simp [outside]
      exact Bool.eq_false_iff.mpr (fun hr => disjoint ⟨k, hs, hr⟩)) ok
    simp [h] at can

theorem sufficient_iff (p : Rule) (r : Keys) :
    Sufficient p r ↔ p.accepts r = true :=
  ⟨fun ⟨_, sub, ok⟩ => p.mono sub ok, fun ok => ⟨r, fun _ => id, ok⟩⟩

inductive Verdict where
  | unknown | disabled | exclusive | shared | independent | insufficient
  deriving Repr, DecidableEq

/-- Unknown means no reliable rule. Disabled means no set can act.
    Independent means both sides can act separately. Insufficient means
    outsiders can act without us and we cannot act alone. -/
def classify (rule : Option Rule) (r : Keys) : Verdict :=
  match rule with
  | none => .unknown
  | some p =>
    if p.accepts r then
      if p.accepts (outside r) then .independent else .exclusive
    else if p.accepts (outside r) then .insufficient
    else if p.accepts (fun _ => true) then .shared else .disabled

theorem exclusive_iff (p : Rule) (r : Keys) :
    classify (some p) r = .exclusive ↔ Exclusive p r := by
  simp only [classify, Exclusive, necessary_iff, sufficient_iff]
  split <;> split <;> simp_all <;> split <;> simp

theorem disabled_iff (p : Rule) (r : Keys) :
    classify (some p) r = .disabled ↔ ∀ s, p.accepts s = false := by
  constructor
  · intro h s
    simp only [classify] at h
    split at h <;> split at h <;> try contradiction
    split at h <;> try contradiction
    apply Bool.eq_false_iff.mpr
    intro ok
    exact absurd (p.mono (t := fun _ => true) (fun _ _ => rfl) ok) (by assumption)
  · intro h
    simp [classify, h]

/-- The semantics of every outcome for a supplied rule. -/
def Describes (p : Rule) (r : Keys) : Verdict → Prop
  | .unknown => False
  | .disabled => ∀ s, p.accepts s = false
  | .exclusive => Exclusive p r
  | .shared => Necessary p r ∧ ¬Sufficient p r ∧ ∃ s, p.accepts s = true
  | .independent => ¬Necessary p r ∧ Sufficient p r
  | .insufficient => ¬Necessary p r ∧ ¬Sufficient p r

theorem classify_correct (p : Rule) (r : Keys) :
    Describes p r (classify (some p) r) := by
  cases h : classify (some p) r with
  | unknown => simp only [classify] at h; split at h <;> split at h <;> grind
  | disabled => exact (disabled_iff p r).mp h
  | exclusive => exact (exclusive_iff p r).mp h
  | shared =>
    simp only [classify] at h
    split at h <;> split at h <;> try contradiction
    split at h <;> try contradiction
    refine ⟨(necessary_iff p r).mpr ?_, mt (sufficient_iff p r).mp (by assumption),
      ⟨fun _ => true, by assumption⟩⟩
    simp_all
  | independent | insufficient =>
    simp only [Describes, necessary_iff, sufficient_iff]
    simp only [classify] at h
    split at h <;> split at h <;> grind

/-- A hybrid expectation is stronger than exclusivity. With both keys
    recovered, A OR B is exclusive but fails the check for A AND B. -/
def requiresEvery (p : Rule) (expected : List Key) : Bool :=
  !expected.isEmpty && expected.all (fun k => !p.accepts (fun j => j != k))

theorem requiresEvery_iff (p : Rule) (ks : List Key) :
    requiresEvery p ks = true ↔ ks ≠ [] ∧ ∀ s, p.accepts s = true → ∀ k ∈ ks, s k = true := by
  simp [requiresEvery, List.all_eq_true]
  intro _
  constructor
  · intro h
    intro s ok k hk
    cases miss : s k <;> try rfl
    have yes := p.mono (t := fun j => j != k) (by
      intro j hj
      simp
      rintro rfl
      simp [miss] at hj) ok
    simp [h k hk] at yes
  · intro h
    intro k hk
    apply Bool.eq_false_iff.mpr
    intro yes
    simpa using h _ yes k hk

def held (ks : List Key) : Keys := fun k => ks.contains k

/-- Compare behavior over *all* signing sets. This rejects A OR B and
    A AND B AND C when the user expected A AND B. Check encoding and
    signer order separately at the account layer. -/
def matchesAllOf (p : Rule) (expected : List Key) : Bool :=
  requiresEvery p expected && p.accepts (held expected)

theorem matchesAllOf_iff (p : Rule) (ks : List Key) :
    matchesAllOf p ks = true ↔ ks ≠ [] ∧ ∀ s, p.accepts s = (Rule.allOf ks).accepts s := by
  rw [matchesAllOf, Bool.and_eq_true, requiresEvery_iff]
  constructor
  · rintro ⟨⟨ne, required⟩, yes⟩
    refine ⟨ne, fun s => Bool.eq_iff_iff.mpr ?_⟩
    simp [Rule.allOf, ne, List.all_eq_true]
    exact ⟨required s, fun h => p.mono (by simpa [held] using h) yes⟩
  · rintro ⟨ne, eq⟩
    simp [eq, Rule.allOf, ne, held, List.all_eq_true]

/-- Unavailable information about any route to change the rules prevents
    a positive conclusion. A known disabled route is harmless here. -/
structure Actions where
  spend : Option Rule
  rotate : Option Rule
  recover : Option Rule
  upgrade : Option Rule

def guarded (r : Keys) : Option Rule → Bool
  | none => false
  | some p => !p.accepts (outside r)

def checkActions (a : Actions) (r : Keys) : Bool :=
  decide (classify a.spend r = .exclusive) &&
    [a.rotate, a.recover, a.upgrade].all (guarded r)

theorem actions_iff (a : Actions) (r : Keys) :
    checkActions a r = true ↔
      (∃ p, a.spend = some p ∧ Exclusive p r) ∧
      ∀ opt ∈ [a.rotate, a.recover, a.upgrade], ∃ p, opt = some p ∧ Necessary p r := by
  simp only [checkActions, Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true]
  apply and_congr
  · cases a.spend <;> simp [classify_none, exclusive_iff]
  · apply forall_congr'
    intro opt
    cases opt <;> simp [guarded, necessary_iff]
where
  classify_none : classify none r = .unknown := rfl

/-- The expected all-of rule is independent of which keys were recovered.
    A positive result pertains only to the supplied rules at this state. -/
def checkPolicy (a : Actions) (r : Keys) (expected : Option (List Key)) : Bool :=
  checkActions a r && match expected, a.spend with
    | none, _ => true
    | some ks, some p => matchesAllOf p ks
    | some _, none => false

theorem walletPolicy_iff (a : Actions) (r : Keys) (expected : Option (List Key)) :
    checkPolicy a r expected = true ↔
      (∃ p, a.spend = some p ∧ Exclusive p r ∧
        ∀ ks, expected = some ks → ks ≠ [] ∧ ∀ s, p.accepts s = (Rule.allOf ks).accepts s) ∧
      ∀ opt ∈ [a.rotate, a.recover, a.upgrade], ∃ p, opt = some p ∧ Necessary p r := by
  unfold checkPolicy
  rw [Bool.and_eq_true, actions_iff]
  cases h : a.spend <;> cases expected <;> simp_all [matchesAllOf_iff, and_assoc, and_left_comm, and_comm]

end Auth.Recovery
