/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
import Hypermathica
import LeanTikz

/-! What cells show, and how far each answer can be trusted. The cells of a notebook run in order. -/

open Lean Elab Command Hypermathica

/-- Runs the cells one after another. `want` lists, for each, pieces of text that must appear. -/
def notebook (cells : List (String × List String)) : CommandElabM Unit := do
  let (st, first) ← liftIO <| initialState (← getEnv)
  if first.any Item.isError then throwError "the start: {first.map Item.plain}"
  let mut st := st
  for (source, want) in cells do
    let (st', items) ← liftIO <| runCell st source
    st := st'
    let got := ("\n".intercalate (items.toList.map Item.plain)).replace " \\," ""
    for w in want do
      let (no, w) := if w.startsWith "NOT " then (true, (w.drop 4).toString) else (false, w)
      if decide ((got.splitOn w).length > 1) == no then
        logError m!"{source}\n{if no then "must not show" else "must show"} {w}\nbut it shows\n{got}"

-- matrices in SL(2, ℤ)
run_cmd notebook [
  ("A := [a b; c d] in SL(2, ℤ)\nB := [e f; g h] in SL(2, ℤ)", ["\\begin{pmatrix}a & b \\\\ c & d\\end{pmatrix}", "NOT error"]),
  ("A * B", ["a e + b g & a f + b h \\\\ c e + d g & c f + d h", "PROVED"]),
  ("[a b; c d] * [e f; g h]", ["a e + b g & a f + b h", "PROVED"]),
  ("A⁻¹", ["d & -b \\\\ -c & a", "PROVED"]),
  ("(A * B).val.det", ["==> $1$", "PROVED"]),
  ("theorem t : (A * B).val.det = 1 := (A * B).2", ["PROVED by your proof"]),
  -- the determinant is 2, so there is no such matrix
  ("W := [1 1; 0 2] in SL(2, ℤ)", ["error"]),
  -- a later definition hides the symbol of the same name
  ("f := fun x : ℝ => x^2\nf 2", ["f\\left(2\\right)", "$4$", "PROVED"])]

-- the algebra system, and that a false statement is not an answer
run_cmd notebook [
  ("factor x^4 - 1", ["x^{2} + 1", "PROVED"]),
  ("integrate x * exp x for x", ["PROVED"]),
  ("limit sin x / x for x → 0", ["$1$", "PROVED"]),
  ("sum 1/k^2 for k in [1, ∞]", ["\\pi^{2}", "PROVED"]),
  ("theorem no : (1 : ℕ) = 2 := by decide", ["error", "NOT PROVED"]),
  ("theorem hole : (1 : ℕ) = 2 := by sorry", ["sorry", "NOT PROVED"]),
  ("axiom cheat : (1 : ℕ) = 2\ntheorem cheated : (1 : ℕ) = 2 := cheat", ["your proof assumes cheat", "NOT PROVED"]),
  ("nonsense_name + 1 +", ["error"])]

-- the rationals of a named matrix stay rationals: `1 - 5` is not 0
run_cmd notebook [
  ("A := ([1 0; 0 4] : Matrix (Fin 2) (Fin 2) ℚ)\nB := ([5 0; 0 5] : Matrix (Fin 2) (Fin 2) ℚ)\neigenvalues (A - B)", ["\\left[-4, -1\\right]", "PROVED"]),
  ("D := A - B\neigenvalues D", ["\\left[-4, -1\\right]", "PROVED"])]

-- graphs
run_cmd notebook [
  ("graph G := 0-1, 1-2, 2-3, 3-4, 4-0", ["G.edgeFinset.card = 5 | proved", "G.Connected | proved", "chromatic number | 3"]),
  ("G.degree 0", ["$2$", "PROVED"]),
  ("theorem two : ¬ ∃ c : Fin 5 → Bool, ∀ u v, G.Adj u v → c u ≠ c v := by decide +kernel", ["PROVED by your proof"])]

-- a diagram with a solution, and one that does not fit
run_cmd notebook [
  ("open CategoryTheory Limits\nvariable {𝒞 : Type*} [Category 𝒞] {X Y Z : 𝒞} [HasBinaryProduct X Y] (u : Z ⟶ X) (v : Z ⟶ Y)", ["NOT error"]),
  ("diagram? \"p\"\n  obj Z at (0, 1) := Z\n  obj P at (1, 1) := X ⨯ Y\n  obj X at (1, 0) := X\n  obj Y at (1, 2) := Y\n  hom Z X := u\n  hom Z Y := v\n  hom Z P dashed\n  hom P X := (prod.fst : X ⨯ Y ⟶ X)\n  hom P Y := (prod.snd : X ⨯ Y ⟶ Y)\n  comm at (0.7, 0.6)\n  comm at (0.7, 1.4)",
    ["lift", "NOT unbound", "NOT error"]),
  ("diagram \"q\"\n  obj X at (0, 0) := X\n  obj Y at (0, 1) := Y\n  hom X Y := u", ["mismatch"])]
