/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
import Start

/-!
# The kernel, as a library

On a phone an app may not start another program. There the kernel is part of the app, on a thread of
its own (`mobile/bridge.c`), and speaks the same protocol.
-/

open Lean Hypermathica

/-- A line for the page. -/
@[extern "hm_out"] opaque Mobile.out (line : @& String) : IO Unit

@[export hm_lean_start] unsafe def Mobile.start (home : String) : IO Server := do
  let t ← IO.monoMsNow
  enableInitializersExecution
  setup home
  let w ← importWorld home false
  let s ← Server.new w.env Mobile.out
  s.emit (json% { event: { ready: true, ms: $((← IO.monoMsNow) - t), world: false } }).compress
  return s

@[export hm_lean_send] def Mobile.send (s : Server) (line : String) : IO Unit := s.handle line
