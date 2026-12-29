/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

public import Hypermathica.Eval
public meta import Hypermathica.Eval

/-!
# Graphs

    graph G := 0-1, 1-2, 2-3, 3-0

declares the graph as a Lean definition, `G : SimpleGraph (Fin 4)`, and draws it. The picture can be
edited, and an edit writes this line again. What the report says of the graph is a theorem where
Lean decides it (`decide +kernel`: the kernel runs the check, and no compiler is trusted), and says
so where it is only computed.
-/

public meta section

namespace Hypermathica

open Lean Elab Command Term Meta

syntax edgeStx := num "-" num
syntax vertexPos := "(" term ", " term ")"

/-- The edges of a graph on `0, ..., n-1`, and how it was drawn. -/
structure GraphDecl where
  name : Name
  n : Nat
  edges : Array (Nat × Nat)
  positions : Array (Float × Float) := #[]

/-! ## Plain algorithms: they propose, `decide` checks -/

namespace GraphAlg

def adj (n : Nat) (es : Array (Nat × Nat)) : Array (Array Nat) := Id.run do
  let mut a := Array.replicate n #[]
  for (u, v) in es do
    a := (a.modify u (·.push v)).modify v (·.push u)
  return a

def distances (a : Array (Array Nat)) (s : Nat) : Array (Option Nat) := Id.run do
  let mut d := (Array.replicate a.size none).set! s (some 0)
  let mut queue := #[s]
  let mut i := 0
  while i < queue.size do
    let u := queue[i]!
    i := i + 1
    for v in a[u]! do
      if d[v]!.isNone then
        d := d.set! v (some (d[u]!.getD 0 + 1))
        queue := queue.push v
  return d

/-- A colouring with `k` colours, by backtracking, with a limit on the steps. -/
partial def colour (a : Array (Array Nat)) (k : Nat) : Option (Array Nat) :=
  (go 0 (Array.replicate a.size k)).run' 200000 |>.join
where
  go (v : Nat) (c : Array Nat) : StateT Nat Option (Option (Array Nat)) := do
    if v == a.size then return some c
    -- symmetry: a new colour is the next one
    let used := (c.extract 0 v).foldl (fun m x => max m (x + 1)) 0
    for x in [0:min k (used + 1)] do
      if (← get) == 0 then failure
      modify (· - 1)
      if a[v]!.all (fun u => u ≥ v || c.getD u k != x) then
        if let some r ← go (v + 1) (c.set! v x) then return some r
    return none

def clique (a : Array (Array Nat)) : Array Nat := Id.run do
  let mut best := #[]
  -- greedy from every vertex and neighbour: a proposal, and exact on small graphs
  for s in [0:a.size] do
    for t in a[s]! do
      let mut c := #[s, t]
      for v in a[s]! do
        if !c.contains v && c.all (fun u => a[u]!.contains v) then c := c.push v
      if c.size > best.size then best := c
    if best.isEmpty then best := #[s]
  return best

def girth (a : Array (Array Nat)) : Option Nat := Id.run do
  let mut best : Option Nat := none
  for s in [0:a.size] do
    let mut d := (Array.replicate a.size none).set! s (some 0)
    let mut parent := Array.replicate a.size a.size
    let mut queue := #[s]
    let mut i := 0
    while i < queue.size do
      let u := queue[i]!
      i := i + 1
      for v in a[u]! do
        match d[v]! with
        | none =>
          d := d.set! v (some (d[u]!.getD 0 + 1))
          parent := parent.set! v u
          queue := queue.push v
        | some k =>
          if parent[u]! != v then
            let c := k + d[u]!.getD 0 + 1
            if best.all (c < ·) then best := some c
  return best

end GraphAlg

/-- The Lean source of the definition. -/
def GraphDecl.source (g : GraphDecl) : String :=
  let es := ", ".intercalate (g.edges.toList.map fun (u, v) => s!"({u}, {v})")
  s!"abbrev {g.name} : SimpleGraph (Fin {g.n}) :=\n  SimpleGraph.fromRel fun u v => (u, v) ∈ ([{es}] : List (Fin {g.n} × Fin {g.n}))"

/-- The command that declares it: what an edit of the picture writes back. -/
def GraphDecl.command (g : GraphDecl) : String :=
  let es := ", ".intercalate (g.edges.toList.map fun (u, v) => s!"{u}-{v}")
  s!"graph {g.name} on {g.n} := {es}"

def GraphDecl.pic (g : GraphDecl) (colours : Array Nat := #[]) : GraphPic :=
  { name := g.name.toString, n := g.n, edges := g.edges, positions := g.positions, colours }

/-- Declares the graph and reports on it. -/
def elabGraph (ref : Syntax) (g : GraphDecl) : TermElabM Entry := do
  for (u, v) in g.edges do
    if u == v then throwErrorAt ref "{u}-{v} is a loop, and a simple graph has none"
    if u ≥ g.n || v ≥ g.n then throwErrorAt ref "{u}-{v}: the vertices are 0, ..., {g.n - 1}"
  let fin := Syntax.mkNatLit g.n
  let pairs ← g.edges.mapM fun (u, v) => `(term| ($(Syntax.mkNatLit u), $(Syntax.mkNatLit v)))
  let stx ← `((SimpleGraph.fromRel fun u v => (u, v) ∈ ([$pairs,*] : List (Fin $fin × Fin $fin)) : SimpleGraph (Fin $fin)))
  let e ← elabTerm stx none
  synthesizeSyntheticMVarsNoPostponing
  let entry ← define g.name (← instantiateMVars e) (reducible := true)
  -- whether two vertices are joined can be decided; Lean is told so once, for every computation
  let Ge ← entry.toExpr g.name
  let adj ← mkAppM ``SimpleGraph.Adj #[Ge]
  let instTy ← mkAppM ``DecidableRel #[adj]
  let inst ← instantiateMVars (← elabTermEnsuringType (← `(fun u v => inferInstanceAs (Decidable (SimpleGraph.Adj $stx u v)))) instTy)
  synthesizeSyntheticMVarsNoPostponing
  let instName := entry.const ++ `instDecidableAdj
  addAndCompile <| .defnDecl { name := instName, levelParams := [], safety := .safe, hints := .abbrev, type := instTy, value := ← instantiateMVars inst }
  setReducibleAttribute instName
  addInstance instName .global 1000
  let G ← exprToSyntax Ge
  let shown := mkIdent g.name
  let a := GraphAlg.adj g.n g.edges
  let mut rows : Array (Array View) := #[]
  let claim (label : String) (value : String) (p : Term) (limit : Nat := 24) : TermElabM (Array View) := do
    let p ← elabTerm p (mkSort 0)
    synthesizeSyntheticMVarsNoPostponing
    let p ← instantiateMVars p
    -- checking takes longer the more vertices there are, and an answer should not keep one waiting
    let how ← if g.n > limit then pure "computed" else match ← proveBy p #["decide +kernel"] with
      | some (_, _) => pure "proved"
      | none => pure "computed"
    return #[.text label, .text value, .code ((← ppExpr p).pretty 200), .text how]
  let distinct := g.edges.foldl (fun (s : Array (Nat × Nat)) (u, v) => let e := (min u v, max u v); if s.contains e then s else s.push e) #[]
  let m := distinct.size
  rows := rows.push #[.text "vertices", .text s!"{g.n}", .code s!"Fintype.card (Fin {g.n}) = {g.n}", .text "proved"]
  rows := rows.push (← claim "edges" s!"{m}" (← `(($G).edgeFinset.card = $(Syntax.mkNatLit m))))
  let degs := a.map (·.toList.eraseDups.length)
  let degTerms := degs.map fun d => (Syntax.mkNatLit d : Term)
  rows := rows.push (← claim "degrees" (", ".intercalate (degs.toList.map toString))
    (← `(∀ v, ($G).degree v = (![$[$degTerms],*] : Fin $fin → ℕ) v)))
  let dist := (Array.range g.n).map (GraphAlg.distances a)
  let connected := g.n > 0 && dist.all (·.all (·.isSome))
  rows := rows.push (← if connected then claim "connected" "yes" (← `(($G).Connected)) 12 else claim "connected" "no" (← `(¬ ($G).Connected)) 12)
  let tri := Id.run do
    let mut t := 0
    for u in [0:g.n] do for v in [u+1:g.n] do for w in [v+1:g.n] do
      if a[u]!.contains v && a[v]!.contains w && a[u]!.contains w then t := t + 1
    return t
  rows := rows.push (← if tri == 0 then claim "triangles" "0" (← `(∀ u v w, ($G).Adj u v → ($G).Adj v w → ¬ ($G).Adj u w)) 16
    else claim "triangles" s!"{tri}" (← `((($G).cliqueFinset 3).card = $(Syntax.mkNatLit tri))) 8)
  -- the chromatic number: a colouring from above, a clique or an exhausted search from below
  let mut colours : Array Nat := #[]
  if let some k := (List.range (g.n + 1)).find? fun k => (GraphAlg.colour a k).isSome then
    colours := (GraphAlg.colour a k).getD #[]
    let cs := colours.map fun c => (Syntax.mkNatLit c : Term)
    let kl := Syntax.mkNatLit k
    let p ← elabTerm (← `(($G).Colorable $kl)) (mkSort 0)
    let up ← if g.n == 0 || g.n > 24 then pure none else do
      let t ← `(⟨SimpleGraph.Coloring.mk (![$[$cs],*] : Fin $fin → Fin $kl) (by decide +kernel)⟩)
      try
        let pf ← withoutErrToSorry do
          let e ← elabTermEnsuringType t p
          synthesizeSyntheticMVarsNoPostponing
          instantiateMVars e
        check pf
        pure (some pf)
      catch _ => pure none
    rows := rows.push #[.text s!"{k}-colourable", .text "yes", .code ((← ppExpr p).pretty 200), .text (if up.isSome then "proved" else "computed")]
    let c := GraphAlg.clique a
    let lower := if k ≤ 1 then "" else if c.size ≥ k then s!"a clique of {c.size}" else "no colouring with fewer was found by a complete search"
    rows := rows.push #[.text "chromatic number", .text s!"{k}", .text lower, .text "computed"]
  match GraphAlg.girth a with
  | some k => rows := rows.push #[.text "girth", .text s!"{k}", .text "the shortest cycle", .text "computed"]
  | none => rows := rows.push #[.text "girth", .text "∞", .text (if connected then "a tree" else "a forest"), .text "computed"]
  if connected then
    let diam := dist.foldl (fun m d => d.foldl (fun m x => max m (x.getD 0)) m) 0
    rows := rows.push #[.text "diameter", .text s!"{diam}", .text "", .text "computed"]
  logView ref (.answer (.tex (Tex.ident shown.getId.toString)) (.column #[.graph (g.pic colours), .table #["", "", "in Lean", ""] rows]) .shown
    #[("Definition", g.source), ("Type", s!"SimpleGraph (Fin {g.n})")])
  return entry

/-- A graph value, for example `Gᶜ`: its edges by running its adjacency, if that can be decided. -/
def graphView? (e : Expr) : TermElabM (Option View) := do
  let ty ← whnfR (← inferType e)
  unless ty.isAppOfArity ``SimpleGraph 1 && (ty.appArg!).isAppOfArity ``Fin 1 do return none
  let some n ← (Meta.evalNat (ty.appArg!).appArg!).run | return none
  let G ← exprToSyntax e
  let nl := Syntax.mkNatLit n
  let v ← elabTermEnsuringType (← `(View.graph { n := $nl, edges := ((List.finRange $nl).flatMap fun u => (List.finRange $nl).filterMap fun v =>
    if u < v ∧ ($G).Adj u v then some (u.val, v.val) else none).toArray })) (mkConst ``View)
  synthesizeSyntheticMVarsNoPostponing
  some <$> evalView (← instantiateMVars v)

end Hypermathica
