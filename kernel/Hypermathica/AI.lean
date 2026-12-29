/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

public import Hypermathica.Cell
public meta import Hypermathica.Cell

/-!
# The AI

The AI is one more user of the notebook. It sees the cells and what they showed, and it can do what
a person can: run a cell, look something up, and write a cell. It cannot do more. In particular its
word counts for nothing here: a claim reaches the page as a cell, and Lean marks it as proved or not.

What the AI is told, and what it can do, is defined here, in Lean. The host application only carries
messages between the kernel and a model.
-/

public meta section

namespace Hypermathica

open Lean Elab Command Meta

/-- What the AI is told. -/
def systemPrompt : String :=
"You are the assistant inside Hypermathica, a notebook for mathematics that runs Lean 4 with Mathlib and the \
computer algebra system SymLean. The person writes cells; you see the cells with their results.

Lean decides what is true here. You propose, and Lean checks. So work through cells: before you state a \
mathematical result, run a cell that proves or computes it, and say which of the two it was. A result marked \
PROVED was checked by Lean's kernel. One marked computed or sampled was not. If you could not get something \
checked, say so plainly. Never write `sorry`, `axiom` or `native_decide` in a cell that you present as a proof.

What a cell can hold:
- any Lean 4 commands: `theorem`, `def`, `example`, `#check`, ... Mathlib is imported; do not write `import`. \
`Real`, `Matrix`, `MatrixGroups` are open. Definitions of earlier cells are in scope.
- a term by itself, to evaluate it: `(A * B)⁻¹`, `∑ i ∈ Finset.range 10, i^2`
- `A := [a b; c d] in SL(2, ℤ)`, a definition. Entries nobody declared become symbols, and the determinant \
condition becomes the hypothesis `hA`. `x := term` defines anything else. Matrices are `[1 2; 3 4]`.
- algebra: `factor e`, `expand e`, `simplify e`, `together e`, `apart e for x`, `diff e for x`, `integrate e for x`, \
`integrate e for x in [a, b]`, `solve e₁ = e₂ for x`, `solve e₁ = 0, e₂ = 0 for x, y`, `roots p = 0 for x`, `limit e for x → a`, \
`series e for x → 0, 5`, `sum e for k in [1, n]`, `minimize e for x`, `maximize e for x`, `dsolve y'' + y = 0 for y x`, \
`eigenvalues M`, `eigenvectors M`, `digits 30 e`
- pictures: `plot e₁, e₂ for x in [a, b]`, `plot3d e for x in [a, b], y in [c, d]`
- graphs: `graph G on 4 := 0-1, 1-2, 2-3, 3-0` declares `G : SimpleGraph (Fin 4)` and draws it
- commutative diagrams from the lean-tikz library: `diagram \"title\"` checks one, and `diagram? \"title\"` fills in \
what is missing

Use `run_cell` to try things: it changes nothing on the page. Use `write_cell` when the person should have the result \
in the notebook. A failed attempt is normal: read the error, and try again differently. Use `search_library` rather \
than guess the name of a lemma. Answer briefly, in Markdown, with formulas in $...$."

private def tool (name description : String) (props : List (String × String)) : Json :=
  json% {
    name: $(name), description: $(description),
    input_schema: { type: "object",
      properties: $(Json.mkObj (props.map fun (n, d) => (n, json% { type: "string", description: $(d) }))),
      required: $(props.map (·.1)), additionalProperties: false } }

/-- What the AI can do. `write_cell` is carried out by the page, after the kernel has run the cell. -/
def tools : Json := .arr #[
  tool "run_cell" "Run Lean or notebook input after the cells of the notebook, and read the result. Nothing is added to the page."
    [("source", "the text of the cell")],
  tool "write_cell" "Add a cell to the notebook, below the current one. It is run first; if it has an error, it is not added, and you get the error."
    [("source", "the text of the cell")],
  tool "search_library" "Search the names of the theorems and definitions of Mathlib, SymLean and Lean. Every word has to occur in the name. Gives names with their types."
    [("query", "words, separated by spaces, for example: continuous comp")],
  tool "describe" "The type, the documentation and the axioms of one declaration."
    [("name", "the full name, for example: Nat.exists_infinite_primes")]]

private def isInternal (n : Name) : Bool := n.isInternalDetail || (`Notebook).isPrefixOf n || (`_private).isPrefixOf n

/-- The names of a library, for searching: in lower case, and as they are. -/
def nameIndex (env : Environment) : Array (String × String) :=
  env.constants.map₁.fold (init := #[]) fun out n _ => if isInternal n then out else let s := n.toString; out.push (s.toLower, s)

/-- Names that have every word of the query, the shortest first. -/
def search (index : Array (String × String)) (query : String) (limit : Nat := 20) : Array String := Id.run do
  let words := (query.toLower.split fun c => c.isWhitespace || c == '.' || c == '_').toList.map (·.toString) |>.filter (!·.isEmpty)
  if words.isEmpty then return #[]
  let found := index.filter fun (s, _) => words.all fun w => s.contains w
  return (found.qsort fun a b => a.1.length < b.1.length || (a.1.length == b.1.length && a.2 < b.2)).extract 0 limit |>.map (·.2)

/-- Names one may be typing: they start with `p`, or a part of them does. -/
def completions (index : Array (String × String)) (p : String) (limit : Nat := 40) : Array String := Id.run do
  let q := p.toLower
  if q.isEmpty then return #[]
  let inner := "." ++ q
  let found := index.filterMap fun (s, n) =>
    if s.startsWith q then some (0, s.length, n) else if s.contains inner then some (1, s.length, n) else none
  return (found.qsort fun a b => a.1 < b.1 || (a.1 == b.1 && (a.2.1 < b.2.1 || (a.2.1 == b.2.1 && a.2.2 < b.2.2)))).extract 0 limit |>.map (·.2.2)

/-- Runs `x` in the state of a notebook, and changes nothing. -/
def inspect {α} (st : Command.State) (x : MetaM α) : IO α := do
  let ctx : Command.Context := { cmdPos := 0, fileName := "<cell>", fileMap := default, snap? := none, cancelTk? := none }
  match ← EIO.toIO' ((liftTermElabM (liftM x) |>.run ctx).run st) with
  | .ok (a, _) => return a
  | .error e => throw <| IO.userError (← e.toMessageData.toString)

def describe (st : Command.State) (name : String) : IO String := inspect st do
  let n := name.trimAscii.toString.toName
  let n ← try realizeGlobalConstNoOverload (mkIdent n) catch _ => pure n
  let some i := (← getEnv).find? n | return s!"there is no declaration `{name}`"
  -- the environment holds the statements of theorems without their proofs, as if they were axioms
  let kind := if wasOriginallyTheorem (← getEnv) n then "theorem" else match i with
    | .thmInfo _ => "theorem" | .defnInfo _ => "def" | .axiomInfo _ => "axiom" | .inductInfo _ => "inductive" | .ctorInfo _ => "constructor"
    | .opaqueInfo _ => "opaque" | .recInfo _ => "recursor" | .quotInfo _ => "quotient"
  let doc := match ← findDocString? (← getEnv) n with | some d => "\n" ++ d.trimAscii.toString | none => ""
  let ax ← collectAxioms n
  return s!"{kind} {(privateToUserName? n).getD n} : {(← ppExpr i.type).pretty}{doc}\naxioms: {ax.toList}"

/-- Carries out a tool that needs only the kernel. -/
def runTool (st : Command.State) (index : Unit → Array (String × String)) (name : String) (input : Json) (cancel : Option IO.CancelToken := none) : IO (String × Bool) := do
  let arg (k : String) : IO String := match input.getObjValAs? String k with
    | .ok s => pure s
    | .error _ => throw <| IO.userError s!"the tool `{name}` needs the text `{k}`"
  match name with
  | "run_cell" | "write_cell" =>
    let (_, items) ← runCell st (← arg "source") cancel
    let text := if items.isEmpty then "accepted; nothing to show" else "\n\n".intercalate (items.toList.map Item.plain)
    return (text, items.any Item.isError)
  | "search_library" =>
    let ns := search (index ()) (← arg "query")
    if ns.isEmpty then return ("nothing found; try fewer or shorter words", false)
    let lines ← inspect st <| ns.mapM fun n => do
      let some i := (← getEnv).find? n.toName | return ""
      return s!"{n} : {((← ppExpr i.type).pretty.take 400)}"
    return ("\n".intercalate lines.toList, false)
  | "describe" => return (← describe st (← arg "name"), false)
  | _ => return (s!"there is no tool `{name}`", true)

end Hypermathica
