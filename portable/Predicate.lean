import Lean.Environment
import Lean.Util.FoldConsts
import Bytecode

/- The only untrusted inputs are runtime bytes and a backwards-referencing
   expression table. No source, declaration, tactic, or module comes from it. -/
open Lean
namespace PCC

-- Portable contracts use the EIP-170 bound. Count the original hex digits
-- separately so that leading zero bytes are part of the checked target.
def maxRuntimeBytes := 24576

def readRuntime (path : String) : IO Demo.Code := do
  let limit := 2 * maxRuntimeBytes + 4  -- optional 0x and CRLF
  let data ← IO.FS.withFile path .read fun handle => handle.read (limit + 1).toUSize
  if data.size > limit then throw <| IO.userError "runtime file too large"
  let some text := String.fromUTF8? data | throw <| IO.userError "invalid UTF-8 runtime"
  let hex := (text.trimAscii.dropPrefix "0x").toString
  let n := hex.utf8ByteSize
  unless n > 0 && n ≤ 2 * maxRuntimeBytes && n % 2 == 0 do
    throw <| IO.userError "expected 1–24576 bytes of runtime hex"
  let mut value := 0
  for c in hex do
    unless c.isHexDigit do throw <| IO.userError "invalid runtime hex"
    let digit := if c.isDigit then c.toNat - 48 else c.toLower.toNat - 87
    value := value * 16 + digit
  return ⟨n / 2, value⟩

-- The generated Target module and independent verifier use the same decoder.
elab "runtimeCode%" : term => do
  let code ← readRuntime "runtime.hex"
  return mkApp2 (mkConst `Demo.Code.mk) (mkNatLit code.size) (mkNatLit code.bytes)

def nat (s : String) : Option Nat := do
  let n ← s.toNat?
  guard (toString n == s)
  return n

def small (s : String) : Option Nat := do
  let n ← nat s
  guard (n ≤ 8)
  return n

def decode (rows : List String) (runtime : Option Nat := none) : Option (Array Expr) := do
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
      -- Only the proof decoder supplies this runtime. Predicates are closed.
      | ["r"] => pure <| mkRawNatLit (← runtime)
      | ["n", n] => pure <| mkRawNatLit (← nat n)
      | ["s", i] => pure <| mkSort (Level.ofNat (← small i))
      | ["j", n, i, x] => pure <| mkProj n.toName (← small i) (← ref x)
      | "c" :: n :: us =>
        guard (us.length ≤ 8)
        pure <| mkConst n.toName (← us.mapM fun i => do pure <| Level.ofNat (← small i))
      | _ => none
    terms := terms.push term
  return terms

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

def readTable (path : String) : IO (String × List String) := do
  let data ← IO.FS.withFile path .read fun handle => handle.read 262145
  let some text := String.fromUTF8? data | throw <| IO.userError "invalid UTF-8 table"
  unless data.size ≤ 262144 && text.endsWith "\n" do
    throw <| IO.userError "invalid table size or terminator"
  let header :: rows := (text.dropEnd 1).toString.splitOn "\n" | throw <| IO.userError "empty table"
  return (header, rows)

def bindInputs (count : Nat) (body : Expr) : Expr :=
  (List.range count).foldl (fun t _ => mkForall .anonymous .default (mkConst `Nat) t) body

def predicateType (count : Nat) :=
  mkForall .anonymous .default (mkConst `Demo.Code) (bindInputs count (mkSort .zero))

-- A linked implementation occupies one source but contributes two arguments.
-- Its size and bytes are supplied by the kernel instantiation, never by a user.
structure Inputs where
  codes : Nat
  count : Nat  -- remaining uint256 arguments

def Inputs.arity (inputs : Inputs) : Nat := inputs.count + 2 * inputs.codes

def inputShape (header : String) : IO Inputs := do
  let "predicate-v1" :: names := header.splitOn " " | throw <| IO.userError "invalid predicate header"
  let codes := names.takeWhile (·.startsWith "code:")
  let scalars := names.drop codes.length
  unless names.length ≤ 8 &&
      scalars.all (fun n => !n.isEmpty && !n.startsWith "code:") do
    throw <| IO.userError "code:SLOT inputs must precede scalar inputs"
  for name in codes do
    let slots := (name.drop 5).toString.splitOn "/"
    unless slots.length ≤ 8 do throw <| IO.userError "code path too long"
    for slot in slots do
      unless slot.utf8ByteSize ≤ 78 && (nat slot).any (· < 2^256) do
        throw <| IO.userError "invalid code slot"
  return ⟨codes.length, scalars.length⟩

-- All indexes are canonical decimals. A premise names its own runtime first,
-- followed by its code inputs, all relative to the parent theorem.
def indices (field : String) (limit length : Nat) : IO (List Nat) := do
  let fields := field.splitOn ","
  unless !fields.isEmpty && fields.length ≤ length do throw <| IO.userError "invalid index list"
  fields.mapM fun text => do
    unless text.utf8ByteSize ≤ 2 do throw <| IO.userError "invalid index"
    let some i := nat text | throw <| IO.userError "invalid index"
    unless i < limit do throw <| IO.userError "out-of-range index"
    return i

def premiseIndices (refs : List String) (codes : Nat) : IO (List (List Nat)) := do
  unless !refs.isEmpty && refs.length ≤ 8 do throw <| IO.userError "expected 1–8 premises"
  refs.mapM fun ref => do
    let [field, cid] := ref.splitOn ":" | throw <| IO.userError "invalid premise reference"
    -- The wrapper verifies CIDs against the exact predicate tables.
    unless cid.utf8ByteSize == 59 do throw <| IO.userError "invalid premise CID"
    let ids ← indices field (1 + codes) 9
    unless ids.eraseDups == ids do throw <| IO.userError "repeated code index"
    return ids

def selectIndices {α : Type} (items : Array α) (ids : List Nat) : IO (List α) :=
  ids.mapM fun i => do
    let some item := items[i]? | throw <| IO.userError "unknown index"
    return item

-- The certificate proves the evaluator correct for ALL values, in the order
-- committed by the predicate. No observation from a publisher enters the goal.
def evaluationGoal (policy evaluator : Expr) (count : Nat) : Expr :=
  let args := ((List.range count).reverse.map mkBVar).toArray
  let result := mkApp3 (mkConst `Eq [.succ .zero]) (mkConst `Bool)
    (mkAppN evaluator args) (mkConst `Bool.true)
  bindInputs count (mkApp2 (mkConst `Iff) (mkAppN (policy.liftLooseBVars 0 count) args) result)

-- Apply the selected runtime, then each additional code's exact size and bytes.
def applyCodes (rule : Expr) (codes : List Expr) : IO Expr := do
  let runtime :: others := codes | throw <| IO.userError "missing runtime"
  return others.foldl (fun policy impl =>
    mkApp2 policy (mkApp (mkConst `Demo.Code.size) impl) (mkApp (mkConst `Demo.Code.bytes) impl))
    (mkApp rule runtime)

def conclusion (policy : Expr) (evaluator : Option Expr) (count : Nat) : Expr :=
  match evaluator with
  | none => policy
  | some f => evaluationGoal policy f count

-- Quantify over all code inputs, then all premise proofs in header order.
-- The conclusion is direct for a static rule, or an equivalence for all scalars.
def linkGoal (rule runtime : Expr) (inputs : Inputs) (premises : List Expr)
    (refs : List (List Nat)) (evaluator : Option Expr) : IO Expr := do
  unless premises.length == refs.length do throw <| IO.userError "wrong number of premises"
  let vars := (List.range inputs.codes).reverse.map mkBVar
  let codes := runtime :: vars
  let hypotheses ← (premises.zip refs).mapM fun (p, ids) => do
    applyCodes p (← selectIndices codes.toArray ids)
  let goal := conclusion (← applyCodes rule codes) evaluator inputs.count
  let body := hypotheses.foldr (fun h g =>
    mkForall .anonymous .default h (g.liftLooseBVars 0 1)) goal
  return vars.foldr (fun _ g => mkForall .anonymous .default (mkConst `Demo.Code) g) body

-- No declaration from the author enters this environment. Only kernel-checked
-- terms over the installed model can become predicates.
def readPredicate (env : Kernel.Environment) (path : String) : IO (Expr × Inputs) := do
  let (header, rows) ← readTable path
  let inputs ← inputShape header
  let some body := (decode rows).bind (·.back?) | throw <| IO.userError "invalid predicate table"
  let decl := Declaration.defnDecl {
    name := `Wallet.predicate, levelParams := [], type := predicateType inputs.arity,
    value := body, hints := .abbrev, safety := .safe }
  let .ok checked := env.addDeclCore 5000000 8192 decl none
    | throw <| IO.userError "kernel rejected predicate"
  discard <| (audit checked `Wallet.predicate).run {}
  return (body, inputs)

def readPremise (env : Kernel.Environment) (path : String) : IO (Expr × Inputs) := do
  let (rule, inputs) ← readPredicate env path
  unless inputs.count == 0 do throw <| IO.userError "premises cannot have scalar inputs"
  return (rule, inputs)

-- Used only in the fixed local Target.lean supplied by the developer tool.
elab "predicate%" : term => do
  let (header, _) ← readTable "predicate.expr"
  let model := if (← inputShape header).codes > 0 then `Bytecode else `ExitModel
  let base ← importModules #[{module := model}] {}
  return (← readPredicate base.toKernelEnv "predicate.expr").1

elab "premise% " n:num : term => do
  unless n.getNat < 8 do throwError "expected a premise index from 0 to 7"
  let base ← importModules #[{module := `Bytecode}] {}
  return (← readPremise base.toKernelEnv s!"p{n.getNat}.expr").1

end PCC
