/- Trusted statement template. Only the solution must fill these holes. -/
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
    check code owner recovered = true ↔ Layout code owner ∧ owner = recovered := by sorry

theorem noBypass {σ σ' : AccountMap} {A A' : Substate} {I : ExecutionEnv}
    {g g' : UInt256} {out : ByteArray} {owner recovered : AccountAddress}
    (ok : check I.code owner recovered = true) (other : I.source ≠ recovered)
    (run : Ξ .prague σ g A I = .ok (.success (σ',g',A') out)) :
    σ' = σ ∧ A' = A := by sorry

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
    (I.source ≠ recovered → σ' = σ ∧ A' = A) := by sorry

end Sweep
