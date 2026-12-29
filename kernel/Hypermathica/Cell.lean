/-
Copyright (c) 2026 Tobi Lehman. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Tobi Lehman
-/
module

public import Hypermathica.Input
public meta import Hypermathica.Input

/-!
# Cells

A cell is Lean. Its commands are elaborated one after the other in the state the cells above left,
so a notebook means what it says from top to bottom, whatever was run first. What is not a Lean
command is read as an input of our own (`Hypermathica.Input`).
-/

public meta section

namespace Hypermathica

open Lean Elab Command

/-- A thing a cell shows. Positions are lines and UTF-16 columns of the cell, both from 0. -/
inductive Item where
  | view (view : View)
  | message (severity : String) (text : String) (line col endLine endCol : Nat)
  deriving Inhabited, ToJson, FromJson

/-- A question for the AI, or an error, in plain words: what the AI reads of a view. -/
partial def View.plain : View → String
  | .text s | .code s | .markdown s => s
  | .tex s => s!"${s}$"
  | .svg _ => "(a picture)"
  | .diagram j => Id.run do
    let title := (j.getObjValAs? String "title").toOption.getD ""
    let items := (j.getObjVal? "items").toOption.bind (·.getArr?.toOption) |>.getD #[]
    let line (i : Json) : String :=
      let f (k : String) := (i.getObjValAs? String k).toOption.getD ""
      let ends := if f "src" == "" then "" else s!"{f "src"} → {f "tgt"} "
      let term := if f "term" == "" then "" else s!":= {f "term"} "
      s!"  {f "kind"} {f "id"}{f "name"} {ends}{term}: {f "state"}{if f "why" == "" then "" else s!" ({f "why"})"}"
    let solved := match j.getObjValAs? String "source" with | .ok s => s!"\nas found by the solver:\n{s}" | _ => ""
    return s!"diagram \"{title}\"\n" ++ "\n".intercalate (items.toList.map line) ++ solved
  | .graph g => s!"graph {g.name} on {g.n} vertices with edges {", ".intercalate (g.edges.toList.map fun (u, v) => s!"{u}-{v}")}"
  | .plot p => s!"(a plot of {", ".intercalate (p.traces.toList.map (·.label))})"
  | .scene _ => "(a picture in space)"
  | .table h rows => "\n".intercalate (" | ".intercalate h.toList :: rows.toList.map fun r => " | ".intercalate (r.toList.map plain))
  | .column vs => "\n".intercalate (vs.toList.map plain)
  | .answer i o t more =>
    let trust := match t with
      | .proved s _ by_ ax => s!"PROVED by {by_}: {s}" ++ (if ax.isEmpty then "" else s!" (axioms: {", ".intercalate ax.toList})")
      | .computed how => s!"computed ({how}), not proved"
      | .sampled how => s!"sampled ({how}), not proved"
      | .shown => "shown, nothing is claimed"
    let more := more.filter (·.1 != "Report")
    s!"{i.plain} ==> {o.plain}\n[{trust}]" ++ String.join (more.toList.map fun (k, v) => s!"\n{k}: {v}")
  | .ask q => s!"(a question for the AI: {q})"

def Item.plain : Item → String
  | .view v => v.plain
  | .message s t l c _ _ => s!"{s} at line {l + 1}, column {c + 1}: {t}"

def Item.isError : Item → Bool
  | .message "error" .. => true
  | _ => false

private def itemOf (map : FileMap) (m : Message) : IO Item := do
  let s := (← m.data.toString).replace "_private.0." ""
  let json (marker : String) : Option Json := if s.startsWith marker then (Json.parse (s.drop marker.length).toString).toOption else none
  if let some j := json viewMarker then
    if let .ok v := (fromJson? j : Except String View) then return .view v
  if let some j := json "⟦diagram⟧" then
    -- drawn here, by the same code that prints the TikZ
    if let .ok spec := (fromJson? j : Except String Diagram.Spec) then
      return .view (.diagram ((j.setObjVal! "svg" spec.toSvg).setObjVal! "tikz" spec.toTikz |>.setObjVal! "status" spec.status))
    return .view (.diagram j)
  let p := map.leanPosToLspPos m.pos
  let q := map.leanPosToLspPos (m.endPos.getD m.pos)
  let severity := match m.severity with | .error => "error" | .warning => "warning" | .information => "info"
  return .message severity s.trimAsciiEnd.toString p.line p.character q.line q.character

/-- Parses at `pos` one input that is not a command. A line that starts at the margin starts a new
one: `withPosition` keeps an application from reading on into the next line. -/
private def parseInput (ictx : Parser.InputContext) (env : Environment) (scope : Scope) (pos : String.Pos.Raw) : Except (String.Pos.Raw × String) (Syntax × String.Pos.Raw) :=
  let p := Parser.andthenFn Parser.whitespace (Parser.withPosition (Parser.categoryParser `hyperInput 0)).fn
  let pm : Parser.ParserModuleContext := { env, options := scope.opts, currNamespace := scope.currNamespace, openDecls := scope.openDecls }
  let s := p.run ictx pm (Parser.getTokenTable env) { Parser.mkParserState ictx.inputString with pos }
  match s.errorMsg with
  | some e => .error (s.pos, toString e)
  | none =>
    -- what follows has to start a line
    let rest := (Substring.Raw.mk ictx.inputString s.pos ictx.inputString.rawEndPos)
    let gap := Substring.Raw.mk ictx.inputString pos s.pos
    if rest.isEmpty || (gap.takeRightWhile Char.isWhitespace).contains '\n' then .ok (s.stxStack.back, s.pos)
    else .error (s.pos, "unexpected text after this expression")

/-- What a declaration established, for the page: a theorem of the user deserves an answer too. -/
private def declared (stx : Syntax) : CommandElabM Unit := do
  let some id := stx.find? (·.isOfKind ``Parser.Command.declId) | return
  -- resolved, because the names of a notebook are private to it
  let some n ← (try some <$> liftCoreM (realizeGlobalConstNoOverload (mkIdent id[0].getId)) catch _ => pure none) | return
  let some i := (← getEnv).find? n | return
  -- an environment without proofs keeps the statement of a theorem as if it were an axiom
  let isThm := i matches .thmInfo _ || wasOriginallyTheorem (← getEnv) n
  if isThm then runTermElabM fun _ => do
    let ax ← collectAxioms n
    if ax.contains ``sorryAx then return
    -- the three axioms of Lean's own logic; what rests on any other is only as good as that one
    let own := ax.filter fun a => !#[``propext, ``Classical.choice, ``Quot.sound].contains a
    let type := (← Meta.ppExpr i.type).pretty
    let trust : Trust := if own.isEmpty then .proved type "" "your proof" (ax.map toString)
      else .computed s!"your proof assumes {", ".intercalate (own.toList.map fun a => ((privateToUserName? a).getD a).toString)}"
    logView id (.answer (.code id[0].getId.toString) (.code type) trust #[])

/-- Runs a cell in the state `st`. Gives the state it leaves, and what it shows. -/
partial def runCell (st : Command.State) (source : String) (cancel : Option IO.CancelToken := none) : IO (Command.State × Array Item) := do
  let ictx := Parser.mkInputContext source "<cell>"
  let mut st := { st with messages := {}, infoState := { st.infoState with trees := {}, enabled := false } }
  let mut items := #[]
  let mut ps : Parser.ModuleParserState := {}
  repeat
    if (← match cancel with | some c => c.isSet | none => pure false) then
      items := items.push (.message "error" "interrupted" 0 0 0 0)
      break
    let scope := st.scopes.head!
    let pm : Parser.ParserModuleContext := { env := st.env, options := scope.opts, currNamespace := scope.currNamespace, openDecls := scope.openDecls }
    let (cmd, ps', msgs) := Parser.parseCommand ictx pm ps {}
    if msgs.toList.isEmpty && Parser.isTerminalCommand cmd then break
    let mut cmd := cmd
    let start := ps.pos
    ps := ps'
    if msgs.hasErrors then
      let first := (msgs.toList.head?.map fun m => ictx.fileMap.ofPosition m.pos).getD start
      match parseInput ictx st.env scope start with
      | .ok (stx, pos) =>
        cmd := .node (SourceInfo.fromRef stx) ``hyperCmd #[mkAtomFrom stx "#hyper ", stx]
        ps := { pos, recovering := false }
      | .error (pos, e) =>
        -- the reading that got further is the one that was meant
        if pos > first then
          let p := ictx.fileMap.leanPosToLspPos (ictx.fileMap.toPosition pos)
          items := items.push (.message "error" e p.line p.character p.line (p.character + 1))
        else
          for m in msgs.toList do items := items.push (← itemOf ictx.fileMap m)
        break
    let ctx : Command.Context := { cmdPos := start, fileName := "<cell>", fileMap := ictx.fileMap, snap? := none, cancelTk? := cancel }
    let act : CommandElabM Unit := do
      let cmd ← liftCoreM (expandNames cmd)
      withLogging (elabCommandTopLevel cmd)
      if cmd.isOfKind ``Parser.Command.declaration && !(← get).messages.hasErrors then declared cmd
    match ← EIO.toIO' ((act.run ctx).run st) with
    | .ok (_, st') => st := st'
    | .error e =>
      items := items.push (.message "error" (← e.toMessageData.toString) 0 0 0 0)
    for m in st.messages.toList do
      unless m.isSilent do items := items.push (← itemOf ictx.fileMap m)
    st := { st with messages := {} }
  -- a solved diagram has its source with it, so the same text as an editor's hint is one too many
  let solved := items.any fun | .view (.diagram j) => (j.getObjVal? "source").isOk | _ => false
  if solved then items := items.filter fun | .message "info" t .. => !t.startsWith "Try this" | _ => true
  return (st, items)

/-- The state a notebook starts in. -/
def initialState (env : Environment) : IO (Command.State × Array Item) := do
  let opts : Options := ({} : Options) |>.setBool `autoImplicit false |>.setBool `diagram.json true |>.setBool `linter.all false |>.setBool `linter.unusedVariables false
  runCell (Command.mkState env {} opts)
    "noncomputable section\nopen Real Matrix MatrixGroups Hypermathica\nopen scoped BigOperators\n"

end Hypermathica
