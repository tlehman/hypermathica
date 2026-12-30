// Symbols in a cell. The text of a cell is always Lean, so it says `x^2`; the page shows x².
import table from "@leanprover/unicode-input/dist/abbreviations.json";

/** The names of Lean's editor modes (all of them), and a few more that a notebook needs. */
export const symbols: Record<string, string> = {
  ...(table as Record<string, string>),
  int: "∫", inf: "∞", func: "⥤", bb1: "𝟙", T: "ᵀ", tr: "ᵀ", limprod: "⨯",
};
const names = Object.keys(symbols);
const known = new Map(Object.entries(symbols));
/** names that a longer name begins with, which have to wait for the next character */
const waits = new Set<string>();
for (const n of names) for (let i = 1; i < n.length; i++) waits.add(n.slice(0, i));

/** `\name` at the end of `before`: where it starts, and what stands for it. `ended` says that the
 * name is over; without it, only a name that no longer one begins with is replaced. */
export function abbreviation(before: string, ended: boolean): { from: number; insert: string; cursor: number } | undefined {
  const double = before.endsWith("\\\\"), at = double ? before.length - 2 : before.lastIndexOf("\\");
  if (at < 0) return;
  const name = before.slice(at + 1), sym = known.get(name);
  if (sym === undefined || (!ended && waits.has(name))) return;
  const c = sym.indexOf("$CURSOR"), insert = sym.replace("$CURSOR", "");
  return { from: at, insert, cursor: c < 0 ? insert.length : c };
}
/** Can `name` be the start of a name in the table? */
export const begins = (name: string) => waits.has(name) || known.has(name);

const up: Record<string, string> = { "⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9", "⁺": "+", "⁻": "-", "⁽": "(", "⁾": ")", "ⁿ": "n", "ⁱ": "i", "ᵃ": "a", "ᵇ": "b", "ᵈ": "d", "ᵉ": "e", "ʲ": "j", "ᵏ": "k", "ᵐ": "m", "ᵖ": "p", "ʳ": "r", "ˢ": "s", "ᵗ": "t", "ʸ": "y", "ᶻ": "z" };
const raised = new Map(Object.entries(up).map(([k, v]) => [v, k]));
const lowered = new Map([..."0123456789aeijklmnoprstuvx"].map((c, i) => [c, [..."₀₁₂₃₄₅₆₇₈₉ₐₑᵢⱼₖₗₘₙₒₚᵣₛₜᵤᵥₓ"][i]!]));
const convert = (s: string, m: Map<string, string>) => { const r = [...s].map((c) => m.get(c)); return r.every(Boolean) ? r.join("") : undefined; };

/** Calls `f` on each stretch of Lean that is neither a comment nor a string. */
function code(text: string, f: (from: number, to: number) => void) {
  let i = 0, start = 0;
  const skip = (to: number) => { if (i > start) f(start, i); i = start = to; };
  while (i < text.length) {
    if (text.startsWith("--", i)) { const e = text.indexOf("\n", i); skip(e < 0 ? text.length : e); }
    else if (text.startsWith("/-", i)) {
      let depth = 1, j = i + 2;
      while (j < text.length && depth) { if (text.startsWith("-/", j)) { depth--; j += 2; } else if (text.startsWith("/-", j)) { depth++; j += 2; } else j++; }
      skip(j);
    } else if (text[i] === '"') { let j = i + 1; while (j < text.length && text[j] !== '"') j += text[j] === "\\" ? 2 : 1; skip(Math.min(j + 1, text.length)); }
    else i++;
  }
  if (i > start) f(start, i);
}

/** Exponents written with raised characters, as `^`, which Lean reads: `x²` is `x^2` and `x⁻²` is `x^(-2)`.
 * Marks that mean something else to Lean stay: `A⁻¹`, `Aᵀ`, `Rˣ`, `M⁰`, `x⁺`, and the spaces ℓ² and L². */
export function plainPowers(text: string): string {
  let out = "", done = 0;
  code(text, (from, to) => {
    const s = text.slice(from, to)
      // typed one after another: `x^2` and then ³, or `x^n` and then ⁺¹
      .replace(/\^(\d+)([⁰¹²³⁴⁵⁶⁷⁸⁹]+)/g, (_, a: string, b: string) => "^" + a + [...b].map((c) => up[c]).join(""))
      .replace(/\^(\d+|[a-z])([⁺⁻][⁰¹²³⁴⁵⁶⁷⁸⁹ⁿⁱʲᵏᵐ]+)/g, (_, a: string, b: string) => `^(${a}${[...b].map((c) => up[c]).join("")})`);
    out += text.slice(done, from) + s.replace(/((?!\p{Lm}|[⁺⁻])[\p{L}\p{N}_'!?)\]}₀-₉])([⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁽⁾ⁿⁱᵃᵇᵈᵉʲᵏᵐᵖʳˢᵗʸᶻ]+)(?![\p{Lm}\p{No}⁺⁻])/gu, (all, base: string, sup: string) => {
      if (/^(⁻¹|⁺¹|⁰|⁺|⁻)$/.test(sup) || /[ℓL]/.test(base) || !/[⁰¹²³⁴⁵⁶⁷⁸⁹ⁿⁱᵃᵇᵈᵉʲᵏᵐᵖʳˢᵗʸᶻ]$|⁾$/.test(sup)) return all;
      const e = [...sup].map((c) => up[c]).join("");
      return base + "^" + (/^(\d+|[a-z]|\(.*\))$/.test(e) ? e : `(${e})`);
    });
    done = to;
  });
  return out + text.slice(done);
}

/** What the keyboard of a phone makes of quotes, dashes and dots, as Lean has them. */
export const plainKeys = (s: string) => s.replace(/[“”„]/g, '"').replace(/[‘’]/g, "'").replace(/—/g, "--").replace(/…/g, "...");

export interface Shown { from: number; to: number; text: string; kind: "sign" | "up" | "down" }
const signs: Record<string, string> = { "->": "→", "<-": "←", "<->": "↔", "=>": "⇒", "<=": "≤", ">=": "≥", "/\\": "∧", "\\/": "∨" };

/** The places where the page shows something nicer than the text: powers, indices and arrows. */
export function shown(text: string): Shown[] {
  const found: Shown[] = [];
  const add = (from: number, to: number, body: string, m: Map<string, string>, kind: "up" | "down") => {
    const c = convert(body, m);
    found.push({ from, to, text: c ?? body, kind: c === undefined ? kind : "sign" });
  };
  code(text, (from, to) => {
    const s = text.slice(from, to);
    // x^2, x ^ n, x^(n+1), x^-1
    for (const m of s.matchAll(/(?<=[\p{L}\p{N}_'!?)\]}₀-₉ᵀ]) ?\^ ?(-?\d+(?:\.\d+)?|[\p{L}][\p{L}\p{N}_'₀-₉]*|\([^()\n]+\))(?![\p{L}\p{N}_'⟮.^])/gu)) {
      const b = m[1]!;
      add(from + m.index, from + m.index + m[0].length, b.startsWith("(") ? b.slice(1, -1).trim() : b, raised, "up");
    }
    // x_1, a_n: one letter and its index. Longer names keep their underscore.
    for (const m of s.matchAll(/(?<![\p{L}\p{N}_'.₀-₉])[\p{L}](_(\d+|[\p{L}]))(?![\p{L}\p{N}_'₀-₉])/gu))
      add(from + m.index + m[0].length - m[1]!.length, from + m.index + m[0].length, m[2]!, lowered, "down");
    for (const m of s.matchAll(/(?<![-<>=|!&*+/\\:~])(<->|->|<-|=>|<=|>=|\/\\|\\\/)(?![-<>=|!&*+/\\:~])/g))
      found.push({ from: from + m.index, to: from + m.index + m[0].length, text: signs[m[0]]!, kind: "sign" });
  });
  return found.sort((a, b) => a.from - b.from);
}
