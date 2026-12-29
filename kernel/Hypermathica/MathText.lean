/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

/-!
# Formulas in plain text, as LaTeX

SymLean prints its answers as text: `x*atan(x) - 1/2*log(1 + x^2)`, `x = 1 ∨ x = -1`,
`!![-2, 1; 3/2, -1/2]`. `mathToTex` parses that and typesets it. It is a parser of its own, for the
answer is a report and not a term in scope. Text it does not understand gives `none`, and is shown
as it is.
-/

public section

namespace Hypermathica

namespace MathText

private inductive Tok where
  | num (s : String) | id (s : String) | op (s : String)
  deriving BEq, Inhabited, Repr

private def digits := "0123456789"

private partial def lex (cs : List Char) (out : Array Tok) : Option (Array Tok) :=
  match cs with
  | [] => some out
  | c :: rest =>
    if c.isWhitespace then lex rest out
    else if c.isDigit then
      let ds := cs.takeWhile fun c => c.isDigit || c == '.'
      lex (cs.drop ds.length) (out.push (.num (String.ofList ds)))
    else if c.isAlpha || "αβγδεζηθικμνξπρστφχψω∞ℝℚℤℕℂ".contains c then
      let w := cs.takeWhile fun c => c.isAlphanum || c == '_' || c == '\'' || ("₀₁₂₃₄₅₆₇₈₉".contains c) || "αβγδεζηθικμνξπρστφχψω∞ℝℚℤℕℂ".contains c
      lex (cs.drop w.length) (out.push (.id (String.ofList w)))
    else match cs with
      | '!' :: '!' :: '[' :: r => lex r (out.push (.op "!!["))
      | '!' :: '[' :: r => lex r (out.push (.op "!["))
      | _ =>
        if "√+-*/^()[],;=<>≤≥≠∨∧¬±↦→|!∈{}:·∣".contains c then lex rest (out.push (.op c.toString)) else none

private def names : List (String × String) :=
  [("pi", "\\pi"), ("π", "\\pi"), ("∞", "\\infty"), ("alpha", "\\alpha"), ("α", "\\alpha"), ("β", "\\beta"), ("γ", "\\gamma"), ("δ", "\\delta"),
   ("ε", "\\varepsilon"), ("θ", "\\theta"), ("λ", "\\lambda"), ("μ", "\\mu"), ("ν", "\\nu"), ("ρ", "\\rho"), ("σ", "\\sigma"),
   ("τ", "\\tau"), ("φ", "\\varphi"), ("χ", "\\chi"), ("ψ", "\\psi"), ("ω", "\\omega"), ("ξ", "\\xi"), ("ζ", "\\zeta"), ("η", "\\eta"),
   ("κ", "\\kappa"), ("ι", "\\iota"), ("ℝ", "\\mathbb{R}"), ("ℚ", "\\mathbb{Q}"), ("ℤ", "\\mathbb{Z}"), ("ℕ", "\\mathbb{N}"), ("ℂ", "\\mathbb{C}")]

private def functions : List (String × String) :=
  [("sin", "\\sin"), ("cos", "\\cos"), ("tan", "\\tan"), ("log", "\\log"), ("atan", "\\arctan"), ("arctan", "\\arctan"),
   ("asin", "\\arcsin"), ("arcsin", "\\arcsin"), ("acos", "\\arccos"), ("arccos", "\\arccos"), ("sinh", "\\sinh"), ("cosh", "\\cosh"),
   ("tanh", "\\tanh"), ("gamma", "\\Gamma"), ("zeta", "\\zeta"), ("det", "\\det")]

/-- `c₁` is c with a subscript, and so is `x1`. A longer word is upright. -/
def name (s : String) : String :=
  match names.lookup s with
  | some t => t
  | none =>
    let cs := s.toList
    let base := cs.takeWhile fun c => !c.isDigit && !("₀₁₂₃₄₅₆₇₈₉".contains c)
    let sub := (cs.drop base.length).map fun c => if c.isDigit then c else Char.ofNat (c.toNat - 0x2080 + '0'.toNat)
    let b := String.ofList base
    let letters := base.filter (· != '\'')
    let b := (names.lookup b).getD (if letters.length ≤ 1 then b else "\\mathrm{" ++ b.replace "_" "\\_" ++ "}")
    if sub.isEmpty then b else b ++ "_{" ++ String.ofList sub ++ "}"

/-- LaTeX and the precedence of its outermost operator. -/
private abbrev Out := String × Nat

private def wrap (o : Out) (p : Nat) : String := if o.2 < p then "\\left(" ++ o.1 ++ "\\right)" else o.1

private abbrev P := StateT (List Tok) Option

private def peek : P (Option Tok) := return (← get).head?
private def next : P Unit := modify List.tail
private def eat (s : String) : P Unit := do
  if (← peek) == some (.op s) then next else failure

private def relation : String → Option String
  | "=" => some "=" | "<" => some "<" | ">" => some ">" | "≤" => some "\\le" | "≥" => some "\\ge" | "≠" => some "\\neq"
  | "∈" => some "\\in" | "↦" => some "\\mapsto" | "→" => some "\\to" | "∣" => some "\\mid" | _ => none

mutual
private partial def disj : P Out := do
  let mut a ← conj
  while (← peek) == some (.op "∨") do
    next
    a := (wrap a 1 ++ " \\;\\vee\\; " ++ wrap (← conj) 2, 1)
  return a

private partial def conj : P Out := do
  let mut a ← rel
  while (← peek) == some (.op "∧") do
    next
    a := (wrap a 2 ++ " \\;\\wedge\\; " ++ wrap (← rel) 3, 2)
  return a

private partial def rel : P Out := do
  if (← peek) == some (.op "¬") then
    next
    return ("\\neg " ++ wrap (← rel) 4, 3)
  let mut a ← sum
  repeat
    let some (.op o) ← peek | break
    let some r := relation o | break
    next
    a := (a.1 ++ " " ++ r ++ " " ++ (← sum).1, 3)
  return a

private partial def sum : P Out := do
  let mut a ← prod
  repeat
    let some (.op o) ← peek | break
    unless o == "+" || o == "-" || o == "±" do break
    next
    a := (wrap a 5 ++ (if o == "±" then " \\pm " else s!" {o} ") ++ wrap (← prod) 6, 5)
  return a

private partial def prod : P Out := do
  let mut a ← unary
  repeat
    let some (.op o) ← peek | break
    if o == "*" || o == "·" then
      next
      let b ← unary
      let r := wrap b 6
      -- a digit after a factor needs a dot, and so do two fractions
      let dot := r.front.isDigit || r.startsWith "-" || (r.startsWith "\\frac" && a.1.endsWith "}")
      a := (wrap a 6 ++ (if dot then " \\cdot " else " \\, ") ++ r, 6)
    else if o == "/" then
      next
      let b ← unary
      -- `-1/2` is minus a half
      a := if a.1.startsWith "-" && a.2 ≥ 5 then ("-\\frac{" ++ (a.1.drop 1).toString ++ "}{" ++ b.1 ++ "}", 5)
        else ("\\frac{" ++ a.1 ++ "}{" ++ b.1 ++ "}", 7)
    else break
  return a

private partial def unary : P Out := do
  if (← peek) == some (.op "-") then
    next
    let a ← unary
    return ("-" ++ wrap a 6, 5)
  power

private partial def power : P Out := do
  let a ← atom
  if (← peek) == some (.op "^") then
    next
    let e ← if (← peek) == some (.op "-") then unary else power
    return (wrap a 9 ++ "^{" ++ e.1 ++ "}", 8)
  if (← peek) == some (.op "!") then
    next
    return (wrap a 9 ++ "!", 9)
  return a

private partial def items (stop : String) : P (List String) := do
  if (← peek) == some (.op stop) then next; return []
  let a ← disj
  match ← peek with
  | some (.op ",") => next; return a.1 :: (← items stop)
  | some (.op s) => if s == stop then next; return [a.1] else failure
  | _ => failure

private partial def rows (row : List String) : P (List (List String)) := do
  let a ← disj
  match ← peek with
  | some (.op ",") => next; rows (row ++ [a.1])
  | some (.op ";") => next; return (row ++ [a.1]) :: (← rows [])
  | some (.op "]") => next; return [row ++ [a.1]]
  | _ => failure

private partial def atom : P Out := do
  let some t ← peek | failure
  next
  match t with
  | .num s => return (s, 10)
  | .id s =>
    if (← peek) == some (.op "(") then
      next
      let args ← items ")"
      let inner := ", ".intercalate args
      if s == "sqrt" then return ("\\sqrt{" ++ inner ++ "}", 10)
      if s == "exp" then return ("e^{" ++ inner ++ "}", 8)
      if s == "abs" then return ("\\left|" ++ inner ++ "\\right|", 10)
      if inner.length == 1 && (functions.lookup s).isSome then return ((functions.lookup s).getD "" ++ " " ++ inner, 8)
      return ((functions.lookup s).getD (name s) ++ "\\left(" ++ inner ++ "\\right)", 10)
    -- `exp x`, the way Lean writes it
    if s == "sqrt" || s == "exp" || s == "abs" || (functions.lookup s).isSome then
      let juxtaposed := match ← peek with
        | some (.num _) | some (.id _) => true
        | _ => false
      if juxtaposed then
        let a ← atom
        if s == "sqrt" then return ("\\sqrt{" ++ a.1 ++ "}", 10)
        if s == "exp" then return ("e^{" ++ a.1 ++ "}", 8)
        if s == "abs" then return ("\\left|" ++ a.1 ++ "\\right|", 10)
        return ((functions.lookup s).getD (name s) ++ " " ++ a.1, 8)
    return (name s, 10)
  | .op "(" => do
    -- the parentheses come back where the typeset form needs them
    let a ← disj
    eat ")"
    return a
  | .op "√" => do
    let a ← atom
    return ("\\sqrt{" ++ a.1 ++ "}", 10)
  | .op "|" => do
    let a ← disj
    eat "|"
    return ("\\left|" ++ a.1 ++ "\\right|", 10)
  | .op "!![" => do
    let rs ← rows []
    return ("\\begin{pmatrix}" ++ " \\\\ ".intercalate (rs.map (" & ".intercalate ·)) ++ "\\end{pmatrix}", 10)
  | .op "![" => return ("\\left(" ++ ", ".intercalate (← items "]") ++ "\\right)", 10)
  | .op "[" => return ("\\left[" ++ ", ".intercalate (← items "]") ++ "\\right]", 10)
  | .op "{" => return ("\\left\\{" ++ ", ".intercalate (← items "}") ++ "\\right\\}", 10)
  | _ => failure
end

end MathText

/-- A formula in plain text as LaTeX, if it is one. Two words side by side are prose. -/
def mathToTex (s : String) : Option String := do
  let ts ← MathText.lex s.toList #[]
  let (o, rest) ← MathText.disj.run ts.toList
  if rest.isEmpty then some o.1 else none

end Hypermathica
