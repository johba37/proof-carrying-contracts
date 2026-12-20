import Std

/- Authorization of a single protected decision. No cryptographic or EVM axioms.
   A key is a verifier plus a key commitment. Request IDs stand for full,
   domain-separated statements. See README for the required bindings. -/
namespace Auth

structure Key where
  verifier : Nat
  commitment : Nat
  deriving DecidableEq, Repr

inductive Action where
  | execute (nonce target wei dataHash : Nat)
  | rotate (nonce next : Nat)
  | frame (txHash scope : Nat)
  | replace (txHash : Nat) (next : List Key)
  | install (implementation target initHash deadline : Nat)
  | migrate (txHash target initHash : Nat)
  | replaceAndMigrate (txHash : Nat) (next : List Key) (target initHash : Nat)
  deriving DecidableEq, Repr

structure Request where
  chain : Nat
  account : Nat
  action : Action
  deriving DecidableEq, Repr

/-- Independent specification. Approval is about the exact request, including
    account and chain. It is not a flag from an untrusted manifest. -/
abbrev Approved := Key → Request → Prop

def Authorized (keys : List Key) (r : Request) (a : Approved) : Prop :=
  keys ≠ [] ∧ ∀ k ∈ keys, a k r

/-- The actual check takes the *entire* effective list and an independently
    selected ordered policy. A membership test is insufficient. -/
def matchesPolicy (expected current : List Key) : Bool :=
  !expected.isEmpty && decide (current = expected) && expected.all
    (fun k => k.verifier != 0 && k.commitment != 0) && decide expected.Nodup

theorem matches_exact {expected current} (ok : matchesPolicy expected current = true) :
    current = expected ∧ expected ≠ [] ∧ expected.Nodup := by
  simp [matchesPolicy] at ok
  exact ⟨ok.1.1.2, ok.1.1.1, ok.2⟩

/-- Common interface for proofs about any account, including future ones. -/
def RequiresAll {S : Type} (policy : S → List Key)
    (allows : S → Request → Prop) (a : Approved) : Prop :=
  ∀ s r, allows s r → Authorized (policy s) r a

theorem wallet {S : Type} {policy : S → List Key} {allows : S → Request → Prop}
    {a : Approved} (proof : RequiresAll policy allows a)
    {s : S} {expected : List Key} (check : matchesPolicy expected (policy s) = true) :
    ∀ r, allows s r → Authorized expected r a := by
  intro r h
  rw [← (matches_exact check).1]
  exact proof s r h

/-- Phishing counterexample. One independently executable path missing even
    one required approval precludes a certificate, even if ordinary calls work. -/
theorem bypass {S : Type} {policy : S → List Key} {allows : S → Request → Prop}
    {a : Approved} {s : S} {k r} (required : k ∈ policy s)
    (canRun : allows s r) (missing : ¬ a k r) : ¬ RequiresAll policy allows a :=
  fun proof => missing ((proof s r canRun).2 k required)

-- Staticcall result, including exact ABI size and the first word.
structure Reply where
  success : Bool
  size : Nat
  word : Nat

def accepted (magic : Nat) (reply : Reply) : Bool :=
  reply.success && reply.size == 32 && reply.word == magic

theorem strictReturn {magic out} (h : accepted magic out = true) :
    out.success = true ∧ out.size = 32 ∧ out.word = magic := by
  simp [accepted, and_assoc] at h
  exact h

namespace Direct

structure State where
  current : Nat
  nonce : Nat
  used : List Nat
  entered : Bool

def key (s : State) : Key := ⟨0x8499, s.current⟩
def policy (s : State) := [key s]

structure Envelope where
  size : Nat
  publicKeyHash : Nat
  signature : Nat

abbrev Verify := Nat → Request → Nat → Reply

def valid (v : Verify) (s : State) (r : Request) (e : Envelope) : Bool :=
  e.size == 1952 + 3309 && e.publicKeyHash == s.current &&
    accepted 1 (v e.publicKeyHash r e.signature)

/-- Successful committed effects. A reverted external call has no committed step. -/
def step (v : Verify) (s : State) (r : Request) (e : Envelope) : Option State := do
  guard (!s.entered && s.nonce < 2^256 - 1 && valid v s r e)
  let advanced := {s with nonce := s.nonce + 1}
  match r.action with
  | .execute n _ _ _ =>
    guard (n == s.nonce)
    return advanced
  | .rotate n k =>
    guard (n == s.nonce && k != 0 && !s.used.contains k)
    return { advanced with current := k, used := k :: s.used }
  | _ => none

def allows (v : Verify) (s : State) (r : Request) := ∃ e t, step v s r e = some t

theorem authorization (v : Verify) (a : Approved)
    (sound : ∀ k r sig, accepted 1 (v k r sig) = true → a ⟨0x8499,k⟩ r) :
    RequiresAll policy (allows v) a := by
  rintro s r ⟨e, t, h⟩
  have good : valid v s r e = true := by
    cases bad : valid v s r e with
    | true => rfl
    | false =>
      simp [step, guard, bad, Option.bind_eq_some_iff] at h
  simp only [valid, Bool.and_eq_true_iff, beq_iff_eq] at good
  rw [good.1.2] at good
  exact ⟨by simp [policy], by simpa [policy, key] using sound _ r e.signature good.2⟩

theorem advances {v s r e t} (ok : step v s r e = some t) :
    t.nonce = s.nonce + 1 ∧
    (match r.action with
     | .execute n _ _ _ => n = s.nonce ∧ t.current = s.current
     | .rotate n k => n = s.nonce ∧ k ≠ 0 ∧ k ∉ s.used ∧ t.current = k ∧ k ∈ t.used
     | _ => False) := by
  cases h : r.action <;> simp [step, h, guard, Option.bind_eq_some_iff] at ok ⊢ <;>
    grind

theorem noReplay {v s r e t} (ok : step v s r e = some t) (other : Envelope) :
    step v t r other = none := by
  cases h : step v t r other with
  | none => rfl
  | some u =>
    have first := advances ok
    have second := advances h
    cases hr : r.action <;> simp [hr] at first second <;> omega
end Direct

namespace Boot

/-- Ordered signature framing in SignerValidation.sol. Two big-endian
    length bytes per signer. No truncation or ignored suffix. -/
abbrev Verify := Key → Request → List UInt8 → Reply
def magic : Nat := 0x024ad318 * 2^224

def scan (v : Verify) (r : Request) : List Key → List UInt8 → Bool
  | [], bytes => bytes.isEmpty
  | k :: ks, hi :: lo :: tail =>
    let len := hi.toNat * 256 + lo.toNat
    len ≤ tail.length && accepted magic (v k r (tail.take len)) &&
      scan v r ks (tail.drop len)
  | _ :: _, _ => false

def signed (v : Verify) (r : Request) (ks : List Key) (bytes : List UInt8) : Bool :=
  !ks.isEmpty && scan v r ks bytes

theorem ordered (v : Verify) (a : Approved)
    (sound : ∀ k r sig, accepted magic (v k r sig) = true → a k r)
    (r : Request) (ks : List Key) (bytes : List UInt8)
    (ok : scan v r ks bytes = true) : ∀ k ∈ ks, a k r := by
  induction ks generalizing bytes with
  | nil => simp
  | cons k ks ih =>
    match bytes with
    | [] | [_] => simp [scan] at ok
    | hi :: lo :: rest =>
      simp only [scan, Bool.and_eq_true_iff] at ok
      exact List.forall_mem_cons.mpr ⟨sound _ _ _ ok.1.2, ih _ ok.2⟩

structure State where
  current : List Key
  updateNonce : Nat
  implementation : Nat
  now : Nat

/-- Native proof claims are checked on a supported chain against the correct
    verifier, mapped key and transaction or migration digest. -/
abbrev Claims := Key → Request → Bool

def claims (has : Claims) (ks : List Key) (r : Request) : Bool :=
  !ks.isEmpty && ks.all (fun k => has k r)

def frame (has : Claims) (s : State) (r : Request) : Bool :=
  match r.action with
  | .frame _ scope => scope != 0 && claims has s.current r
  | .replace _ next | .replaceAndMigrate _ next _ _ =>
    claims has s.current r && claims has next r
  | _ => false

/-- Initialized, nondelegated bootloader proxy. 'self' is the provenance
    of a self-dispatched migration, not an ordinary caller's assertion. -/
structure Environment where
  verify : Verify
  has : Claims
  self : State → Request → Prop

def allows (env : Environment) (s : State) (r : Request) : Prop :=
  frame env.has s r = true ∨
  (match r.action with
   | .install impl _ _ deadline =>
     s.updateNonce = 0 ∧ impl = s.implementation ∧ s.now ≤ deadline ∧
     ((∃ bytes, signed env.verify r s.current bytes = true) ∨ claims env.has s.current r = true)
   | .migrate .. => s.current ≠ [] ∧ env.self s r
   | _ => False)

theorem authorization (env : Environment) (a : Approved)
    (verifier : ∀ k r sig, accepted magic (env.verify k r sig) = true → a k r)
    (native : ∀ k r, env.has k r = true → a k r)
    -- The bare proxy migrate method only checks the caller. For the
    -- native transaction route we separately require provenance from a
    -- verified Frame. Relayed initial migrations use the install case.
    (selfBound : ∀ s r, env.self s r → claims env.has s.current r = true) :
    RequiresAll State.current (allows env) a := by
  intro s r ok
  have viaClaims (h : claims env.has s.current r = true) : Authorized s.current r a := by
    simp [claims, List.all_eq_true] at h
    exact ⟨h.1, fun k hk => native k r (h.2 k hk)⟩
  rcases ok with f | other
  · apply viaClaims
    unfold frame at f
    split at f <;> grind
  · split at other
    · rcases other with ⟨_, _, _, ⟨bytes, sig⟩ | cl⟩
      · simp [signed] at sig
        exact ⟨sig.1, ordered env.verify a verifier r s.current bytes sig.2⟩
      · exact viaClaims cl
    · exact viaClaims (selfBound _ _ other.2)
    · contradiction

/-- Empty proxy storage is special. Only an address-bound list can be installed.
    The separate uniqueness premise concerns this factory and address, across
    all deployment nonces. -/
def initProxy (predict : List Key → Nat → Nat) (addr : Nat) (current proposed : List Key)
    (index : Nat) : Option (List Key) := do
  guard (!proposed.isEmpty && predict proposed index == addr)
  return if current.isEmpty then proposed else current

theorem initialization {predict addr committed proposed index result}
    (binding : ∀ ks i, predict ks i = addr → ks = committed)
    (ok : initProxy predict addr [] proposed index = some result) :
    result = committed ∧ result ≠ [] := by
  simp [initProxy, guard, Option.bind_eq_some_iff] at ok
  grind

end Boot
end Auth
