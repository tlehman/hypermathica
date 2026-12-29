module
public import Lean
/-! In-process Lean on a phone: import, elaborate, evaluate. Called from `smoke.c`. -/
open Lean Elab

@[extern "smoke_footprint_mb"] opaque footprintMB : BaseIO UInt32

def cells : List (String × String) := [
  ("omega", "theorem t (a b : Nat) : a + b = b + a := by omega\n#print axioms t"),
  ("eval", "#eval 2^100"),
  ("interpreter", "def fib : Nat → Nat | 0 => 0 | 1 => 1 | n+2 => fib (n+1) + fib n\n#eval fib 25"),
  ("error message", "example : 1 = 2 := by decide"),
  ("macro defined here", "syntax \"twice \" term : term\nmacro_rules | `(twice $x) => `($x + $x)\n#eval twice 21")]

def leanCells : List (String × String) := [
  ("elab defined here", "open Lean Elab Command in\nelab \"#hi\" : command => logInfo \"from an interpreted elaborator\"\n#hi"),
  ("no processes", "#eval do try discard <| IO.Process.output { cmd := \"true\" }; return \"spawned\" catch e => return s!\"spawn refused: {e}\"")]

def bvCells : List (String × String) := [
  ("bv_decide (linked CaDiCaL)", "example (x y : BitVec 32) : x &&& y = y &&& x := by bv_decide")]

def mathlibCells : List (String × String) := [
  ("ring over ℝ", "theorem foo (a b : ℝ) : (a+b)^2 = a^2+2*a*b+b^2 := by ring\n#print axioms foo"),
  ("matrix product", "#eval !![1,2;3,4] * !![0,1;1,(0:ℤ)]"),
  ("simp", "example (x : ℝ) : Real.sin x ^ 2 + Real.cos x ^ 2 = 1 := by simp")]

/-- Exactly the files `pack-oleans.sh` listed. Without this Lean insists on the `.olean.private` and
`.olean.server` of every module (three quarters of the bytes), which `.exported` imports never use. -/
def readManifest (dir : System.FilePath) : IO (NameMap ImportArtifacts) := do
  let mut arts := {}
  for l in (← IO.FS.lines (dir / "manifest.txt")) do
    let m :: ir := l.splitOn " " | continue
    let f := modToFilePath dir m.toName "olean"
    arts := arts.insert m.toName (.ofArrays #[#[f], if ir.isEmpty then #[] else #[f.withExtension "ir.sig", f.withExtension "ir"]])
  return arts

/-- `mods`: `A` or `A+B`, imported together -/
def runImport (arts : NameMap ImportArtifacts) (mods : List Name) : IO Unit := do
  unsafe enableInitializersExecution -- consumed by the import
  let t0 ← IO.monoMsNow
  let env ← importModules (mods.toArray.map ({ module := · })) {} (trustLevel := 1024) (loadExts := true) (level := .exported) (arts := arts)
  let ms := (← IO.monoMsNow) - t0
  let regions := env.header.regions
  let mapped := regions.filter (·.isMemoryMapped) |>.size
  IO.println s!"== import {mods}: {ms} ms, {env.header.moduleNames.size} modules, {mapped}/{regions.size} files mapped at their base address, footprint {← footprintMB} MB"
  let cs := cells ++ (if mods.contains `Lean then leanCells else [])
    ++ (if mods.contains `Std.Tactic.BVDecide then bvCells else [])
    ++ (if mods.contains `Mathlib then mathlibCells else [])
  for (what, src) in cs do
    let t ← IO.monoMsNow
    let st ← IO.processCommands (Parser.mkInputContext src "<cell>") {} (Command.mkState env {} {})
    let ms := (← IO.monoMsNow) - t
    IO.println s!"-- {what} ({ms} ms)"
    for m in st.commandState.messages.toList do IO.print (← m.toString)
  IO.println s!"footprint after cells {← footprintMB} MB"

/-- `path`: a directory made by `pack-oleans.sh`, or colon-separated .olean roots; `mods`: what to import, one environment each. -/
@[export smoke_run]
public def smokeRun (path : String) (mods : String) : IO Unit := do
  IO.println s!"Lean {Lean.versionString} {Lean.githash} on {System.Platform.target}"
  searchPathRef.set (System.SearchPath.parse path)
  let t0 ← IO.monoMsNow
  let arts ← if ← (System.FilePath.mk path / "manifest.txt").pathExists then readManifest path else pure {}
  IO.println s!"manifest: {arts.size} modules, {(← IO.monoMsNow) - t0} ms"
  for m in mods.splitOn "," do runImport arts ((m.splitOn "+").map (·.toName))
  IO.println "smoke: done"
