import Lean.Environment
import Lean.Util.Sorry
import ExitModel

/- Offline producer. Close the proof over the selected budget, inline every
   producer-only definition and lemma, and preserve sharing via back references.
   Binder names and pretty-printing metadata have no kernel significance. -/
open Lean

structure Table where
  ids : Std.HashMap Expr Nat := {}
  rows : Array String := #[]

abbrev Pack := StateT Table IO

partial def pack (base producer : Environment) (e : Expr) : Pack Nat := do
  if let some i := (← get).ids[e]? then return i
  let sub := pack base producer
  let row ← match e with
    | .app f x => pure s!"a {← sub f} {← sub x}"
    | .lam _ t b _ => pure s!"l {← sub t} {← sub b}"
    | .forallE _ t b _ => pure s!"p {← sub t} {← sub b}"
    | .letE _ t v b _ => pure s!"d {← sub t} {← sub v} {← sub b}"
    | .bvar i => pure s!"b {i}"
    | .lit (.natVal n) => pure s!"n {n}"
    | .proj n i x => pure s!"j {n.toString false} {i} {← sub x}"
    | .mdata _ x => return ← sub x
    | .sort u =>
      let some i := u.toNat | throw <| IO.userError "unresolved universe"
      pure s!"s {i}"
    | .const n us =>
      if !base.contains n then
        let some info := producer.find? n | throw <| IO.userError s!"missing {n}"
        let some body := info.value? (allowOpaque := true) | throw <| IO.userError s!"missing body {n}"
        if body.hasSorry then throw <| IO.userError s!"unfinished proof in {n}: sorry is forbidden"
        let i ← sub (body.instantiateLevelParams info.levelParams us)
        modify fun t => {t with ids := t.ids.insert e i}
        return i
      let mut row := s!"c {n.toString false}"
      for u in us do
        let some i := u.toNat | throw <| IO.userError "unresolved universe"
        row := row ++ s!" {i}"
      pure row
    | _ => throw <| IO.userError s!"unsupported term {e}"
  let t ← get
  let i := t.rows.size
  set (⟨t.ids.insert e i, t.rows.push row⟩ : Table)
  return i

-- Only the original local demo needs to select and specialize a bundled theorem.
private def bundled (env : Environment) (code : Demo.Code) (secs : Nat) :
    IO (String × Expr) := do
  let bytes := mkApp2 (mkConst `Demo.Code.mk) (mkNatLit code.size) (mkNatLit code.bytes)
  let matchesCode := fun n => (env.find? n).bind (·.value?) == some bytes
  let delayed := matchesCode `Exit.delayed
  let (sign, name) ← if delayed then
      pure <| if secs ≥ 172800 then ("PASS", `Exit.delayed_pass) else ("FAIL", `Exit.delayed_fail)
    else if matchesCode `Exit.immediate then pure ("PASS", `Exit.immediate_pass)
    else if matchesCode `Exit.veto then pure ("FAIL", `Exit.veto_fail)
    else throw <| IO.userError "no producer proof for this runtime"
  let budget := mkApp2 (mkConst `BitVec.ofNat) (mkRawNatLit 256) (mkRawNatLit secs)
  let proof := mkApp (mkConst name) budget
  let proof := if delayed then mkApp proof (mkApp2 (mkConst `Eq.refl [1]) (mkConst `Bool) (mkConst `Bool.true)) else proof
  return (sign, proof)

-- A developer supplies one closed theorem in a locally compiled Proof module.
private def certificate (env : Environment) : IO (String × Expr) := do
  let some (.thmInfo info) := env.find? `certificate
    | throw <| IO.userError "expected theorem certificate"
  let target := mkApp2 (mkConst `Exit.Policy) (mkConst `Target.runtime) (mkConst `Target.budget)
  let negative := info.type.isAppOf `Not
  let goal := if negative then mkApp (mkConst `Not) target else target
  unless info.levelParams.isEmpty && (Kernel.isDefEq env {} info.type goal).toOption == some true do
    throw <| IO.userError "expected Exit.Policy Target.runtime Target.budget or its negation"
  return (if negative then "FAIL" else "PASS", mkConst `certificate)

def produce (args : List String) : IO Unit := do
  let external := args.head? == some "certificate"
  let [hours, runtime, path] := if external then args.drop 1 else args
    | throw <| IO.userError "expected HOURS runtime.hex evidence.pcc"
  let some h := hours.toNat? | throw <| IO.userError "invalid hours"
  let secs := h * 3600
  unless secs < 2^256 do throw <| IO.userError "invalid hours"
  let code := Demo.parse (← Demo.readSmall runtime)
  if code.size == 0 then throw <| IO.userError "invalid runtime"
  let base ← importModules #[{module := `ExitModel}] {}
  let env ← importModules #[{module := if external then `Proof else `Exit}] {}
  let (sign, proof) ← if external then certificate env else bundled env code secs
  let (_, t) ← (pack base env proof).run {}
  IO.FS.writeFile path (String.intercalate "\n" (s!"exit-v1 {sign} {secs} {code.size} {code.bytes}" :: t.rows.toList) ++ "\n")

def main (args : List String) : IO Unit := do
  initSearchPath (← findSysroot)
  produce args
