/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

public import Hypermathica.Eval
public meta import Hypermathica.Eval

/-!
# Plots

    plot sin x for x in [-π, π]
    plot sin x, cos x for x in [0, 10]
    plot3d x^2 - y^2 for x in [-1, 1], y in [-1, 1]

A real number has no digits to run, so the term is read into a small expression over floats, and
that is sampled: densely where the curve turns, with a gap where it has none. A plot is a picture
(`Trust.sampled`). It proves nothing.
-/

public meta section

namespace Hypermathica

open Lean Elab Command Term Meta

/-- A function of floats, read off a term over the reals. -/
inductive FExpr where
  | const (x : Float)
  | var (i : Nat)
  | un (f : Float → Float) (a : FExpr)
  | bin (f : Float → Float → Float) (a b : FExpr)

partial def FExpr.eval (env : Array Float) : FExpr → Float
  | .const x => x
  | .var i => env[i]!
  | .un f a => f (a.eval env)
  | .bin f a b => f (a.eval env) (b.eval env)

/-- `x ^ n` for a whole `n`, also where `x` is negative. -/
def powInt (x : Float) (n : Int) : Float :=
  let r := (List.range n.natAbs).foldl (fun a _ => a * x) 1.0
  if n < 0 then 1.0 / r else r

private def unary : List (Name × (Float → Float)) := [
  (``Real.sin, Float.sin), (``Real.cos, Float.cos), (``Real.tan, Float.tan), (``Real.exp, Float.exp),
  -- Lean's own conventions at the edges: the log of a negative number is that of its absolute value,
  -- and a plot that drew that would mislead, so there is a gap
  (``Real.log, fun x => if x ≤ 0 then 0.0 / 0.0 else x.log),
  (``Real.sqrt, fun x => if x < 0 then 0.0 / 0.0 else x.sqrt), (``Real.arctan, Float.atan), (``Real.arcsin, Float.asin),
  (``Real.arccos, Float.acos), (``Real.sinh, Float.sinh), (``Real.cosh, Float.cosh), (``Real.tanh, Float.tanh)]

partial def toFExpr (vars : Array Expr) (e : Expr) : MetaM FExpr := do
  let e := e.consumeMData
  if let some i := vars.findIdx? (· == e) then return .var i
  if let some n := e.nat? then return .const n.toFloat
  let args := e.getAppArgs
  let go := toFExpr vars
  match e.getAppFn.constName?, args.size with
  | some ``HAdd.hAdd, 6 => return .bin (· + ·) (← go args[4]!) (← go args[5]!)
  | some ``HSub.hSub, 6 => return .bin (· - ·) (← go args[4]!) (← go args[5]!)
  | some ``HMul.hMul, 6 => return .bin (· * ·) (← go args[4]!) (← go args[5]!)
  | some ``HDiv.hDiv, 6 => return .bin (· / ·) (← go args[4]!) (← go args[5]!)
  | some ``Neg.neg, 3 => return .un (- ·) (← go args[2]!)
  | some ``Inv.inv, 3 => return .un (1.0 / ·) (← go args[2]!)
  | some ``HPow.hPow, 6 =>
    if let some n := args[5]!.int? then return .un (powInt · n) (← go args[4]!)
    return .bin Float.pow (← go args[4]!) (← go args[5]!)
  | some ``abs, 4 => return .un Float.abs (← go args[3]!)
  | some ``Real.pi, 0 => return .const 3.14159265358979323846
  | some ``Nat.cast, 3 | some ``Int.cast, 3 | some ``Rat.cast, 3 => go args[2]!
  | some ``Max.max, 4 => return .bin max (← go args[2]!) (← go args[3]!)
  | some ``Min.min, 4 => return .bin min (← go args[2]!) (← go args[3]!)
  | some ``OfScientific.ofScientific, 5 =>
    let some m := args[2]!.rawNatLit? <|> args[2]!.nat? | throwError "not a number: {e}"
    let some k := args[4]!.rawNatLit? <|> args[4]!.nat? | throwError "not a number: {e}"
    return .const (Float.ofScientific m (args[3]!.isConstOf ``true) k)
  | some c, 1 =>
    if let some f := unary.lookup c then return .un f (← go args[0]!)
    unfold e
  | _, _ => unfold e
where
  unfold (e : Expr) : MetaM FExpr := do
    let e' := e.headBeta
    if e' != e then return ← toFExpr vars e'
    if e.isFVar then throwError "`{e}` has no value, so this cannot be drawn. Give it one, or plot over it"
    match ← unfoldDefinition? e with
    | some e' => toFExpr vars e'
    | none => throwError "do not know how to draw{indentExpr e}"

private def ok (y : Float) : Bool := y.isFinite && y.abs < 1e12

/-- The curve `y = f x`: 240 even steps, and more where it bends. -/
partial def sample (f : Float → Float) (a b : Float) : Array (Option Float) := Id.run do
  let n := 240
  let xs := (Array.range (n + 1)).map fun i => a + (b - a) * i.toFloat / n.toFloat
  let ys := xs.map f
  let fin := ys.filter ok
  let lo := fin.foldl min (fin[0]?.getD 0)
  let hi := fin.foldl max (fin[0]?.getD 0)
  let scale := max (hi - lo) 1e-9
  let rec refine (x0 y0 x1 y1 : Float) (depth : Nat) (out : Array (Option Float)) : Array (Option Float) :=
    let xm := (x0 + x1) / 2
    let ym := f xm
    if depth == 0 || (ok y0 && ok y1 && ok ym && (ym - (y0 + y1) / 2).abs < scale * 0.0004) || (!ok y0 && !ok y1 && !ok ym) then out
    else
      let l := refine x0 y0 xm ym (depth - 1) out
      refine xm ym x1 y1 (depth - 1) (if ok ym then l ++ #[some xm, some ym] else l ++ #[none, none])
  let mut out : Array (Option Float) := #[]
  for i in [0:n] do
    let (x0, y0, x1, y1) := (xs[i]!, ys[i]!, xs[i+1]!, ys[i+1]!)
    out := if ok y0 then out ++ #[some x0, some y0] else out ++ #[none, none]
    let mid := refine x0 y0 x1 y1 5 #[]
    -- a jump that finer steps do not close is a pole or a step: leave a gap
    let jump := ok y0 && ok y1 && (y1 - y0).abs > scale * 0.35 && (f ((x0+x1)/2) - (y0+y1)/2).abs > scale * 0.05
    out := if jump then out ++ #[none, none] else out ++ mid
  return if ok ys[n]! then out ++ #[some xs[n]!, some ys[n]!] else out

/-- The window of `y`: all of it, unless a pole would flatten the rest. -/
def yWindow (traces : Array Trace) : Option (Float × Float) := Id.run do
  let mut ys := #[]
  for t in traces do
    for i in [0:t.points.size / 2] do
      if let some (some y) := t.points[2 * i + 1]? then ys := ys.push y
  if ys.isEmpty then return none
  let s := ys.qsort (· < ·)
  let q (p : Float) : Float := s[(p * (s.size - 1).toFloat).toUInt64.toNat]!
  let (lo, hi) := (s[0]!, s.back!)
  let (a, b) := (q 0.05, q 0.95)
  let r := max (b - a) 1e-9
  let (lo, hi) := if hi - lo > 8 * r then (a - r, b + r) else (lo, hi)
  let pad := max ((hi - lo) * 0.05) (max (hi.abs * 1e-6) 1e-9)
  return some (lo - pad, hi + pad)

/-- A closed real term as a float: an end of an interval. -/
def evalFloat (t : Term) : TermElabM Float := do
  let e ← elabTermEnsuringType t (mkConst ``Real)
  synthesizeSyntheticMVarsNoPostponing
  let f ← toFExpr #[] (← unfoldSession (← instantiateMVars e))
  return f.eval #[]

/-- Elaborates `t` as a real function of the given variables, and hands over its float reading. -/
def withReal {α} (xs : Array Ident) (t : Term) (k : Expr → FExpr → TermElabM α) : TermElabM α := do
  let rec go (i : Nat) (vars : Array Expr) : TermElabM α := do
    if h : i < xs.size then
      withLocalDeclD xs[i].getId (mkConst ``Real) fun x => go (i + 1) (vars.push x)
    else
      let e ← elabTermEnsuringType t (mkConst ``Real)
      synthesizeSyntheticMVarsNoPostponing
      let e ← instantiateMVars e
      k e (← toFExpr vars (← unfoldSession e))
  termination_by xs.size - i
  go 0 #[]

def plotView (x : Ident) (ts : Array Term) (a b : Term) : TermElabM View := do
  let a ← evalFloat a
  let b ← evalFloat b
  unless a < b do throwError "an empty interval: [{a}, {b}]"
  let traces ← ts.mapM fun t => withReal #[x] t fun e f =>
    return { label := ← toTex e, points := sample (fun v => f.eval #[v]) a b : Trace }
  let input := ",\\; ".intercalate (traces.map (·.label)).toList
  return .answer (.tex input) (.plot { traces, x := (a, b), y := yWindow traces, xlabel := x.getId.toString })
    (.sampled "floating point") #[]

def plot3dView (x y : Ident) (t : Term) (a b c d : Term) : TermElabM View := do
  let (a, b, c, d) := (← evalFloat a, ← evalFloat b, ← evalFloat c, ← evalFloat d)
  unless a < b && c < d do throwError "an empty interval"
  withReal #[x, y] t fun e f => do
    let n := 80
    let mut z := Array.emptyWithCapacity ((n + 1) * (n + 1))
    for j in [0:n+1] do
      for i in [0:n+1] do
        let v := f.eval #[a + (b - a) * i.toFloat / n.toFloat, c + (d - c) * j.toFloat / n.toFloat]
        z := z.push (if ok v then some v else none)
    return .answer (.tex (← toTex e)) (.scene #[.surface (a, b) (c, d) (n + 1) (n + 1) z]) (.sampled "floating point") #[]

end Hypermathica
