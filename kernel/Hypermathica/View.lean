/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

public import Lean.Data.Json
public import Lean.Data.Json.FromToJson
public import LeanTikz.Spec

/-!
# Views: the one type of output

Everything a cell can answer with is a `View`: typeset mathematics, a diagram, a graph, a plot, a
scene, a certificate. A view is plain data and goes to the page as JSON. The page draws views and
knows no mathematics; Lean makes them and knows no pixels.

A type gets a picture of its own by an instance of `Render`, which can be declared in a notebook.
-/

public section

namespace Hypermathica

open Lean

/-- A curve or a set of points, with coordinates `x₀, y₀, x₁, y₁, ...`. `null` breaks the line. -/
structure Trace where
  label : String := ""
  points : Array (Option Float)
  /-- draw the points and do not join them -/
  dots : Bool := false
  deriving Inhabited, ToJson, FromJson

/-- A plot in the plane. -/
structure Plot where
  traces : Array Trace
  x : Float × Float
  y : Option (Float × Float) := none
  xlabel : String := ""
  ylabel : String := ""
  deriving Inhabited, ToJson, FromJson

/-- Things to look at in space. A `surface` is a grid of heights, row by row in `y`. -/
inductive Solid where
  | surface (x y : Float × Float) (nx ny : Nat) (z : Array (Option Float))
  | curve (points : Array (Float × Float × Float))
  | points (points : Array (Float × Float × Float))
  | mesh (vertices : Array (Float × Float × Float)) (faces : Array (Nat × Nat × Nat))
  deriving Inhabited, ToJson, FromJson

/-- A finite graph as it is drawn. `source` is the command that declares it, so that an edit of the
picture can be written back. -/
structure GraphPic where
  name : String := ""
  n : Nat
  edges : Array (Nat × Nat)
  labels : Array String := #[]
  /-- a position for each vertex, or empty to let the page lay it out -/
  positions : Array (Float × Float) := #[]
  /-- a colour class for each vertex, or empty -/
  colours : Array Nat := #[]
  deriving Inhabited, ToJson, FromJson

/-- How far an answer can be trusted. -/
inductive Trust where
  /-- the kernel checked a proof; `axioms` lists what it rests on -/
  | proved (statement : String) (tex : String) (by_ : String) (axioms : Array String)
  /-- computed by running compiled code: right if the compiler is -/
  | computed (how : String)
  /-- floating point, sampled, or drawn: a picture and not a claim -/
  | sampled (how : String)
  /-- shown as it was entered; nothing was claimed -/
  | shown
  deriving Inhabited, ToJson, FromJson

inductive View where
  | text (s : String)
  /-- Lean source -/
  | code (s : String)
  /-- display mathematics, as LaTeX -/
  | tex (s : String)
  | markdown (s : String)
  | svg (s : String)
  | diagram (spec : Json)
  | graph (g : GraphPic)
  | plot (p : Plot)
  | scene (s : Array Solid)
  | table (header : Array String) (rows : Array (Array View))
  | column (vs : Array View)
  /-- an answer: the input it answers, the answer, the trust in it, and what else there is to read -/
  | answer (input : View) (output : View) (trust : Trust) (details : Array (String × String))
  /-- a question for the AI, which the host application sends -/
  | ask (question : String)
  deriving Inhabited, ToJson, FromJson

/-- The marker before a view in a message. Commands send views to the page through Lean's own
message log, so views also appear, as text, in any other editor. -/
def viewMarker : String := "⟦view⟧"

universe u in
/-- How a value of `α` is shown. -/
class Render (α : Type u) where
  render : α → View

export Render (render)

instance : Render View := ⟨id⟩
instance : Render Plot := ⟨.plot⟩
instance : Render GraphPic := ⟨.graph⟩
instance : Render Solid := ⟨fun s => View.scene #[s]⟩

end Hypermathica
