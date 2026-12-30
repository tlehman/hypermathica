import { EditorState, Prec } from "@codemirror/state";
import { Decoration, EditorView, ViewPlugin, WidgetType, keymap, placeholder, drawSelection, type DecorationSet, type ViewUpdate } from "@codemirror/view";
import { defaultKeymap, history, historyKeymap, indentWithTab } from "@codemirror/commands";
import { autocompletion, completionKeymap, closeBrackets, insertBracket, type CompletionContext } from "@codemirror/autocomplete";
import { HighlightStyle, StreamLanguage, bracketMatching, syntaxHighlighting } from "@codemirror/language";
import { tags } from "@lezer/highlight";
import { abbreviation, begins, plainKeys, plainPowers, shown, type Shown } from "./symbols.ts";

const keywords = new Set(("theorem lemma def abbrev example instance structure inductive class variable open namespace section end where by have show from fun let in if then else match with " +
  "do return simp ring norm_num exact apply intro rw at symbols diagram obj hom cell comm graph on plot plot3d for factor expand simplify together apart diff integrate solve roots limit series sum " +
  "minimize maximize dsolve eigenvalues eigenvectors digits ask swap dashed bend tex").split(" "));

const lean = StreamLanguage.define<{ comment: number }>({
  startState: () => ({ comment: 0 }),
  token(s, st) {
    if (st.comment) {
      while (!s.eol()) { if (s.match("-/")) { if (--st.comment === 0) return "comment"; } else if (s.match("/-")) st.comment++; else s.next(); }
      return "comment";
    }
    if (s.match("/-")) { st.comment = 1; return "comment"; }
    if (s.match("--")) { s.skipToEnd(); return "comment"; }
    if (s.match(/^"(?:[^"\\]|\\.)*"?/)) return "string";
    if (s.match(/^\d+(\.\d+)?/)) return "number";
    if (s.match(/^#\w+/)) return "keyword";
    const w = s.match(/^[\p{L}_][\p{L}\p{N}_'.!?₀-₉]*/u) as RegExpMatchArray | null;
    if (w) return keywords.has(w[0]) ? "keyword" : null;
    s.next();
    return null;
  },
});

const style = HighlightStyle.define([
  { tag: tags.keyword, color: "var(--keyword)" }, { tag: tags.string, color: "var(--string)" },
  { tag: tags.number, color: "var(--number)" }, { tag: tags.comment, color: "var(--muted)", fontStyle: "italic" },
]);

/** Replaces `\\alpha` by α: at once if no other name begins like that, and otherwise at the next character. */
const abbreviations = Prec.high(EditorView.inputHandler.of((view, from, to, typed) => {
  const text = plainKeys(typed);
  const put = (at: number, insert: string, cursor = insert.length) => {
    view.dispatch({ changes: { from: at, to, insert }, selection: { anchor: at + cursor }, userEvent: "input.type", scrollIntoView: true });
    return true;
  };
  if (from === to && text.length === 1 && !view.composing) {
    const line = view.state.doc.lineAt(from), before = line.text.slice(0, from - line.from), slash = before.lastIndexOf("\\");
    if (slash >= 0) {
      const name = before.slice(slash + 1) + text;
      const now = abbreviation(before + text, false);
      if (now) return put(line.from + now.from, now.insert, now.cursor);
      if (begins(name)) return put(from, text);
      const done = abbreviation(before, true);
      if (done) {
        put(line.from + done.from, done.insert, done.cursor);
        // a bracket may close one that is there already
        const { state } = view;
        view.dispatch(insertBracket(state, text) ?? state.update(state.replaceSelection(text), { userEvent: "input.type", scrollIntoView: true }));
        return true;
      }
    }
  }
  return text !== typed && put(from, text);
}));

/** Ends the name before the cursor, when the cell is run or left. */
export function finish(view: EditorView) {
  const at = view.state.selection.main.head, line = view.state.doc.lineAt(at);
  const a = abbreviation(line.text.slice(0, at - line.from), true);
  if (a) view.dispatch({ changes: { from: line.from + a.from, to: at, insert: a.insert }, selection: { anchor: line.from + a.from + a.cursor }, userEvent: "input" });
}

/** A power that is typed or pasted as x² becomes `x^2`, which is what Lean reads. */
const powers = EditorState.transactionFilter.of((tr) => {
  if (!tr.docChanged || !tr.isUserEvent("input") || tr.isUserEvent("input.type.compose")) return tr;
  const old = tr.newDoc.toString(), next = plainPowers(old);
  if (next === old) return tr;
  let i = 0, j = 0;
  while (old[i] === next[i]) i++;
  while (j < Math.min(old.length, next.length) - i && old[old.length - 1 - j] === next[next.length - 1 - j]) j++;
  const head = tr.newSelection.main.head, end = old.length - j;
  const anchor = head <= i ? head : head >= end ? head + next.length - old.length : next.length - j;
  return [tr, { changes: { from: i, to: end, insert: next.slice(i, next.length - j) }, selection: { anchor }, sequential: true }];
});

class Sign extends WidgetType {
  readonly sign: Shown;
  constructor(sign: Shown) { super(); this.sign = sign; }
  override eq(o: Sign) { return o.sign.text === this.sign.text && o.sign.kind === this.sign.kind; }
  toDOM() { const s = document.createElement("span"); s.className = `sign ${this.sign.kind}`; s.textContent = this.sign.text; return s; }
  override ignoreEvent() { return false; }
}
const signsOf = (view: EditorView): DecorationSet => {
  const at = view.state.selection.main.head;
  // with the cursor inside it, the text itself is there to edit
  return Decoration.set(shown(view.state.doc.toString()).filter((s) => at <= s.from || at >= s.to).map((s) => Decoration.replace({ widget: new Sign(s) }).range(s.from, s.to)));
};
const pretty = ViewPlugin.fromClass(class {
  signs: DecorationSet;
  constructor(view: EditorView) { this.signs = signsOf(view); }
  update(u: ViewUpdate) { if (u.docChanged || u.selectionSet) this.signs = signsOf(u.view); }
}, { decorations: (p) => p.signs });

export interface EditorEvents {
  change(source: string): void;
  run(advance: boolean): void;
  leave(way: -1 | 1): void;
  remove(): void;
  complete(prefix: string): Promise<string[]>;
}

export function editor(parent: HTMLElement, source: string, on: EditorEvents): EditorView {
  const lookup = async (c: CompletionContext) => {
    const w = c.matchBefore(/[\p{L}_][\p{L}\p{N}_'.]*/u);
    if (!w || !c.explicit) return null;
    const names = await on.complete(w.text);
    return { from: w.from, options: names.map((label) => ({ label })), filter: false };
  };
  const edge = (way: -1 | 1) => (v: EditorView) => {
    const { main } = v.state.selection, line = v.state.doc.lineAt(main.head).number;
    if (!main.empty || line !== (way < 0 ? 1 : v.state.doc.lines)) return false;
    on.leave(way); return true;
  };
  return new EditorView({
    parent,
    state: EditorState.create({
      doc: source,
      extensions: [
        Prec.highest(keymap.of([
          { key: "Shift-Enter", run: (v) => (finish(v), on.run(true), true) }, { key: "Mod-Enter", run: (v) => (finish(v), on.run(false), true) },
          { key: "ArrowUp", run: edge(-1) }, { key: "ArrowDown", run: edge(1) },
          { key: "Backspace", run: (v) => v.state.doc.length === 0 && (on.remove(), true) },
        ])),
        history(), drawSelection(), bracketMatching(), closeBrackets(), lean, syntaxHighlighting(style), abbreviations, powers, pretty,
        EditorView.domEventHandlers({ blur: (_, v) => { setTimeout(() => { if (v.dom.isConnected && !v.hasFocus) finish(v); }); } }),
        autocompletion({ override: [lookup], activateOnTyping: false }),
        keymap.of([...completionKeymap, ...defaultKeymap, ...historyKeymap, indentWithTab]),
        EditorView.lineWrapping, placeholder("Lean, or an expression"),
        EditorView.contentAttributes.of({ "aria-label": "cell", autocapitalize: "off", autocorrect: "off", spellcheck: "false" }),
        EditorView.updateListener.of((u) => { if (u.docChanged) on.change(u.state.doc.toString()); }),
      ],
    }),
  });
}
