/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

public import Hypermathica.Session
public import CAS
public meta import Hypermathica.Session
public meta import Hypermathica.Tex
public meta import CAS

/-!
# Evaluating a term

`#hyper t` answers a bare expression. The evaluator proposes and the kernel disposes: a
simplifier, a normalizer or compiled code finds a value `r`, and then Lean is asked to prove
`t = r`. The answer says which of the two happened (`Trust`).

What counts as the value depends on the type:

* a proposition is decided, one way or the other, or left open;
* a matrix, also in `SL(n, R)` or `GL(n, R)`, is worked out entry by entry;
* a number or an expression in a ring is brought to a normal form;
* anything with a `Render` instance shows its picture;
* anything else is run, if it has code, and shown as it is, if not.
-/

public meta section

namespace Hypermathica

open Lean Elab Command Term Meta

/-- A tactic from its text, without positions: they would point into the cell. -/
private partial def parseTactic (t : String) : CoreM Syntax := do
  let .ok stx := Parser.runParserCategory (← getEnv) `tactic t | throwError "not a tactic: {t}"
  return bare stx
where
  bare : Syntax → Syntax
    | .node _ k args => .node .none k (args.map bare)
    | .atom _ v => .atom .none v
    | .ident _ r n p => .ident .none r n p
    | .missing => .missing

/-- The axioms a proof rests on, by name. -/
def axiomsOf (e : Expr) : CoreM (Array String) := do
  let mut out : Array Name := #[]
  for c in e.getUsedConstants do
    for a in ← collectAxioms c do
      unless out.contains a do out := out.push a
  return out.map toString

/-- Proves `p` with the first tactic of the list that can. The proof is checked by the kernel, with
the variables in scope turned into `∀`s. Returns the tactic, and the axioms used. The tactics see
`goal`, which is `p` up to unfolding; the kernel checks that the proof is one of `p`. -/
def proveBy (p : Expr) (tactics : Array String) (heartbeats : Nat := 40000) (goal : Expr := p) : TermElabM (Option (String × Array String)) := do
  for t in tactics do
    let stx ← parseTactic s!"({t})"
    let saved ← Term.saveState
    let r : Option (Array String) ← tryCatchRuntimeEx
      (withCurrHeartbeats <| withTheReader Core.Context (fun c => { c with maxHeartbeats := heartbeats * 1000 }) do
        let before := (← getThe Core.State).messages.toList.length
        let m ← mkFreshExprMVar goal
        let left ← withEnableInfoTree false <| Tactic.run m.mvarId! (Tactic.withoutRecover (Tactic.evalTactic stx))
        unless left.isEmpty do throwError "goals left"
        if ((← getThe Core.State).messages.toList.drop before).any (·.severity matches .error) then throwError "errors"
        let pf ← instantiateMVars m
        if pf.hasSorry || pf.hasExprMVar then throwError "incomplete"
        let used := (collectFVars (collectFVars {} p) pf).fvarSet
        let fvars := (← getLCtx).foldl (init := #[]) fun a d => if d.isImplementationDetail then a else if used.contains d.fvarId then a.push d.toExpr else a
        -- close under the hypotheses' own variables
        let fvars := (← (collectFVars {} (← mkForallFVars fvars p)).addDependencies).fvarIds.map mkFVar ++ fvars
        let ty ← instantiateMVars (← mkForallFVars fvars p)
        let val ← instantiateMVars (← mkLambdaFVars fvars pf)
        -- the kernel, not the tactic, has the last word
        let name ← mkAuxDeclName `cert
        let levels := (collectLevelParams (collectLevelParams {} ty) val).params.toList
        addDecl <| .thmDecl { name, levelParams := levels, type := ty, value := val }
        let ax ← axiomsOf (mkConst name)
        return some ax)
      (fun _ => pure none)
    saved.restore
    if let some ax := r then return some (t, ax)
  return none

/-- What is claimed, as LaTeX and as Lean. -/
private def proved (p : Expr) (r : String × Array String) : MetaM Trust :=
  return .proved ((← ppExpr p).pretty) (← toTex p) r.1 r.2

private def ringTactics : Array String :=
  #["rfl", "simp [Matrix.det_fin_two, *]", "simp only [Matrix.det_mul, Matrix.det_pow]; simp [Matrix.det_fin_two, *]", "norm_num", "ring1", "simp", "simp [Matrix.det_fin_two, Matrix.mul_apply, Fin.sum_univ_succ]; ring1", "norm_num [Matrix.det_fin_three]",
    "norm_num [Matrix.det_succ_row_zero, Fin.sum_univ_succ]", "norm_num [Matrix.det_succ_row_zero, Fin.sum_univ_succ]; ring1", "field_simp", "field_simp; ring1", "norm_num; ring1", "simp; ring1"]

/-! ## Simplifying -/

/-- `e` after `simp` with the given extra lemmas and unfolding, and `none` if nothing changed. -/
def simpWith (e : Expr) (lemmas : String) : TermElabM (Option Expr) := do
  let saved ← Term.saveState
  try
    let ty ← inferType e
    withLocalDeclD `r ty fun r => do
      let m ← mkFreshExprMVar (← mkEq e r)
      let stx ← parseTactic lemmas
      let gs ← withEnableInfoTree false <| Tactic.run m.mvarId! (Tactic.withoutRecover (Tactic.evalTactic stx))
      let [g] := gs | throwError "closed"
      let t ← instantiateMVars (← g.getType)
      let some (_, l, r') := t.eq? | throwError "not an equation"
      saved.restore
      -- keep the value only if it is about the same things
      if r' != r || l.containsFVar r.fvarId! || l.hasExprMVar then return none
      return if l == e then none else some l
  catch _ =>
    saved.restore
    return none

private partial def summands (e : Expr) (neg := false) : Array (Bool × Expr) :=
  if e.isAppOfArity ``HAdd.hAdd 6 then summands (e.getArg! 4) neg ++ summands (e.getArg! 5) neg
  else if e.isAppOfArity ``HSub.hSub 6 then summands (e.getArg! 4) neg ++ summands (e.getArg! 5) (!neg)
  else if e.isAppOfArity ``Neg.neg 3 then summands (e.getArg! 2) (!neg)
  else #[(neg, e)]

private partial def factorsOf (e : Expr) : Array Expr :=
  if e.isAppOfArity ``HMul.hMul 6 then factorsOf (e.getArg! 4) ++ factorsOf (e.getArg! 5) else #[e]

private def isNumber (e : Expr) : Bool := (e.find? fun x => x.isFVar || x.isLambda).isNone && !e.hasFVar

/-- A sum the way one writes it: the highest power first, a number in front of its monomial, the
constant last. `ring_nf` has an order of its own. Only for commutative rings of numbers. -/
def tidy (e : Expr) : MetaM Expr := do
  let ty ← whnfR (← inferType e)
  unless [``Real, ``Rat, ``Int, ``Nat, ``Complex].any ty.isConstOf do return e
  let degree (t : Expr) : Nat := (factorsOf t).foldl (init := 0) fun n f =>
    if f.isAppOfArity ``HPow.hPow 6 then n + ((f.getArg! 5).nat?.getD 1) * (if isNumber f then 0 else 1)
    else if isNumber f then n else n + 1
  let nat := ty.isConstOf ``Nat
  if nat && (e.find? (·.isAppOfArity ``HSub.hSub 6)).isSome then return e
  let product (fs : Array Expr) : MetaM (Option Expr) := do
    let some f := fs[0]? | return none
    return some (← (fs.extract 1 fs.size).foldlM (fun a b => mkMul a b) f)
  -- the sign, the degree, and the term without its sign
  let terms : Array (Bool × Nat × Expr) ← (summands e).mapM fun (neg, t) => do
    let fs := factorsOf t
    let nums := fs.filter isNumber
    let rest := fs.filter (!isNumber ·)
    if let #[c] := nums then
      if let some i := c.int? then
        if i < 0 then
          let c' := i.natAbs
          let one ← mkNumeral ty c'
          let nums := if c' == 1 && !rest.isEmpty then #[] else #[one]
          return (!neg, degree t, (← product (nums ++ rest)).getD t)
    return (neg, degree t, (← product (nums ++ rest)).getD t)
  -- a stable sort, highest degree first; and no minus sign in front if it can be helped
  let sorted : List (Bool × Nat × Expr) := terms.toList.mergeSort (fun a b => a.2.1 ≥ b.2.1)
  let sorted : List (Bool × Nat × Expr) := match sorted with
    | (true, d, t) :: rest => match rest.find? (fun (x : Bool × Nat × Expr) => !x.1 && x.2.1 == d) with
      | some x => x :: (true, d, t) :: rest.erase x
      | none => sorted
    | _ => sorted
  let some (neg, _, t) := sorted.head? | return e
  let t ← if neg then mkAppM ``Neg.neg #[t] else pure t
  sorted.tail.foldlM (fun a ((neg, _, b) : Bool × Nat × Expr) => if neg then mkSub a b else mkAdd a b) t

/-- A ring expression in a normal form, by whichever tactic makes it shortest. -/
def normalize (e : Expr) : TermElabM (Expr × String) := do
  let mut best := e
  let mut how := "as entered"
  -- the shortest wins, but a determinant that is still to be worked out is not an answer
  let size (e : Expr) : MetaM Nat := return ((← ppExpr e).pretty 100000).length
    + (if (e.find? fun x => x.isConstOf ``Matrix.det || x.isConstOf ``Matrix.of).isSome then 10000 else 0)
  let mut n := (← size e) + 1
  for (t, name) in [("(simp only [Matrix.det_mul, Matrix.det_pow]; simp [Matrix.det_fin_two, *])", "det (A * B) = det A * det B"), ("norm_num", "norm_num"), ("ring_nf", "ring_nf"), ("simp", "simp"), ("(field_simp; ring_nf)", "field_simp, ring_nf"),
      ("simp [Matrix.det_fin_two, *]", "simp, and the hypotheses on the symbols"),
      ("simp [Matrix.det_fin_two, Matrix.mul_apply, Fin.sum_univ_succ]", "simp"), ("simp [Matrix.det_fin_three]", "simp"),
      ("norm_num [Matrix.det_succ_row_zero, Fin.sum_univ_succ]", "norm_num")] do
    if let some e' ← simpWith e t then
      let k ← size e'
      if k < n then
        best := e'
        how := name
        n := k
  let t ← try tidy best catch _ => pure best
  return (t, how)

/-! ## Matrices -/

private def finDim? (e : Expr) : MetaM (Option Nat) := do
  let e ← whnfR e
  if e.isAppOfArity ``Fin 1 then return (← instantiateMVars (← whnf e.appArg!)).nat? <|> (← Meta.evalNat e.appArg!) else return none

/-- `e` as a matrix with numerals for dimensions, if it is one: itself, or the matrix of an element
of a matrix group. With the rows, the columns and the ring. -/
def asMatrix? (e : Expr) (type : Expr) : TermElabM (Option (Expr × Nat × Nat × Expr)) := do
  let ty ← whnfR (← instantiateMVars type)
  if ty.isAppOfArity ``Matrix 3 then
    let some m ← finDim? (ty.getArg! 0) | return none
    let some n ← finDim? (ty.getArg! 1) | return none
    return some (e, m, n, ty.getArg! 2)
  let group ← if ty.isAppOf ``Units then (·.isAppOf ``Matrix) <$> whnfR (ty.getArg! 0) else pure (ty.isAppOf ``Matrix.SpecialLinearGroup)
  unless group do return none
  let e ← mkExpectedTypeHint e type
  let e' ← mkAppM (if ty.isAppOf ``Units then ``Units.val else ``Subtype.val) #[e]
  let ty' ← whnfR (← inferType e')
  unless ty'.isAppOfArity ``Matrix 3 do return none
  let some m ← finDim? (ty'.getArg! 0) | return none
  let some n ← finDim? (ty'.getArg! 1) | return none
  return some (e', m, n, ty'.getArg! 2)

/-- What a matrix expression comes down to: entries of products, powers, inverses and transposes. -/
private def matrixSimp : String :=
  "simp [Matrix.mul_apply, Fin.sum_univ_succ, pow_succ, Matrix.adjugate_fin_two, Matrix.det_fin_two, Matrix.det_fin_three, Matrix.inv_def, Matrix.vecMul, Matrix.vecHead, \
    Matrix.vecTail, Matrix.transpose_apply]"

/-- The matrix worked out, entry by entry. -/
def evalMatrix (M : Expr) (m n : Nat) (R : Expr) : TermElabM Expr := do
  let mut rows : Array (Array Expr) := #[]
  for i in [0:m] do
    let mut row := #[]
    for j in [0:n] do
      let fi := mkApp3 (mkConst ``Fin.mk) (mkNatLit m) (mkNatLit i) (← mkDecideProof (← mkLt (mkNatLit i) (mkNatLit m)))
      let fj := mkApp3 (mkConst ``Fin.mk) (mkNatLit n) (mkNatLit j) (← mkDecideProof (← mkLt (mkNatLit j) (mkNatLit n)))
      let x := (← simpWith (mkApp2 M fi fj) matrixSimp).getD (mkApp2 M fi fj)
      -- tidy what can be tidied, and keep a sum of products of symbols the way it came out
      let mut x ← (·.1) <$> normalize x
      -- the hypotheses on the symbols can settle an entry: `a * d - b * c` is 1 in SL(2, ℤ)
      if x.hasFVar then
        for v in [0, 1] do
          let c ← mkNumeral R v
          if (← proveBy (← mkEq x c) #["linarith"] 4000).isSome then
            x := c
            break
      row := row.push x
    rows := rows.push row
  let quote (xs : Array Expr) : TermElabM (Array Term) := xs.mapM fun x => return ⟨← exprToSyntax x⟩
  let vs ← rows.mapM fun r => do let xs ← quote r; `(![$[$xs],*])
  let ty ← mkAppM ``Matrix #[mkApp (mkConst ``Fin) (mkRawNatLit m |> fun _ => mkNatLit m), mkApp (mkConst ``Fin) (mkNatLit n), R]
  let e ← elabTermEnsuringType (← `(Matrix.of ![$[$vs],*])) ty
  synthesizeSyntheticMVarsNoPostponing
  instantiateMVars e

private def matrixTactics : Array String :=
  #["rfl", "decide",
    s!"ext i j; fin_cases i <;> fin_cases j <;> {matrixSimp}",
    s!"ext i j; fin_cases i <;> fin_cases j <;> {matrixSimp} <;> ring1",
    s!"ext i j; fin_cases i <;> fin_cases j <;> (first | ({matrixSimp}; done) | ({matrixSimp}; ring1) | (norm_num [Matrix.mul_apply]; done) | (field_simp; ring1) | ({matrixSimp}; linarith))"]

/-! ## Answers -/

/-- Runs the compiled code of `e : View`. -/
unsafe def evalViewUnsafe (e : Expr) : TermElabM View := evalExpr View (mkConst ``View) e
@[implemented_by evalViewUnsafe] opaque evalView (e : Expr) : TermElabM View

/-- The text `#eval` would print. -/
def evalText? (e : Expr) : TermElabM (Option String) := do
  if e.hasFVar then return none
  let saved ← Term.saveState
  try
    let ty ← inferType e
    let u ← getDecLevel ty
    let some inst ← synthInstance? (mkApp (mkConst ``Repr [u]) ty) | return none
    let s ← mkAppOptM ``reprStr #[ty, inst, e]
    let v ← mkAppM ``View.text #[s]
    let .text t ← tryCatchRuntimeEx (evalView v) (fun ex => throw ex) | return none
    return some t
  catch _ =>
    saved.restore
    return none

private def isRing (ty : Expr) : MetaM Bool := do
  let some u := (← getLevel ty).dec | return false
  return (← synthInstance? (mkApp (mkConst ``Semiring [u]) ty)).isSome

/-- The answer to an elaborated term. -/
def answer (e : Expr) : TermElabM View := do
  let e ← instantiateMVars e
  let ty ← instantiateMVars (← inferType e)
  let input := View.tex (← toTex e)
  -- what the symbols of the notebook stand for
  let e₀ ← unfoldSession e
  let details (more : Array (String × String) := #[]) : TermElabM (Array (String × String)) := do
    return #[("Lean", (← ppExpr e).pretty), ("Type", (← ppExpr ty).pretty)] ++ more
  -- a proposition
  if ty.isProp then
    let ts := #["decide", "norm_num", "simp", "ring", "omega", "positivity", "nlinarith", "cas", "aesop", "grind"]
    if let some r ← proveBy e₀ ts then
      return .answer input (.tex "\\text{True}") (← proved e r) (← details)
    if let some r ← proveBy (mkNot e₀) ts then
      return .answer input (.tex "\\text{False}") (← proved (mkNot e) r) (← details)
    return .answer input input .shown (← details #[("Note", "Lean neither proved this nor refuted it by itself. That says nothing about whether it is true.")])
  if ← isType e then
    return .answer input input .shown (← details)
  -- a proof
  if ← isProp ty then
    return .answer input (.tex (← toTex ty)) (.proved ((← ppExpr ty).pretty) (← toTex ty) "the term itself" (← axiomsOf e)) (← details)
  -- something with a picture
  let u ← getLevel ty
  if let some v := u.dec then
    if let some inst ← synthInstance? (mkApp (mkConst ``Render [v]) ty) then
      unless e₀.hasFVar do
        try
          let v ← evalView (mkApp3 (mkConst ``Render.render [v]) ty inst e₀)
          return .answer input v .shown (← details)
        catch _ => pure ()
  -- a matrix
  if let some (M, m, n, R) ← asMatrix? e₀ ty then
    let M' ← if (← whnfR ty).isAppOf ``Matrix.SpecialLinearGroup then pushMatrix e₀ else pure M
    let r ← evalMatrix M' m n R
    let claim ← mkEq M r
    let trust ← match ← proveBy claim matrixTactics (goal := ← mkEq M' r) with
      | some p => proved claim p
      | none => pure (.computed "simp, entry by entry; Lean did not prove the equation by itself")
    let mut more := #[]
    -- the condition of the group comes with the element
    if (← whnfR ty).isAppOf ``Matrix.SpecialLinearGroup then
      more := more.push ("Determinant", "1, because it is an element of the group")
    return .answer input (.tex (← toTex r)) trust (← details more)
  -- a ring element
  if ← isRing ty then
    let (r, how) ← normalize e₀
    let r₀ := r
    -- a closed value that the simplifiers did not finish: run it, and let Lean check what came out
    if !e₀.hasFVar && !(r₀.nat?.isSome || r₀.int?.isSome) then
      if let some t ← evalText? e₀ then
        if let .ok stx := Parser.runParserCategory (← getEnv) `term t then
          if let some v ← (try some <$> (do
              let v ← elabTermEnsuringType stx ty; synthesizeSyntheticMVarsNoPostponing; instantiateMVars v) catch _ => pure none) then
            let claim ← mkEq e₀ v
            let trust ← match ← proveBy claim #["norm_num", "decide", "rfl", "simp", "norm_num [Nat.factorial]"] with
              | some p => proved (← mkEq e v) p
              | none => pure (.computed "compiled Lean")
            return .answer input (.tex (← toTex v)) trust (← details)
    if r == e₀ then return .answer input (.tex (← toTex r)) .shown (← details)
    let claim ← mkEq e₀ r
    let trust ← match ← proveBy claim ringTactics with
      | some p => proved (← mkEq e r) p
      | none => pure (.computed how)
    return .answer input (.tex (← toTex r)) trust (← details)
  if let some t ← evalText? e₀ then
    return .answer input (.code t) (.computed "compiled Lean") (← details)
  if e₀ != e then return .answer input (.tex (← toTex e₀)) .shown (← details)
  return .answer input input .shown (← details)

private def withInputAs {α} (t : Term) (numerals : String) (k : Expr → TermElabM α) : TermElabM α := do
  withSymbols (← `(ℝ)) fun _ => do
    let e ← withOptions (hyper.numerals.set · numerals) do
      let e ← elabTerm t none
      synthesizeSyntheticMVarsNoPostponing
      instantiateMVars e
    k e

/-- Elaborates the term of a cell. Names nobody declared are real symbols. A matrix of numerals is
rational when nothing else decides, so that it has an inverse. -/
def withInput {α} (t : Term) (k : Expr → TermElabM α) : TermElabM α := do
  let overNat (e : Expr) : Bool := (e.find? fun x => x.isAppOfArity ``Matrix 3 && x.appArg!.isConstOf ``Nat).isSome
  let saved ← Term.saveState
  let plain ← try Except.ok <$> withInputAs t "" (fun e => return overNat e || overNat (← inferType e)) catch ex => pure (.error ex)
  saved.restore
  match plain with
  | .ok false => withInputAs t "" k
  | .ok true => withInputAs t "Rat" k
  | .error ex =>
    -- the plain reading failed: if the rational one works, that was the reason
    try withInputAs t "Rat" k catch _ => throw ex

/-! ## `A := t` -/

/-- `x := t`. The symbols that `t` uses and nobody declared are symbols from now on. -/
def elabDefine (x : Ident) (t : Term) : CommandElabM Unit := do
  let n := x.getId
  let names ← runTermElabM fun _ => do
    let before := (← getLCtx).foldl (init := #[]) fun a d => a.push d.userName
    withInput t fun e => do
      let used := (collectFVars {} e).fvarIds
      let mut out := #[]
      for f in used do
        let d ← f.getDecl
        unless before.contains d.userName do out := out.push (d.userName, ← PrettyPrinter.delab d.type)
      return out
  for (a, ty) in names do elabCommand (← `(symbols $(mkIdent a) : $ty))
  let entry ← runTermElabM fun _ => withInput t fun e => do
    if e.hasSyntheticSorry then throwError "this does not elaborate"
    define n e
  openEntry n entry
  runTermElabM fun _ => do
    let e ← entry.toExpr n
    logView x (.answer (.tex (Tex.ident n.toString)) (.tex (← toTex (← unfoldSession e))) .shown
      #[("Type", (← ppExpr (← inferType e)).pretty)])

/-- `x := t in S`, for `S` a special linear group -/
def elabDefineIn (x : Ident) (t S : Term) : CommandElabM Unit := do
    let n := x.getId
    -- the entries nobody declared become symbols of the ring
    let ring ← runTermElabM fun _ => do
      let S ← elabType S
      let S ← whnfR S
      unless S.isAppOf ``Matrix.SpecialLinearGroup do
        throwErrorAt t "`in` knows the special linear groups SL(n, R). For another type, write `{x.getId} := (… : T)`"
      return ← PrettyPrinter.delab (S.getArg! 3)
    let names ← runTermElabM fun _ => withSymbols ring fun names => do
      discard <| elabTerm (← `(($t : Matrix (Fin _) (Fin _) $ring))) none; synthesizeSyntheticMVarsNoPostponing; return names
    unless names.isEmpty do
      elabCommand (← `(symbols $(names.map mkIdent)* : $ring))
    -- the determinant: proved if it can be, and otherwise assumed, as a hypothesis in sight
    let det := mkIdent (.mkSimple s!"h{n}")
    let known ← runTermElabM fun _ => do
      let p ← elabTerm (← `(Matrix.det ($t : Matrix (Fin _) (Fin _) $ring) = 1)) (mkSort 0)
      synthesizeSyntheticMVarsNoPostponing
      let p ← unfoldSession (← instantiateMVars p)
      let ok ← proveBy p #["decide", "simp [Matrix.det_fin_two, Matrix.det_succ_row_zero, Fin.sum_univ_succ]", "norm_num [Matrix.det_fin_two, Matrix.det_succ_row_zero, Fin.sum_univ_succ]", "simp [Matrix.det_fin_two, *]"]
      -- a determinant with no symbol in it is a number, and assuming it is 1 would assume something false
      if ok.isNone && !p.hasFVar then throwErrorAt t "the determinant of this matrix is not 1, so it is not in {S}"
      return ok.isSome
    unless known do
      -- stated as a polynomial in the entries, which is how one says it
      let p ← runTermElabM fun _ => do
        let e ← elabTerm (← `(Matrix.det ($t : Matrix (Fin _) (Fin _) $ring))) none
        synthesizeSyntheticMVarsNoPostponing
        let e ← unfoldSession (← instantiateMVars e)
        let d := (← ["simp [Matrix.det_fin_two]", "simp [Matrix.det_fin_three]", "simp [Matrix.det_succ_row_zero, Fin.sum_univ_succ]"].findSomeM? (simpWith e)).getD e
        let d ← PrettyPrinter.delab d
        `($d = 1)
      elabCommand (← `(variable ($det : $p)))
    let entry ← runTermElabM fun _ => do
      let ty ← elabType S
      let pf ← if known then `(by set_option linter.unusedSimpArgs false in first | decide | (simp [Matrix.det_fin_two, Matrix.det_succ_row_zero, Fin.sum_univ_succ]; done) | (norm_num [Matrix.det_fin_two, Matrix.det_succ_row_zero, Fin.sum_univ_succ]; done) | (simp [Matrix.det_fin_two, *]; done))
        else `(by have h := $det; set_option linter.unusedSimpArgs false in first | (simpa [Matrix.det_fin_two] using h) | (simpa [Matrix.det_fin_three] using h) | (simpa [Matrix.det_succ_row_zero, Fin.sum_univ_succ] using h) | (simp [Matrix.det_fin_two, Matrix.det_succ_row_zero, Fin.sum_univ_succ]; linear_combination h))
      let e ← elabTermEnsuringType (← `(⟨$t, $pf⟩)) ty
      synthesizeSyntheticMVarsNoPostponing
      define n (← instantiateMVars e) (← instantiateMVars ty)
    openEntry n entry
    runTermElabM fun _ => do
      let e ← entry.toExpr n
      let M ← pushMatrix (← unfoldSession e)
      let mut more := #[("Type", (← ppExpr (← inferType e)).pretty)]
      if !known then
        if let some h := (← getLCtx).findFromUserName? det.getId then
          more := more.push ("Assuming", (← ppExpr h.type).pretty)
      logView x (.answer (.tex (Tex.ident n.toString)) (.tex (← toTex M)) .shown more)

end Hypermathica
