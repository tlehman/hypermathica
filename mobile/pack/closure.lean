import Lean
/-! `lean --run closure.lean <olean-path> <Module,...>`: the files an `.exported`-level import of
these modules needs, one per line: `<Module> <olean> [<ir.sig> <ir>]`. -/
open Lean
def main (a : List String) : IO Unit := do
  searchPathRef.set (System.SearchPath.parse a[0]!)
  let imports := (a[1]!.splitOn ",").toArray.map fun m => { module := m.toName : Import }
  let env ← importModules imports {} (level := .exported)
  let mut ir : Std.HashSet String := {}
  for r in env.header.regions do
    if r.filePath.extension == some "ir" then ir := ir.insert r.filePath.toString
  for m in env.header.moduleNames do
    let f ← findOLean m
    let i := f.withExtension "ir"
    IO.println <| if ir.contains i.toString then s!"{m} {f} {f.withExtension "ir.sig"} {i}" else s!"{m} {f}"
