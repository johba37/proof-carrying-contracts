import Vault
import Authorization.Recovery

/- The checker uses only the measured code and two public addresses.
   The owner parameter may come from an untrusted source. -/
namespace Sweep
open Ethereum Ethereum.EVM Auth Auth.Recovery
set_option maxHeartbeats 2400000
set_option maxRecDepth 8192

-- Local credential tag 1 denotes direct CALLER identity, not a signature check.
def callerKey (a : AccountAddress) : Key := ⟨1,a.val⟩

def actions (o : AccountAddress) : Actions :=
  ⟨some (Rule.allOf [callerKey o]), some Rule.disabled, some Rule.disabled, some Rule.disabled⟩

def check (code : ByteArray) (owner recovered : AccountAddress) : Bool :=
  decide (Layout code owner) &&
    checkPolicy (actions owner) (held [callerKey recovered]) (some [callerKey recovered])

theorem check_iff (code : ByteArray) (owner recovered : AccountAddress) :
    check code owner recovered = true ↔ Layout code owner ∧ owner = recovered := by
  by_cases same : owner = recovered
  · subst recovered
    simp [check, checkPolicy, checkActions, guarded, actions, Rule.disabled, classify,
      Rule.allOf, held, outside, matchesAllOf, requiresEvery]
  · have ne : callerKey owner ≠ callerKey recovered := by
      intro h
      exact same (Fin.ext (congrArg Key.commitment h))
    simp [check, checkPolicy, checkActions, guarded, actions, Rule.disabled, classify,
      Rule.allOf, held, outside, ne, same]

theorem changed {σ : AccountMap} {vault owner : AccountAddress} {v o : Account}
    (present : σ.get? vault = some v) (funded : v.balance ≠ ⟨0⟩) :
    paid σ vault owner v o ≠ σ := by
  intro eq
  have h : (paid σ vault owner v o)[vault]? = some v := by rw [eq]; exact present
  simp [paid] at h
  exact funded (congrArg (fun x : Account => x.balance) h.symm)

/-- Even in a static call, in the creation transaction, or if the payee
    does not yet exist, a different caller cannot change the entry state. -/
theorem noBypass {σ σ' : AccountMap} {A A' : Substate} {I : ExecutionEnv}
    {g g' : UInt256} {out : ByteArray} {owner recovered : AccountAddress}
    (ok : check I.code owner recovered = true) (other : I.source ≠ recovered)
    (run : Ξ .prague σ g A I = .ok (.success (σ',g',A') out)) :
    σ' = σ ∧ A' = A := by
  obtain ⟨layout, rfl⟩ := (check_iff ..).mp ok
  refine enter (P := fun post sub => post = σ ∧ sub = A) run ?_
  intro m
  exact dispatch layout (fun h => (other h).elim) (fun _ => ⟨rfl,rfl⟩)

/-- The measured account really supplies the code on a direct call.
    A 30-byte layout cannot be a 23-byte EIP-7702 delegation. -/
theorem selected {v : Account} {σ : AccountMap} {target owner : AccountAddress}
    (layout : Layout v.code owner) (ordinary : target ∉ π .prague)
    (vault : σ.get? target = some v) :
    toExecute .prague σ target = .Code v.code := by
  have plain : delegationTarget? v.code = none := by
    simp [delegationTarget?, layout.1]
  change σ[target]? = some v at vault
  simp [toExecute, ordinary, vault, delegatedCode, plain]
  rfl

/-- The spend rule checked by the wallet agrees with a change of account
    state under actual EVMLean execution. The only possible change is the
    exact two-account payment, for the recovered caller. -/
theorem wallet {σ σ' : AccountMap} {A A' : Substate} {I : ExecutionEnv}
    {v o : Account} {g g' : UInt256} {out : ByteArray} {owner recovered : AccountAddress}
    (ok : check v.code owner recovered = true)
    (ordinary : I.codeOwner ∉ π .prague)
    (direct : toExecute .prague σ I.codeOwner = .Code I.code)
    (prior : A.createdAccounts.contains I.codeOwner = false)
    (diff : owner ≠ I.codeOwner)
    (vault : σ.get? I.codeOwner = some v) (payee : σ.get? owner = some o)
    (funded : v.balance ≠ ⟨0⟩)
    (run : Ξ .prague σ g A I = .ok (.success (σ',g',A') out)) :
    (σ' ≠ σ ↔ (Rule.allOf [callerKey recovered]).accepts (held [callerKey I.source]) = true) ∧
    (I.source = recovered → σ' = paid σ I.codeOwner recovered v o ∧ A' = touched A recovered) ∧
    (I.source ≠ recovered → σ' = σ ∧ A' = A) := by
  obtain ⟨layout, rfl⟩ := (check_iff ..).mp ok
  have same : (Rule.allOf [callerKey owner]).accepts (held [callerKey I.source]) = true ↔
      I.source = owner := by
    simp [Rule.allOf, held, callerKey, Fin.ext_iff, eq_comm]
  rw [same]
  rw [selected layout ordinary vault] at direct
  injection direct with code
  rw [code] at layout
  rcases exactPost layout prior diff vault payee run with ⟨yes,rfl,rfl⟩ | ⟨no,rfl,rfl⟩
  · exact ⟨iff_of_true (changed vault funded) yes, fun _ => ⟨rfl,rfl⟩, fun h => (h yes).elim⟩
  · exact ⟨iff_of_false (fun h => h rfl) no, fun h => (no h).elim, fun _ => ⟨rfl,rfl⟩⟩

#print axioms check_iff
#print axioms noBypass
#print axioms wallet
end Sweep
