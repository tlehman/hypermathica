import Lake
open Lake DSL System

package hypermathica where
  version := v!"0.1.0"
  license := "Apache-2.0"
  testDriver := "HypermathicaTest"
  leanOptions := #[⟨`autoImplicit, false⟩]

require SymLean from git "https://github.com/lean-dojo/SymLean.git" @ "7cf58b8f07d1ecc87f8a13dc2e25d1b1deb05d47"
require LeanTikz from git "https://github.com/tlehman/lean-tikz.git" @ "v0.1.0"
require mathlib from git "https://github.com/leanprover-community/mathlib4.git" @ "v4.37.0"

@[default_target] lean_lib Hypermathica
lean_lib HypermathicaTest where globs := #[.submodules `HypermathicaTest]
lean_lib Start
lean_lib Mobile

target names.o pkg : FilePath := do
  let src ← inputTextFile <| pkg.dir / "names.c"
  buildO (pkg.buildDir / "names.o") src #[] #["-O2", "-fPIC"] "cc"

@[default_target] lean_exe hyperkernel where
  root := `Main
  supportInterpreter := true
  moreLinkObjs := #[names.o]
