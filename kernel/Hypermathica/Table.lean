/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

public import Lean
public meta import Lean

/-!
# The table behind the names of a notebook

Kept apart from `Hypermathica.Session`, which uses it while it is being elaborated.
-/

public meta section

namespace Hypermathica

open Lean

/-- A definition of the notebook: the constant behind the name, and the symbols it depends on. -/
structure Entry where
  const : Name
  /-- the user names of the section variables that are its arguments, in order -/
  args : Array Name
  /-- a symbol of the same name was there before: the definition came later, and it is the one meant -/
  shadows : Bool := false
  deriving Inhabited

initialize sessionExt : EnvExtension (NameMap Entry × Nat) ← registerEnvExtension (pure ({}, 0))

end Hypermathica
