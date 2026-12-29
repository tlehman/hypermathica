/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

public import Hypermathica.AI
public meta import Hypermathica.AI

/-!
# The protocol

One JSON object to a line, both ways. A request is `{"id": 1, "method": "run", "params": {...}}`; the
kernel answers with any number of `{"id": 1, "event": {...}}` and one `{"id": 1, "result": ...}` or
`{"id": 1, "error": "..."}`.

| method | params | |
|---|---|---|
| `hello` | | versions |
| `run` | `cells: [String]`, `from: Nat` | runs the notebook; an event for each cell from `from` on |
| `tool` | `cells`, `name`, `input` | a tool of the AI, after these cells |
| `agent` | | the prompt and the tools of the AI |
| `complete` | `cells`, `prefix` | names that start with, or contain, `prefix` |
| `describe` | `cells`, `name` | the type and the documentation of a name |
| `interrupt` | | stops what is running |

The page always sends the whole notebook up to a cell. The kernel remembers the state after every
prefix it has run, so only what changed is run again, and a result never depends on the order in
which a person ran the cells.
-/

public meta section

namespace Hypermathica

open Lean Elab Command

/-- The state after some cells, and what the last of them showed. -/
structure Snapshot where
  state : Command.State
  items : Array Item
  ms : Nat

structure Server where
  initial : Command.State
  /-- by the texts of the cells so far -/
  cache : IO.Ref (Std.HashMap (List String) Snapshot)
  /-- for the request that is running -/
  cancel : IO.Ref IO.CancelToken
  /-- one request at a time -/
  queue : IO.Ref (Task (Except IO.Error Unit))
  emit : String → IO Unit
  /-- the names of the library, made while nobody waits -/
  index : Task (Array (String × String))

def Server.new (env : Environment) (emit : String → IO Unit) : IO Server := do
  let (st, items) ← initialState env
  if let some e := items.find? Item.isError then throw <| IO.userError s!"the notebook does not start: {e.plain}"
  return { initial := st, cache := ← IO.mkRef {}, cancel := ← IO.mkRef (← IO.CancelToken.new), queue := ← IO.mkRef (Task.pure (.ok ())), emit, index := Task.spawn fun _ => nameIndex env }

namespace Server

/-- The state after `cells`. `see` gets each cell with its snapshot, and whether it was run just now. -/
def after (s : Server) (cells : Array String) (cancel : IO.CancelToken) (see : Nat → Snapshot → Bool → IO Unit := fun _ _ _ => pure ()) : IO Command.State := do
  let mut st := s.initial
  let mut key : List String := []
  -- keep the snapshots of this notebook, and drop those of texts that are gone
  let mut kept : Std.HashMap (List String) Snapshot := {}
  for h : i in [0:cells.size] do
    key := cells[i] :: key
    let old := (← s.cache.get)[key]?
    let snap ← match old with
      | some snap => pure snap
      | none => do
        let t ← IO.monoMsNow
        let (state, items) ← runCell st cells[i] cancel
        pure { state, items, ms := (← IO.monoMsNow) - t }
    see i snap old.isNone
    st := snap.state
    -- an interrupted cell has no result to remember
    if ← cancel.isSet then break
    kept := kept.insert key snap
    s.cache.modify (·.insert key snap)
  if (← s.cache.get).size > 4 * cells.size + 64 then s.cache.set kept
  return st

private def answer (s : Server) (id : Json) (method : String) (params : Json) (cancel : IO.CancelToken) : IO Json := do
  let cells : Array String := (params.getObjValAs? (Array String) "cells").toOption.getD #[]
  let str (k : String) : IO String := match params.getObjValAs? String k with
    | .ok v => pure v
    | .error e => throw <| IO.userError e
  match method with
  | "hello" => return json% { lean: $(Lean.versionString), protocol: 1 }
  | "agent" => return json% { system: $(systemPrompt), tools: $(tools) }
  | "run" =>
    let first := (params.getObjValAs? Nat "from").toOption.getD 0
    discard <| s.after cells cancel fun i snap fresh => do
      if i ≥ first || fresh then
        s.emit (json% { id: $(id), event: { cell: $(i), items: $(snap.items), ms: $(snap.ms), fresh: $(fresh) } }).compress
    return json% { interrupted: $(← cancel.isSet) }
  | "tool" =>
    let st ← s.after cells cancel
    let (text, isError) ← runTool st (fun _ => s.index.get) (← str "name") ((params.getObjVal? "input").toOption.getD .null) cancel
    return json% { text: $(text), isError: $(isError) }
  | "describe" =>
    let st ← s.after cells cancel
    return json% { text: $(← Hypermathica.describe st (← str "name")) }
  | "complete" =>
    let st ← s.after cells cancel
    let p ← str "prefix"
    let own := (sessionExt.getState st.env).1.toList.map (·.1.toString) |>.filter (·.startsWith p)
    let lib := completions s.index.get p
    return toJson (own.toArray ++ lib)
  | _ => throw <| IO.userError s!"there is no method `{method}`"

/-- Takes one line. Returns at once: the work is queued, but `interrupt` is not. -/
def handle (s : Server) (line : String) : IO Unit := do
  let .ok j := Json.parse line | s.emit "{\"id\":null,\"error\":\"not JSON\"}"
  let id := (j.getObjVal? "id").toOption.getD .null
  let method := (j.getObjValAs? String "method").toOption.getD ""
  let params := (j.getObjVal? "params").toOption.getD .null
  if method == "interrupt" then
    (← s.cancel.get).set
    s.emit (json% { id: $(id), result: null }).compress
    return
  let before ← s.queue.get
  let next ← IO.mapTask (prio := .dedicated) (t := before) fun _ => do
    let cancel ← IO.CancelToken.new
    s.cancel.set cancel
    try
      let r ← s.answer id method params cancel
      s.emit (json% { id: $(id), result: $(r) }).compress
    catch e => s.emit (json% { id: $(id), error: $(toString e) }).compress
  s.queue.set next

/-- Waits for what is queued. -/
def finish (s : Server) : IO Unit := do discard <| IO.wait (← s.queue.get)

end Server

end Hypermathica
