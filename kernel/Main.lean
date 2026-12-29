/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
import Start

/-!
# The kernel, as a program

    hyperkernel                       serve the protocol on standard input and output
    hyperkernel --build-world FILE    write the world: all of Mathlib, loaded, as one file

Loading Mathlib from its 12,000 module files takes seconds. The world is the environment after that,
written the way it lies in memory. The kernel maps the file and starts at once. The file has
addresses of this very program in it, so each build of the kernel writes its own.
-/

open Lean Hypermathica

unsafe def main (args : List String) : IO UInt32 := do
  let home := (← IO.appPath).parent.getD "."
  enableInitializersExecution
  match args with
  | ["--build-world", file] =>
    setup home
    let w ← importWorld home true
    let tmp := file ++ ".part"
    discard <| CompactedRegion.save tmp `hypermathica.world w #[] none (allowClosures := true)
    IO.FS.rename tmp file
    return 0
  | _ =>
    let t ← IO.monoMsNow
    let file := match ← IO.getEnv "HYPERMATHICA_WORLD" with
      | some f => System.FilePath.mk f
      | none => home / "hypermathica.world"
    let fast ← file.pathExists
    let w ← if fast then loadWorld file else do setup home; importWorld home false
    let out ← IO.getStdout
    let lock ← Std.Mutex.new ()
    let s ← Server.new w.env fun line => lock.atomically do out.putStrLn line; out.flush
    s.emit (json% { event: { ready: true, ms: $((← IO.monoMsNow) - t), world: $(fast) } }).compress
    let input ← IO.getStdin
    repeat
      let line ← input.getLine
      if line.isEmpty then break
      unless line.trimAscii.isEmpty do s.handle line
    s.finish
    -- nothing to clean up, and the environment is big
    out.flush
    IO.Process.exit 0
