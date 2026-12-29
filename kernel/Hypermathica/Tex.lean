/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

public import Hypermathica.Table
public meta import Hypermathica.Table
public import Lean
public import LeanTikz.Spec
public import Mathlib
public meta import Lean
public meta import Mathlib
public meta import LeanTikz.Spec

/-!
# Lean expressions as LaTeX

`toTex e` typesets an elaborated term. It reads the term itself, not its printed form, so a
fraction is a `\frac` and `!![a, b; c, d]` is a matrix. What it has no rule for is pretty-printed
and transliterated by lean-tikz's `texify`.
-/

public meta section

namespace Hypermathica

open Lean Meta

namespace Tex

/-!
Every rule below asks for the exact number of arguments. A term with more of them is something
else (an entry of a matrix, a function that is applied), and a rule that ignored the difference
would print a wrong formula under a right proof.
-/

/-- LaTeX, with the precedence of its outermost operator: 0 for a relation, 65 for a sum, 70 for a
product, 75 for a power, 100 for an atom. -/
structure Out where
  s : String
  prec : Nat := 100

def Out.at (o : Out) (p : Nat) : String :=
  if o.prec < p then "\\left(" ++ o.s ++ "\\right)" else o.s

private def greek : List (String × String) :=
  [("α","\\alpha"),("β","\\beta"),("γ","\\gamma"),("δ","\\delta"),("ε","\\varepsilon"),("ζ","\\zeta"),("η","\\eta"),
   ("θ","\\theta"),("ι","\\iota"),("κ","\\kappa"),("μ","\\mu"),("ν","\\nu"),("ξ","\\xi"),("π","\\pi"),("ρ","\\rho"),
   ("σ","\\sigma"),("τ","\\tau"),("φ","\\varphi"),("χ","\\chi"),("ψ","\\psi"),("ω","\\omega"),
   ("alpha","\\alpha"),("beta","\\beta"),("theta","\\theta"),("lambda","\\lambda"),("phi","\\varphi"),("omega","\\omega")]

/-- A variable's name: `x₁` and `x1` have subscripts, `alpha` is a letter. -/
def ident (n : String) : String :=
  match greek.lookup n with
  | some g => g
  | none =>
    let letters := (n.takeWhile fun c => !c.isDigit).toString
    let digits := (n.drop letters.length).toString
    if letters.length == 1 && !digits.isEmpty && digits.all Char.isDigit then
      (greek.lookup letters).getD letters ++ "_{" ++ digits ++ "}"
    else Diagram.texify n

/-- Lean text, set as code. -/
def code (s : String) : String :=
  "\\texttt{" ++ String.join (s.toList.map fun c => match c with
    | '\\' => "\\textbackslash{}" | '^' => "\\textasciicircum{}" | '~' => "\\textasciitilde{}"
    | '{' => "\\{" | '}' => "\\}" | '_' => "\\_" | '#' => "\\#" | '$' => "\\$" | '%' => "\\%" | '&' => "\\&"
    | c => c.toString) ++ "}"

private def fns : List (Name × String) :=
  [(``Real.sin,"\\sin"),(``Real.cos,"\\cos"),(``Real.tan,"\\tan"),(``Real.log,"\\log"),(``Real.arctan,"\\arctan"),
   (``Real.arcsin,"\\arcsin"),(``Real.arccos,"\\arccos"),(``Real.sinh,"\\sinh"),(``Real.cosh,"\\cosh"),(``Real.tanh,"\\tanh"),
   (``Complex.sin,"\\sin"),(``Complex.cos,"\\cos"),(``Matrix.det,"\\det"),(``Matrix.trace,"\\operatorname{tr}")]

private def rels : List (Name × String) :=
  [(``Eq,"="),(``Ne,"\\neq"),(``LT.lt,"<"),(``LE.le,"\\le"),(``GT.gt,">"),(``GE.ge,"\\ge"),(``Dvd.dvd,"\\mid"),
   (``HasSubset.Subset,"\\subseteq")]

private def isCoe (e : Expr) : MetaM (Option Expr) := do
  let some c := e.getAppFn.constName? | return none
  -- at exactly these arities: `Subtype.val M i j` is an entry of a matrix, and not a coercion of `j`
  let arity := if c == ``Nat.cast || c == ``Int.cast || c == ``Rat.cast || c == ``Subtype.val then 3
    else if c == ``Units.val then 3 else if c == ``Complex.ofReal then 1 else 0
  return if arity > 0 && e.getAppNumArgs == arity then some e.appArg! else none

/-- The rows of `!![...]`, under the `Matrix.of` and the `vecCons`es. -/
partial def matrixRows? (e : Expr) : Option (Array (Array Expr)) := do
  let e := e.consumeMData
  guard (e.isAppOfArity ``DFunLike.coe 6)
  let args := e.getAppArgs
  guard (args[4]!.getAppFn.isConstOf ``Matrix.of)
  let rec vec (v : Expr) : Option (Array Expr) :=
    let v := v.consumeMData
    if v.isAppOfArity ``Matrix.vecCons 4 then do
      return #[v.getArg! 2] ++ (← vec (v.getArg! 3))
    else if v.getAppFn.isConstOf ``Matrix.vecEmpty then some #[]
    else none
  (← vec args.back!).mapM vec

partial def go (e : Expr) : MetaM Out := do
  let e := e.consumeMData
  if let some n := e.nat? then return ⟨toString n, 100⟩
  if let some n := e.int? then return if n < 0 then ⟨toString n, 65⟩ else ⟨toString n, 100⟩
  if let some rows := matrixRows? e then
    let rows ← rows.mapM fun r => return " & ".intercalate (← r.toList.mapM fun x => return (← go x).s)
    return ⟨"\\begin{pmatrix}" ++ " \\\\ ".intercalate rows.toList ++ "\\end{pmatrix}", 100⟩
  if let some x ← isCoe e then return ← go x
  match e with
  | .fvar id => return ⟨ident (← id.getUserName).eraseMacroScopes.toString, 100⟩
  | .app .. => if e.getAppFn.isFVar then return ← applied (ident (← e.getAppFn.fvarId!.getUserName).eraseMacroScopes.toString) e.getAppArgs
  | _ => pure ()
  match e with
  | .lam .. => return ← lambdaTelescope e fun xs b => do
      let xs' ← xs.mapM fun x => return (← go x).s
      return ⟨" \\; ".intercalate xs'.toList ++ " \\mapsto " ++ (← go b).s, 0⟩
  | .forallE _ d b _ =>
      if !b.hasLooseBVars then
        let arrow := if ← isProp d then " \\implies " else " \\to "
        return ⟨(← go d).at 26 ++ arrow ++ (← go b).at 25, 25⟩
      return ← forallBoundedTelescope e (some 1) fun xs b => do
        return ⟨"\\forall " ++ (← go xs[0]!).s ++ " : " ++ (← go (← inferType xs[0]!)).s ++ ",\\; " ++ (← go b).s, 0⟩
  | _ => pure ()
  let some c := e.getAppFn.constName? | return ← other e
  let args := e.getAppArgs
  let bin (op : String) (p l r : Nat) : MetaM Out := do
    let n := args.size
    return ⟨(← go args[n-2]!).at l ++ op ++ (← go args[n-1]!).at r, p⟩
  if args.size == (if c == ``Eq || c == ``Ne then 3 else 4) then
    if let some r := rels.lookup c then return ← bin s!" {r} " 50 51 51
  match c, args.size with
  | ``HAdd.hAdd, 6 =>
    let r ← go args[5]!
    -- a + -b reads a - b
    if r.s.startsWith "-" then return ⟨(← go args[4]!).at 65 ++ " - " ++ (r.s.drop 1).toString, 65⟩
    return ⟨(← go args[4]!).at 65 ++ " + " ++ r.at 65, 65⟩
  | ``HSub.hSub, 6 => bin " - " 65 65 66
  | ``Matrix.trace, 5 => return ⟨"\\operatorname{tr} " ++ (← go args[4]!).at 100, 80⟩
  | ``Compl.compl, 3 => return ⟨(← go args[2]!).at 100 ++ "^{c}", 90⟩
  | ``HMul.hMul, 6 =>
    let l ← go args[4]!
    let r ← go args[5]!
    let l' := l.at 70
    let r' := r.at 70
    -- juxtapose, unless two digits would meet
    let dot := r'.front.isDigit || r'.startsWith "-" || (l'.endsWith "}" && l'.startsWith "\\frac" && r'.startsWith "\\frac")
    return ⟨l' ++ (if dot then " \\cdot " else " \\, ") ++ r', 70⟩
  | ``HSMul.hSMul, 6 => bin " \\cdot " 70 70 70
  | ``HDiv.hDiv, 6 =>
    let n := (← go args[4]!).s
    if n.startsWith "-" && args[4]!.int?.isSome then return ⟨"-\\frac{" ++ (n.drop 1).toString ++ "}{" ++ (← go args[5]!).s ++ "}", 65⟩
    return ⟨"\\frac{" ++ (← go args[4]!).s ++ "}{" ++ (← go args[5]!).s ++ "}", 72⟩
  | ``HPow.hPow, 6 =>
    let b := args[4]!
    -- \sin^2 x
    if let some f := b.getAppFn.constName?.bind (fns.lookup ·) then
      if b.getAppNumArgs == 1 then return ⟨s!"{f}^\{{(← go args[5]!).s}} " ++ (← go b.appArg!).at 76, 75⟩
    return ⟨(← go b).at 76 ++ "^{" ++ (← go args[5]!).s ++ "}", 75⟩
  | ``Subtype.val, 5 | ``Units.val, 5 =>
    -- an entry of a matrix in a group
    return ⟨(← go (mkAppN e.getAppFn args[0:3])).at 100 ++ "_{" ++ (← go args[3]!).s ++ "," ++ (← go args[4]!).s ++ "}", 100⟩
  | ``Neg.neg, 3 => return ⟨"-" ++ (← go args[2]!).at 70, 65⟩
  | ``Inv.inv, 3 => return ⟨(← go args[2]!).at 76 ++ "^{-1}", 75⟩
  | ``Real.sqrt, 1 => return ⟨"\\sqrt{" ++ (← go args[0]!).s ++ "}", 100⟩
  | ``Real.exp, 1 | ``Complex.exp, 1 => return ⟨"e^{" ++ (← go args[0]!).s ++ "}", 75⟩
  | ``Real.pi, 0 => return ⟨"\\pi", 100⟩
  | ``Complex.I, 0 => return ⟨"i", 100⟩
  | ``abs, 4 => return ⟨"\\left|" ++ (← go args.back!).s ++ "\\right|", 100⟩
  | ``Norm.norm, 3 => return ⟨"\\left\\|" ++ (← go args.back!).s ++ "\\right\\|", 100⟩
  | ``Nat.factorial, 1 => return ⟨(← go args[0]!).at 100 ++ "!", 90⟩
  | ``And, 2 => bin " \\wedge " 35 36 35
  | ``Or, 2 => bin " \\vee " 30 31 30
  | ``Iff, 2 => bin " \\iff " 20 21 21
  | ``Not, 1 => return ⟨"\\neg " ++ (← go args[0]!).at 40, 40⟩
  | ``True, 0 => return ⟨"\\text{True}", 100⟩
  | ``False, 0 => return ⟨"\\text{False}", 100⟩
  | ``Exists, 2 => lambdaBoundedTelescope args[1]! 1 fun xs b => do
      return ⟨"\\exists " ++ (← go xs[0]!).s ++ ",\\; " ++ (← go b).s, 0⟩
  | ``Prod, 2 => bin " \\times " 35 36 36
  | ``Prod.mk, 4 => return ⟨"\\left(" ++ (← go args[2]!).s ++ ", " ++ (← go args[3]!).s ++ "\\right)", 100⟩
  | ``Membership.mem, 5 => return ⟨(← go args[4]!).at 51 ++ " \\in " ++ (← go args[3]!).at 51, 50⟩
  | ``Nat, 0 => return ⟨"\\mathbb{N}", 100⟩
  | ``Int, 0 => return ⟨"\\mathbb{Z}", 100⟩
  | ``Rat, 0 => return ⟨"\\mathbb{Q}", 100⟩
  | ``Real, 0 => return ⟨"\\mathbb{R}", 100⟩
  | ``Complex, 0 => return ⟨"\\mathbb{C}", 100⟩
  | ``Matrix, 3 => do
      let dim (x : Expr) : MetaM String := do
        if x.isAppOfArity ``Fin 1 then return (← go x.appArg!).s else return (← go x).s
      return ⟨"M_{" ++ (← dim args[0]!) ++ " \\times " ++ (← dim args[1]!) ++ "}(" ++ (← go args[2]!).s ++ ")", 100⟩
  | ``Matrix.SpecialLinearGroup, 5 => do
      let i := args[0]!
      let d := if i.isAppOfArity ``Fin 1 then i.appArg! else i
      return ⟨"\\mathrm{SL}_{" ++ (← go d).s ++ "}(" ++ (← go args[3]!).s ++ ")", 100⟩
  | ``Finset.sum, 5 | ``Finset.prod, 5 => do
      let op := if c == ``Finset.sum then "\\sum" else "\\prod"
      lambdaBoundedTelescope args[4]! 1 fun xs b => do
        let some x := xs[0]? | other e
        let x ← go x
        let s := args[3]!
        let lim ← if s.isAppOfArity ``Finset.range 1 then
            pure s!"_\{{x.s} < {(← go s.appArg!).s}}"
          else if s.getAppFn.isConstOf ``Finset.univ then pure s!"_\{{x.s}}"
          else pure s!"_\{{x.s} \\in {(← go s).s}}"
        return ⟨op ++ lim ++ " " ++ (← go b).at 67, 67⟩
  | ``intervalIntegral, _ =>
      if args.size == 7 then
        lambdaBoundedTelescope args[3]! 1 fun xs b => do
          let some x := xs[0]? | other e
          return ⟨"\\int_{" ++ (← go args[4]!).s ++ "}^{" ++ (← go args[5]!).s ++ "} " ++ (← go b).at 66 ++ " \\, d" ++ (← go x).s, 67⟩
      else other e
  | _, _ =>
    -- `Notebook.v3.f`, the symbols it depends on, and then what it is applied to
    for (n, d) in (sessionExt.getState (← getEnv)).1 do
      if d.const == c && args.size ≥ d.args.size then
        return ← applied (ident n.toString) (args.extract d.args.size args.size)
    if let some f := fns.lookup c then
      if args.size == (if c == ``Matrix.det then 6 else if c == ``Matrix.trace then 5 else 1) then
        let x ← go args.back!
        return ⟨f ++ (if x.prec ≥ 100 && !x.s.startsWith "\\left" then " " ++ x.s else "\\left(" ++ x.s ++ "\\right)"), 80⟩
    other e
where
  /-- `f 2` is f(2) -/
  applied (f : String) (args : Array Expr) : MetaM Out := do
    if args.isEmpty then return ⟨f, 100⟩
    let xs ← args.mapM fun x => return (← go x).s
    return ⟨f ++ "\\left(" ++ ", ".intercalate xs.toList ++ "\\right)", 100⟩
  other (e : Expr) : MetaM Out := do
    let s := (← withOptions (pp.explicit.set · false) (ppExpr e)).pretty 100000
    return if s.any (fun (c : Char) => c.isWhitespace || "^=<>∀∃".contains c) then ⟨code s, 60⟩ else ⟨Diagram.texify s, 100⟩

end Tex

/-- An elaborated term as LaTeX. -/
def toTex (e : Expr) : MetaM String := do
  let e ← instantiateMVars e
  try return (← Tex.go e).s catch _ => return Tex.code ((← ppExpr e).pretty 100000)

end Hypermathica
