import Lean.Environment
import Lean.Util.FoldConsts
import ExitModel

/- The only untrusted inputs are runtime bytes and a backwards-referencing
   expression table. No source, declaration, tactic, or module comes from it. -/
open Lean

def nat (s : String) : Option Nat := do
  let n ← s.toNat?
  guard (toString n == s)
  return n

def small (s : String) : Option Nat := do
  let n ← nat s
  guard (n ≤ 8)
  return n

def decode (rows : List String) : Option Expr := do
  guard (rows.length ≤ 16384)
  let mut terms : Array Expr := #[]
  for row in rows do
    guard (row.utf8ByteSize ≤ 1300)
    let ref := fun i => (nat i).bind (fun j => terms[j]?)
    let term ← match row.splitOn " " with
      | ["a", f, x] => pure <| mkApp (← ref f) (← ref x)
      | ["l", t, b] => pure <| mkLambda .anonymous .default (← ref t) (← ref b)
      | ["p", t, b] => pure <| mkForall .anonymous .default (← ref t) (← ref b)
      | ["d", t, v, b] => pure <| mkLet .anonymous (← ref t) (← ref v) (← ref b)
      | ["b", i] =>
        let j ← nat i
        guard (j ≤ 16384)
        pure <| mkBVar j
      | ["n", n] => pure <| mkRawNatLit (← nat n)
      | ["s", i] => pure <| mkSort (Level.ofNat (← small i))
      | ["j", n, i, x] => pure <| mkProj n.toName (← small i) (← ref x)
      | "c" :: n :: us =>
        guard (us.length ≤ 8)
        pure <| mkConst n.toName (← us.mapM fun i => do pure <| Level.ofNat (← small i))
      | _ => none
    terms := terms.push term
  terms.back?

-- Inspect the entire dependency closure, including helper theorem bodies.
partial def audit (env : Kernel.Environment) (n : Name) : StateT NameSet IO Unit := do
  if (← get).contains n then return
  modify (·.insert n)
  let some ci := env.find? n | throw <| IO.userError s!"missing constant {n}"
  if ci.isUnsafe || ci.isPartial then throw <| IO.userError s!"unsafe constant {n}"
  if ci matches .axiomInfo .. then
    unless [`propext, `Classical.choice, `Quot.sound].contains n do
      throw <| IO.userError s!"forbidden axiom {n}"
  for dep in ci.getUsedConstantsAsSet do audit env dep

def verify (args : List String) : IO Unit := do
  let [hours, runtime, path] := args | throw <| IO.userError "expected HOURS runtime.hex evidence.pcc"
  let some h := hours.toNat? | throw <| IO.userError "invalid hours"
  let secs := h * 3600
  unless secs < 2^256 do throw <| IO.userError "invalid hours"
  let code := Demo.parse (← Demo.readSmall runtime)
  if code.size == 0 then throw <| IO.userError "invalid runtime"
  let data ← IO.FS.withFile path .read fun handle => handle.read 262145
  let some text := String.fromUTF8? data | throw <| IO.userError "invalid proof encoding"
  unless data.size ≤ 262144 && text.endsWith "\n" do throw <| IO.userError "invalid proof size or terminator"
  let header :: rows := (text.dropEnd 1).toString.splitOn "\n" | throw <| IO.userError "empty proof"
  -- Reject mismatched inputs cheaply. The kernel goal below uses only wallet inputs.
  let pass := header == s!"exit-v1 PASS {secs} {code.size} {code.bytes}"
  unless pass || header == s!"exit-v1 FAIL {secs} {code.size} {code.bytes}" do throw <| IO.userError "invalid proof header"
  let some proof := decode rows | throw <| IO.userError "invalid expression table"
  let env := (← importModules #[{module := `ExitModel}] {}).toKernelEnv
  let bytes := mkApp2 (mkConst `Demo.Code.mk) (mkRawNatLit code.size) (mkRawNatLit code.bytes)
  let budget := mkApp2 (mkConst `BitVec.ofNat) (mkRawNatLit 256) (mkRawNatLit secs)
  let policy := mkApp2 (mkConst `Exit.Policy) bytes budget
  let goal := if pass then policy else mkApp (mkConst `Not) policy
  let decl := Declaration.thmDecl {name := `Wallet.answer, levelParams := [], type := goal, value := proof}
  let .ok checked := env.addDeclCore 5000000 8192 decl none
    | throw <| IO.userError "kernel rejected proof"
  discard <| (audit checked `Wallet.answer).run {}
  IO.println (if pass then "PASS" else "FAIL")

def main (args : List String) : IO Unit := do
  initSearchPath (← findSysroot)
  verify args
