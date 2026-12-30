/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

public import Hypermathica.MathText
public import Hypermathica.Plot
public import Hypermathica.Graph
public meta import Hypermathica.MathText
public meta import Hypermathica.Plot
public meta import Hypermathica.Graph

/-!
# What can be typed into a cell

A cell holds Lean commands, and lines that are not commands. Those are an `hyperInput`:

    A * B                             a term: evaluate it
    A := [a b; c d] in SL(2, ℤ)       a definition
    factor x^4 - 1                    algebra, by SymLean
    integrate x * exp x for x in [0, 1]
    solve x^2 = 2 for x
    plot sin x for x in [-π, π]
    graph G := 0-1, 1-2, 2-0
    ask "is A * B the identity?"      a question for the AI

The words are not reserved: `factor` is still a name in any other place.
-/

public meta section

namespace Hypermathica

open Lean Elab Command Term Meta

/-- A term that ends at the word `for`. Without this, `sin x for x in ...` reads on into Lean's own
`for x in xs do`, as an argument of `sin x`. -/
@[run_parser_attribute_hooks]
def beforeFor : Lean.Parser.Parser := Lean.Parser.withForbidden "for" Lean.Parser.termParser

declare_syntax_cat hyperInput (behavior := both)

/-- A line of a cell that is not a Lean command. -/
syntax (name := hyperCmd) "#hyper " hyperInput : command

syntax realInterval := "[" term ", " term "]"

syntax (name := inTerm) (priority := low) term : hyperInput
syntax (name := inDefine) (priority := high) ident " := " term (" in " term)? : hyperInput
syntax (name := inFactor) (priority := high) &"factor " term : hyperInput
syntax (name := inExpand) (priority := high) &"expand " term : hyperInput
syntax (name := inSimplify) (priority := high) &"simplify " term : hyperInput
syntax (name := inTogether) (priority := high) &"together " term : hyperInput
syntax (name := inApart) (priority := high) &"apart " beforeFor " for " ident : hyperInput
syntax (name := inDiff) (priority := high) &"diff " beforeFor " for " ident : hyperInput
syntax (name := inIntegrate) (priority := high) &"integrate " beforeFor " for " ident (" in " realInterval)? : hyperInput
syntax (name := inSolve) (priority := high) &"solve " sepBy1(beforeFor, ", ") " for " ident,+ : hyperInput
syntax (name := inRoots) (priority := high) &"roots " beforeFor " for " ident : hyperInput
syntax (name := inLimit) (priority := high) &"limit " beforeFor " for " ident " → " term : hyperInput
syntax (name := inSeries) (priority := high) &"series " beforeFor " for " ident " → " term:max ", " num : hyperInput
syntax (name := inSum) (priority := high) &"sum " beforeFor " for " ident " in " "[" term ", " (term <|> "∞") "]" : hyperInput
syntax (name := inMinimize) (priority := high) &"minimize " beforeFor " for " ident : hyperInput
syntax (name := inMaximize) (priority := high) &"maximize " beforeFor " for " ident : hyperInput
syntax (name := inDsolve) (priority := high) &"dsolve " beforeFor " for " ident ident : hyperInput
syntax (name := inEigenvalues) (priority := high) &"eigenvalues " term : hyperInput
syntax (name := inEigenvectors) (priority := high) &"eigenvectors " term : hyperInput
syntax (name := inDigits) (priority := high) &"digits " num term:max : hyperInput
syntax (name := inPlot) (priority := high) &"plot " beforeFor,+ " for " ident " in " realInterval : hyperInput
syntax (name := inPlot3d) (priority := high) &"plot3d " beforeFor " for " ident " in " realInterval ", " ident " in " realInterval : hyperInput
syntax (name := inGraph) (priority := high) &"graph " ident (&" on " num)? " := " edgeStx,* (&" at " vertexPos+)? : hyperInput
syntax (name := inAsk) (priority := high) &"ask " str : hyperInput

/-! ## SymLean -/

/-- Reads one line, `Output (...): value`, of a report. The label may have parentheses in it. -/
private def field? (report label : String) : Option (String × String) := do
  for l in report.splitOn "\n" do
    if l.startsWith (label ++ " (") then
      let rest := (l.drop (label.length + 2)).toString
      let i ← (rest.splitOn "): ")[0]?
      let v := "): ".intercalate ((rest.splitOn "): ").drop 1)
      return (i, v.trimAscii.toString)
    if l.startsWith (label ++ ": ") then return ("", (l.drop (label.length + 2)).toString.trimAscii.toString)
  none

/-- The statement of the theorem behind a report, from its proof evidence. -/
private def statement? (report : String) : Option String := do
  if let some (_, t) := field? report "Theorem" then return t
  let parts := report.splitOn "Proposition: "
  let p ← parts[1]?
  let p ← (p.splitOn "Validation:")[0]?
  return (" ".intercalate ((p.splitOn "\n").map (·.trimAscii.toString))).trimAscii.toString

private def texOr (s : String) : View :=
  -- `min = 3 at x = 2`
  match (s.splitOn " at ").mapM mathToTex with
  | some ts => .tex (" \\;\\text{ at }\\; ".intercalate ts)
  | none => .text s

/-- Turns a SymLean report into an answer. The proof is SymLean's, and the kernel has checked it:
`#cas` prints an answer only then. -/
def casView (input : Option String) (report : String) : Option View := do
  let (kind, out) ← field? report "Output"
  let inp := input.map View.tex |>.getD <| match field? report "Input" with
    | some (_, i) => texOr i
    | none => .text ""
  let mut more := #[("What", kind)]
  for l in ["Domain", "Conditions", "Primitive"] do
    if let some (_, v) := field? report l then more := more.push (l, v)
  let visible := (report.splitOn "[CAS.Command.details]")[0]!
  let stmt := (statement? report).getD out
  more := more.push ("Report", visible.trimAscii.toString)
  return .answer inp (texOr out) (.proved stmt ((mathToTex out).getD "") "SymLean" #[]) more

/-- A term with the definitions of the notebook written out, for SymLean, which reads syntax. -/
private def inlineSession (t : Term) : CommandElabM Term := do
  let table := (sessionExt.getState (← getEnv)).1
  let r ← t.raw.replaceM fun s => do
    if s.isIdent then
      if let some d := table.find? s.getId then
        let v ← liftTermElabM do
          let some i := (← getEnv).find? d.const | return none
          let body := i.value!
          if d.args.isEmpty then return some (← PrettyPrinter.delab (← unfoldSession body))
          lambdaTelescope body fun _ b => return some (← PrettyPrinter.delab (← unfoldSession b))
        if let some v := v then return some (← `(($v))).raw
    return none
  return ⟨r⟩

/-- Runs a `#cas` command, and shows its report as an answer. -/
def runCas (ref : Syntax) (input : Option String) (cmd : Syntax) : CommandElabM Unit := do
  -- SymLean reads names, so they must be plain ones, without the marks of a quotation
  let cmd ← cmd.replaceM fun s => return match s with
    | .ident i r n _ => if n.hasMacroScopes then some (.ident i r n.eraseMacroScopes []) else none
    | _ => none
  let old := (← get).messages
  modify ({ · with messages := {} })
  try elabCommand cmd
  finally
    let new := (← get).messages.toList
    modify ({ · with messages := old })
    for m in new do
      let s ← m.data.toString
      if m.severity matches .information then
        match casView input s with
        | some v => logView ref v
        | none => logInfoAt ref m.data
      else logMessage m

/-- The input as it was meant, typeset with the operator in front. -/
private def inputTex (t : Term) (f : String → String) : CommandElabM (Option String) := do
  let s := (t.raw.unsetTrailing.reprint.getD "").trimAscii.toString
  return some (f ((mathToTex s).getD (Tex.code s)))

private def tx (t : Syntax) : String :=
  let s := (t.unsetTrailing.reprint.getD "").trimAscii.toString
  (mathToTex s).getD (Tex.code s)

/-- SymLean reads `!![...]`. The names of the notebook are elaborated, not inlined as text: text loses
the type, and `3 - 4` without one is a subtraction of naturals. -/
def casMatrix (t : Term) : CommandElabM Term := do
  runTermElabM fun _ => withInput t fun e => do
    let e ← unfoldSession e
    let some (M, m, n, R) ← asMatrix? e (← inferType e) | throwErrorAt t "this is not a matrix with numbers for its dimensions"
    PrettyPrinter.delab (← evalMatrix M m n R)

/-- Parentheses around a sum that stands behind an operator. -/
private def sumParen (t : Term) (s : String) : String :=
  let k := t.raw.getKind
  if k == `«term_+_» || k == `«term_-_» then "\\left(" ++ s ++ "\\right)" else s

/-! ## Dispatch -/

elab_rules : command
  | `(#hyper $t:term) => runTermElabM fun _ => do
    let v ← withInput t fun e => do
      if let some v ← graphView? (← unfoldSession e) then
        return .answer (.tex (← toTex e)) v .shown #[("Type", (← ppExpr (← inferType e)).pretty)]
      answer e
    logView t v
  | `(#hyper $x:ident := $t) => elabDefine x t
  | `(#hyper $x:ident := $t in $S) => elabDefineIn x t S
  | `(#hyper factor $t) => do let t' ← inlineSession t; runCas t (← inputTex t id) (← `(#cas [factor] ($t')))
  | `(#hyper expand $t) => do let t' ← inlineSession t; runCas t (← inputTex t id) (← `(#cas [expand] ($t')))
  | `(#hyper simplify $t) => do let t' ← inlineSession t; runCas t (← inputTex t id) (← `(#cas [simplify] ($t')))
  | `(#hyper together $t) => do let t' ← inlineSession t; runCas t (← inputTex t id) (← `(#cas [together] ($t')))
  | `(#hyper apart $t for $x:ident) => do let t' ← inlineSession t; runCas t (← inputTex t id) (← `(#cas [apart $x:ident] ($t')))
  | `(#hyper diff $t for $x:ident) => do
    let t' ← inlineSession t
    runCas t (← inputTex t fun s => "\\frac{d}{d" ++ tx x ++ "}\\left(" ++ s ++ "\\right)") (← `(#cas [derive $x:ident] ($t')))
  | `(#hyper integrate $t for $x:ident) => do
    let t' ← inlineSession t
    runCas t (← inputTex t fun s => "\\int " ++ sumParen t s ++ " \\, d" ++ tx x) (← `(#cas [integrate $x:ident] ($t')))
  | `(#hyper integrate $t for $x:ident in [$a, $b]) => do
    let t' ← inlineSession t
    let show_ ← inputTex t fun s => "\\int_{" ++ tx a ++ "}^{" ++ tx b ++ "} " ++ sumParen t s ++ " \\, d" ++ tx x
    -- a closed form if there is one, and otherwise a number with a proved error
    let old := (← get).messages
    modify ({ · with messages := {} })
    runCas t show_ (← `(#cas [integrate $x:ident in [$a:term, $b:term]] ($t')))
    if (← get).messages.hasErrors then
      let exact_ := (← get).messages
      modify ({ · with messages := {} })
      runCas t show_ (← `(#cas [nintegrate $x:ident in [$a, $b]] ($t')))
      if (← get).messages.hasErrors then modify ({ · with messages := exact_ })
    modify fun s => { s with messages := old ++ s.messages }
  | `(#hyper solve $ts,* for $xs,*) => do
    let ts' ← ts.getElems.mapM fun t => inlineSession t
    let shown := some (",\\; ".intercalate (ts.getElems.map (tx ·.raw)).toList)
    let some x := xs.getElems[0]? | throwUnsupportedSyntax
    let some t := ts'[0]? | throwUnsupportedSyntax
    if xs.getElems.size == 1 && ts'.size == 1 then runCas ts.getElems[0]! shown (← `(#cas [solve $x:ident] ($t)))
    else
      let rest : Array Ident := xs.getElems.extract 1 xs.getElems.size
      -- a system is one conjunction
      let sys ← (ts'.extract 1 ts'.size).foldlM (fun a b => `($a ∧ $b)) t
      if rest.isEmpty then runCas ts.getElems[0]! shown (← `(#cas [solve $x:ident] ($sys)))
      else runCas ts.getElems[0]! shown (← `(#cas [solve $x:ident, $rest,*] ($sys)))
  | `(#hyper roots $t for $x:ident) => do let t' ← inlineSession t; runCas t (← inputTex t id) (← `(#cas [roots $x:ident] ($t')))
  | `(#hyper limit $t for $x:ident → $a) => do
    let t' ← inlineSession t
    runCas t (← inputTex t fun s => "\\lim_{" ++ tx x ++ " \\to " ++ tx a ++ "} " ++ sumParen t s) (← `(#cas [limit $x:ident → $a] ($t')))
  | `(#hyper series $t for $x:ident → $a, $n) => do let t' ← inlineSession t; runCas t (← inputTex t id) (← `(#cas [series $x:ident $a:term $n] ($t')))
  | `(#hyper sum $t for $k:ident in [$a, ∞]) => do
    let t' ← inlineSession t
    runCas t (← inputTex t fun s => "\\sum_{" ++ tx k ++ "=" ++ tx a ++ "}^{\\infty} " ++ s) (← `(#cas [sum $k ($a) ∞] ($t')))
  | `(#hyper sum $t for $k:ident in [$a, $b:term]) => do
    let t' ← inlineSession t
    let atom (t : Term) : CommandElabM Term := if t.raw.isIdent || t.raw.isNatLit?.isSome then pure t else `(($t))
    runCas t (← inputTex t fun s => "\\sum_{" ++ tx k ++ "=" ++ tx a ++ "}^{" ++ tx b ++ "} " ++ sumParen t s) (← `(#cas [sum $k $(← atom a) $(← atom b)] ($t')))
  | `(#hyper minimize $t for $x:ident) => do let t' ← inlineSession t; runCas t (← inputTex t id) (← `(#cas [minimize $x:ident] ($t')))
  | `(#hyper maximize $t for $x:ident) => do let t' ← inlineSession t; runCas t (← inputTex t id) (← `(#cas [maximize $x:ident] ($t')))
  | `(#hyper dsolve $t for $y:ident $x:ident) => do runCas t (← inputTex t id) (← `(#cas [dsolve $y $x] ($t)))
  | `(#hyper eigenvalues $t) => do let M ← casMatrix t; runCas t none (← `(#cas [eigenvalues] $M))
  | `(#hyper eigenvectors $t) => do let M ← casMatrix t; runCas t none (← `(#cas [eigenvectors] $M))
  | `(#hyper digits $n $t) => do let t' ← inlineSession t; runCas t (← inputTex t id) (← `(#cas [N $n] ($t')))
  | `(#hyper plot $ts,* for $x:ident in [$a, $b]) => runTermElabM fun _ => do
    logView (← getRef) (← plotView x ts.getElems a b)
  | `(#hyper plot3d $t for $x:ident in [$a, $b], $y:ident in [$c, $d]) => runTermElabM fun _ => do
    logView (← getRef) (← plot3dView x y t a b c d)
  | `(#hyper graph $g $[on $n]? := $es,* $[at $ps*]?) => do
   let entry ← runTermElabM fun _ => do
    let edges ← es.getElems.mapM fun e => match e with
      | `(edgeStx| $u:num - $v:num) => pure (u.getNat, v.getNat)
      | _ => throwUnsupportedSyntax
    let top := edges.foldl (fun m (u, v) => max m (max u v + 1)) 0
    let positions ← (ps.getD #[]).mapM fun p => match p with
      | `(vertexPos| ($x, $y)) => return (← evalFloat x, ← evalFloat y)
      | _ => throwUnsupportedSyntax
    let n := (n.map (·.getNat)).getD (max top positions.size)
    elabGraph (← getRef) { name := g.getId, n, edges, positions }
   openEntry g.getId entry
  | `(#hyper ask $q) => logView q (.ask q.getString)

end Hypermathica
