import { EditorState, Prec } from "@codemirror/state";
import { EditorView, keymap, placeholder, drawSelection } from "@codemirror/view";
import { defaultKeymap, history, historyKeymap, indentWithTab } from "@codemirror/commands";
import { autocompletion, completionKeymap, closeBrackets, type CompletionContext } from "@codemirror/autocomplete";
import { HighlightStyle, StreamLanguage, bracketMatching, syntaxHighlighting } from "@codemirror/language";
import { tags } from "@lezer/highlight";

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

/** The names of Lean's editor modes, for the symbols a notebook needs. */
export const symbols: Record<string, string> = {
  alpha: "α", beta: "β", gamma: "γ", delta: "δ", epsilon: "ε", zeta: "ζ", eta: "η", theta: "θ", iota: "ι", kappa: "κ", lambda: "λ", mu: "μ", nu: "ν", xi: "ξ",
  pi: "π", rho: "ρ", sigma: "σ", tau: "τ", phi: "φ", chi: "χ", psi: "ψ", omega: "ω", Gamma: "Γ", Delta: "Δ", Theta: "Θ", Lambda: "Λ", Sigma: "Σ", Phi: "Φ", Psi: "Ψ", Omega: "Ω",
  R: "ℝ", Q: "ℚ", Z: "ℤ", N: "ℕ", C: "ℂ", r: "→", to: "→", l: "←", u: "↑", d: "↓", mapsto: "↦", iff: "↔", imp: "→", hom: "⟶", func: "⥤", gg: "≫", iso: "≅", cong: "≅", b1: "𝟙", bb1: "𝟙",
  all: "∀", forall: "∀", ex: "∃", exists: "∃", not: "¬", and: "∧", or: "∨", le: "≤", ge: "≥", ne: "≠", in: "∈", notin: "∉", sub: "⊆", ss: "⊆", cup: "∪", cap: "∩", empty: "∅",
  sum: "∑", prod: "∏", int: "∫", inf: "∞", infty: "∞", partial: "∂", sqrt: "√", times: "×", x: "×", o: "∘", circ: "∘", cdot: "·", ".": "·", "-1": "⁻¹", inv: "⁻¹", T: "ᵀ", tr: "ᵀ", compl: "ᶜ",
  0: "₀", 1: "₁", 2: "₂", 3: "₃", 4: "₄", 5: "₅", 6: "₆", 7: "₇", 8: "₈", 9: "₉", "<": "⟨", ">": "⟩", langle: "⟨", rangle: "⟩", limprod: "⨯", dvd: "∣", mid: "∣", equiv: "≃", approx: "≈", oplus: "⊕", otimes: "⊗", top: "⊤", bot: "⊥",
};

/** `\alpha` and then anything that is not a letter gives α. */
const abbreviations = EditorView.inputHandler.of((view, from, to, text) => {
  if (from !== to || text.length !== 1 || view.composing) return false;
  const line = view.state.doc.lineAt(from), before = line.text.slice(0, from - line.from);
  const m = /\\([A-Za-z0-9<>.-]+)$/.exec(before);
  if (!m || (/[A-Za-z0-9]/.test(text) && !(m[1]! === "-" && text === "1"))) return false;
  const sym = symbols[m[1]!];
  if (!sym) return false;
  // the space that ends a name is not kept, as in Lean's own editors
  const insert = sym + (text === " " ? "" : text);
  const start = from - m[0].length;
  view.dispatch({ changes: { from: start, to: from, insert }, selection: { anchor: start + insert.length }, userEvent: "input" });
  return true;
});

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
          { key: "Shift-Enter", run: () => (on.run(true), true) }, { key: "Mod-Enter", run: () => (on.run(false), true) },
          { key: "ArrowUp", run: edge(-1) }, { key: "ArrowDown", run: edge(1) },
          { key: "Backspace", run: (v) => v.state.doc.length === 0 && (on.remove(), true) },
        ])),
        history(), drawSelection(), bracketMatching(), closeBrackets(), lean, syntaxHighlighting(style), abbreviations,
        autocompletion({ override: [lookup], activateOnTyping: false }),
        keymap.of([...completionKeymap, ...defaultKeymap, ...historyKeymap, indentWithTab]),
        EditorView.lineWrapping, placeholder("Lean, or an expression"),
        EditorView.contentAttributes.of({ "aria-label": "cell", autocapitalize: "off", autocorrect: "off", spellcheck: "false" }),
        EditorView.updateListener.of((u) => { if (u.docChanged) on.change(u.state.doc.toString()); }),
      ],
    }),
  });
}
