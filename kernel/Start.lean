/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
import Hypermathica
import CAS
import LeanTikz

-- not a `module`: a program runs the elaborators that are `meta` in the library

/-! # Bringing up the kernel: what `Main` (a program) and `Mobile` (a library in an app) share -/

open Lean Hypermathica

structure World where
  env : Environment
  idxs : Array Nat

def modules : Array Import := #[{ module := `Mathlib }, { module := `CAS }, { module := `LeanTikz }, { module := `Hypermathica }]

/-- The files `lib/manifest.txt` lists, module by module. Without a list, Lean opens the private part
of every module as well, which is most of the bytes, and which nothing here uses. -/
def readManifest (dir : System.FilePath) : IO (NameMap ImportArtifacts) := do
  unless ← (dir / "manifest.txt").pathExists do return {}
  let mut arts := {}
  for l in ← IO.FS.lines (dir / "manifest.txt") do
    let m :: ir := l.splitOn " " | continue
    let f := modToFilePath dir m.toName "olean"
    arts := arts.insert m.toName (.ofArrays #[#[f], if ir.isEmpty then #[] else #[f.withExtension "ir.sig", f.withExtension "ir"]])
  return arts

/-- Where Lean's module files are: `lib` beside the program, or what `LEAN_PATH` says. -/
def setup (home : System.FilePath) : IO Unit := do
  if ← (home / "lib" / "Init.olean").pathExists then searchPathRef.set [home / "lib"]
  else initSearchPath (← findSysroot)

unsafe def importWorld (home : System.FilePath) (leak : Bool) : IO World := do
  let arts ← readManifest (home / "lib")
  let env ← importModules modules {} (trustLevel := 1024) (loadExts := true) (level := .exported) (leakEnv := leak) (arts := arts)
  return ⟨env, getRegularInitAttrModIdxs env⟩

unsafe def loadWorld (file : System.FilePath) : IO World := do
  let (w, _) ← CompactedRegion.read (α := World) file #[]
  withImporting do runInitAttrsForModules w.env w.idxs {}
  enableInitializersExecution
  return w
