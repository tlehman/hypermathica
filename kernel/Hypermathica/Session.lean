/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

public import Mathlib
public import Hypermathica.View
public import Hypermathica.Tex
public import Hypermathica.Table
public meta import Lean
public meta import Mathlib
public meta import Hypermathica.View
public meta import Hypermathica.Tex
public meta import Hypermathica.Table

/-!
# Symbols and definitions of a notebook

    symbols a b c d : ℤ
    A := [a b; c d]
    A := [a b; c d] in SL(2, ℤ)

* `symbols` declares variables. A symbol is a Lean `variable`, so whatever is proved about it is
  proved for all of its values.
* `A := t` names a term. The name may depend on symbols: `A` is a function of `a b c d`, written
  without its arguments, and it can be given a new meaning in a later cell.
* `A := t in S` puts it in a structure with a condition. For `SL(n, R)` the condition is that the
  determinant is 1, and it is assumed as `hA`: a hypothesis on the symbols, not an axiom.
* `[a b; c d]` is a matrix with entries separated by spaces and rows by semicolons.
-/

public meta section

namespace Hypermathica

open Lean Elab Command Term Meta

/-! ## Matrices -/

declare_syntax_cat matEntry
syntax:max term:max : matEntry
syntax:max "-" noWs term:max : matEntry

syntax matRow := matEntry+

/-- `[a b; c d]`: a matrix. There is a semicolon in it, or it would be a list; `[a b;]` is one row. -/
syntax (name := matLit) "[" matRow "; " sepBy(matRow, "; ") "]" : term

private def entry : TSyntax `matEntry → MacroM Term
  | `(matEntry| $t:term) => pure t
  | `(matEntry| -$t:term) => `(-$t)
  | _ => Macro.throwUnsupported

/-- `[a b; c d]^n`. Mathlib has a token `]^`, so this needs a rule of its own. -/
syntax:75 (name := matPow) "[" matRow "; " sepBy(matRow, "; ") "]^" term:max : term

/-- The ring of a matrix of numerals whose ring nothing else decides. -/
register_option hyper.numerals : String := {
  defValue := ""
  descr := "the type of the numerals in `[1 2; 3 4]` when nothing else says"
}

private def rowsOf (r : TSyntax ``matRow) (rs : Array (TSyntax ``matRow)) : MacroM (Array (Array Term)) := do
  let rows ← (#[r] ++ rs).mapM fun r => match r with
    | `(matRow| $[$es:matEntry]*) => es.mapM entry
    | _ => Macro.throwUnsupported
  let n := rows[0]!.size
  for r in rows do
    if r.size != n then Macro.throwError s!"the rows of this matrix have different lengths: {n} and {r.size}"
  return rows

private def isNumeral (t : Term) : Bool :=
  t.raw.isNatLit?.isSome || (t.raw.getNumArgs == 2 && t.raw[0].isToken "-" && t.raw[1].isNatLit?.isSome)

@[term_elab matLit] def elabMatLit : TermElab := fun stx expected? => do
  let `([ $r:matRow ; $rs:matRow;* ]) := stx | throwUnsupportedSyntax
  let mut rows ← liftMacroM <| rowsOf r rs.getElems
  let ring := hyper.numerals.get (← getOptions)
  if ring != "" && rows.all (·.all isNumeral) then
    let R := mkIdent ring.toName
    let first := (rows[0]!)[0]!
    let x ← `(term| ($first : $R))
    rows := rows.modify 0 (·.set! 0 x)
  let vs ← rows.mapM fun r => `(![$[$r],*])
  let m := Syntax.mkNatLit rows.size
  let n := Syntax.mkNatLit (rows[0]!).size
  elabTerm (← `((Matrix.of ![$[$vs],*] : Matrix (Fin $m) (Fin $n) _))) expected?

macro_rules
  | `([ $r:matRow ; $rs:matRow;* ]^ $n:term) => `(([ $r:matRow ; $rs:matRow;* ]) ^ $n)

/-! ## The table of definitions -/

def lookup? (n : Name) : CoreM (Option Entry) := return (sessionExt.getState (← getEnv)).1.find? n

/-- The constant of a definition, applied to the symbols in scope. -/
def Entry.toExpr (d : Entry) (name : Name) : TermElabM Expr := do
  let lctx ← getLCtx
  let args ← d.args.mapM fun a => do
    let some l := lctx.findFromUserName? a
      | throwError "`{name}` depends on the symbol `{a}`, which is not in scope here"
    return l.toExpr
  let e := mkAppN (← mkConstWithFreshMVarLevels d.const) args
  try check e catch _ => throwError "`{name}` was defined when its symbols {d.args} had other types; evaluate its cell again"
  return e

/-- A name of the notebook stands for its definition, unless a local variable has taken it.
`A.det` is `A` and then `.det`. -/
@[term_elab ident] def elabSessionIdent : TermElab := fun stx expected? => do
  let n := stx.getId.eraseMacroScopes
  if n.isAnonymous then throwUnsupportedSyntax
  if let some l := (← getLCtx).findFromUserName? n.getRoot then
    -- a bound variable is nearer than the notebook; a symbol of the notebook only if it came later
    let symbol := (← readThe Term.Context).sectionFVars.any fun _ e => e == l.toExpr
    unless symbol && ((← lookup? n.getRoot).any (·.shadows)) do throwUnsupportedSyntax
  if let some d ← lookup? n then
    let e ← d.toExpr n
    Term.addTermInfo' stx e
    return e
  let root := n.getRoot
  if root == n then throwUnsupportedSyntax
  let some d ← lookup? root | throwUnsupportedSyntax
  let e ← d.toExpr root
  let field := mkIdentFrom stx (n.replacePrefix root .anonymous)
  let e ← exprToSyntax e
  elabTerm (← `(($e).$field)) expected?

/-- The definition a constant belongs to, if it is one of the notebook. -/
def nameOf? (c : Name) : CoreM (Option Name) := do
  for (n, d) in (sessionExt.getState (← getEnv)).1 do
    if d.const == c then return some n
  return none

open PrettyPrinter Delaborator SubExpr in
/-- Prints `A`, not `A a b c d h`. -/
@[delab app, delab const] def delabSession : Delab := whenPPOption getPPNotation do
  let e ← getExpr
  let some c := e.getAppFn.constName? | failure
  unless (`Notebook).isPrefixOf c do failure
  let some n ← nameOf? c | failure
  let some d ← lookup? n | failure
  let extra := e.getAppNumArgs - d.args.size
  guard (e.getAppNumArgs ≥ d.args.size)
  if extra == 0 then return mkIdent n
  -- `f 2`
  let mut xs : Array Term := #[]
  for i in [d.args.size:e.getAppNumArgs] do xs := xs.push (← withNaryArg i delab)
  `($(mkIdent n) $xs*)

/-- The matrix of an element of `SL(n, R)`, with the coercion moved inwards: `↑(A * B)` is `↑A * ↑B`
by definition, and so on. -/
partial def pushMatrix (e : Expr) : MetaM Expr := do
  let e := e.consumeMData
  match e.getAppFn.constName?, e.getAppNumArgs with
  | some ``HMul.hMul, 6 => mkMul (← pushMatrix (e.getArg! 4)) (← pushMatrix (e.getArg! 5))
  | some ``HPow.hPow, 6 =>
    if (← whnfR (← inferType (e.getArg! 5))).isConstOf ``Nat then mkAppM ``HPow.hPow #[← pushMatrix (e.getArg! 4), e.getArg! 5]
    else mkAppM ``Subtype.val #[e]
  | some ``Inv.inv, 3 => mkAppM ``Matrix.adjugate #[← pushMatrix (e.getArg! 2)]
  | some ``Subtype.mk, 4 => return e.getArg! 2
  | _, _ => mkAppM ``Subtype.val #[e]

/-- Every definition of the notebook in `e`, unfolded, and every element of `SL(n, R)` that is used
as a matrix, as one. The result is equal to `e` by definition. -/
partial def unfoldSession (e : Expr) : MetaM Expr := do
  let e' ← Meta.transform e (pre := fun e => do
    let some c := e.getAppFn.constName? | return .continue
    unless (`Notebook).isPrefixOf c do return .continue
    match ← delta? e with
    | some e' => return .visit e'.headBeta
    | none => return .continue)
  Meta.transform e' (post := fun e => do
    -- three arguments, or five: `↑A i j` is an entry
    unless e.isAppOf ``Subtype.val && e.getAppNumArgs ≥ 3 do return .done e
    let x := e.getArg! 2
    let rest := e.getAppArgs.extract 3 e.getAppNumArgs
    if x.isAppOfArity ``Subtype.mk 4 then return .done (mkAppN (x.getArg! 2) rest)
    unless (← whnfR (← inferType x)).isAppOf ``Matrix.SpecialLinearGroup do return .done e
    return .done (mkAppN (← pushMatrix x) rest))

/-! ## Unknown names

A name nobody has declared is a symbol, as in any algebra system. -/

/-- The name an error message complains it does not know. -/
private def unknown? (msg : MessageData) : BaseIO (Option Name) := do
  let s ← msg.toString
  let some r := (s.splitOn "nknown identifier `")[1]? | return none
  let some n := (r.splitOn "`")[0]? | return none
  -- one letter, with digits or primes behind it: a longer word is a misspelling, and an error
  let cs := n.toList
  let ok := match cs with
    | c :: rest => c.isAlpha && rest.all fun c => c.isDigit || c == '\'' || Lean.isSubScriptAlnum c
    | [] => false
  return if ok then some (.mkSimple n) else none

/-- Runs `k`; each time it fails over an unknown one-letter name, declares that name as a variable
of type `ty` and runs it again. The names declared are the first component. -/
partial def withSymbols {α} (ty : Term) (k : Array Name → TermElabM α) (names : Array Name := #[]) : TermElabM α := do
  let saved ← saveState
  try
    let before := (← getThe Core.State).messages.toList.length
    let a ← withoutErrToSorry (k names)
    if let some m := ((← getThe Core.State).messages.toList.drop before).find? (·.severity matches .error) then
      throwError m.data
    return a
  catch ex =>
    let some n ← unknown? ex.toMessageData | throw ex
    if names.contains n then throw ex
    saved.restore
    withLocalDeclD n (← elabType ty) fun _ => withSymbols ty k (names.push n)

/-! ## Commands -/

/-- `symbols a b c d : ℤ`: variables. What is proved about them is proved for all values. -/
syntax (name := symbolsCmd) "symbols " ident+ (" : " term)? : command

macro_rules
  | `(symbols $xs:ident* : $t:term) => do
    let bs ← xs.mapM fun x => `(bracketedBinder| ($x : $t))
    `(variable $bs*)
  | `(symbols $xs:ident*) => do
    let bs ← xs.mapM fun x => `(bracketedBinder| ($x : ℝ))
    `(variable $bs*)

/-- Adds `def Notebook.vᵢ.name := value`, abstracted over the variables it uses. -/
def define (name : Name) (value : Expr) (type? : Option Expr := none) (reducible := false) : TermElabM Entry := do
  let value ← instantiateMVars value
  let type ← instantiateMVars (← match type? with | some t => pure t | none => inferType value)
  if value.hasMVar || type.hasMVar then throwError "something in this definition is not determined; give it a type"
  let used := (collectFVars (collectFVars {} type) value).fvarIds
  let mut fvars := #[]
  for d in ← getLCtx do
    -- in the order of the context, with what the types of the used variables need
    if d.isImplementationDetail then continue
    let needed ← used.anyM fun f => return f == d.fvarId || (collectFVars {} (← instantiateMVars (← f.getType))).fvarSet.contains d.fvarId
    if needed then fvars := fvars.push d.toExpr
  let (table, i) := sessionExt.getState (← getEnv)
  let const := `Notebook ++ .mkSimple s!"v{i}" ++ name
  let type ← instantiateMVars (← mkForallFVars fvars type)
  let value ← instantiateMVars (← mkLambdaFVars fvars value)
  let decl := Declaration.defnDecl {
    name := const, levelParams := [], safety := .safe, hints := .abbrev, type, value }
  addDecl decl
  try compileDecl decl catch _ => pure ()   -- a real number has no code, and needs none
  if reducible then setReducibleAttribute const
  let args ← fvars.mapM fun f => return (← f.fvarId!.getUserName).eraseMacroScopes
  let shadows := ((← getLCtx).findFromUserName? name).isSome
  let entry : Entry := { const, args, shadows }
  modifyEnv fun env => sessionExt.setState env (table.insert name entry, i + 1)
  return entry

/-- Lean's own name resolution knows a definition that uses no symbols, so that `G.degree 0` and
`f 2` mean what they say in every command. A new definition takes the place of the old one. -/
def openEntry (name : Name) (d : Entry) : CommandElabM Unit :=
  modifyScope fun s =>
    let others := s.openDecls.filter fun o => match o with
      | .explicit id c => !(id == name && (`Notebook).isPrefixOf c)
      | _ => true
    { s with openDecls := if d.args.isEmpty then .explicit name d.const :: others else others }

/-- For a definition that does use symbols: `A.val` is `(A).val`, and `f 2` is `(f) 2`. Lean looks a
name in these places up before any elaborator of ours is asked. -/
partial def expandNames (stx : Syntax) : CoreM Syntax := do
  let table := (sessionExt.getState (← getEnv)).1
  if table.isEmpty then return stx
  let known (n : Name) : Bool := (table.find? n).any fun d => !d.args.isEmpty || d.shadows
  let rec go (stx : Syntax) (head : Bool) : CoreM Syntax := do
    match stx with
    | .ident _ _ n _ =>
      let n := n.eraseMacroScopes
      let root := n.getRoot
      if n.isAnonymous || !known root then return stx
      if n != root then return (← `(($(mkIdentFrom stx root)).$(mkIdentFrom stx (n.replacePrefix root .anonymous)))).raw
      if head then return (← `(($(mkIdentFrom stx root)))).raw
      return stx
    | .node i k args =>
      if k == ``Parser.Command.declId then return stx
      let args ← args.mapIdxM fun j a => go a (k == ``Parser.Term.app && j == 0)
      return .node i k args
    | _ => return stx
  go stx false

/-- Sends a view to the page. -/
def logView {m} [Monad m] [MonadLog m] [AddMessageContext m] [MonadOptions m] (ref : Syntax) (v : View) : m Unit :=
  logInfoAt ref m!"{viewMarker}{(toJson v).compress}"

end Hypermathica
