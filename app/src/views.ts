import type { Item, Trust, View } from "./types.ts";
import { h } from "./dom.ts";
import { markdown, tex } from "./tex.ts";
import { plot } from "./plot.ts";
import { scene } from "./scene.ts";
import { graph, type GraphHistory } from "./graph.ts";
import { diagram } from "./diagram.ts";

export interface Page {
  /** Puts `source` in the place of the command that made a picture, and runs the cell. */
  write(source: string, kind: "diagram" | "graph"): void;
  /** Would `write` change the cell? */
  changes(source: string, kind: "diagram" | "graph"): boolean;
  /** the edits of the graphs in this cell, by name */
  graphs: Map<string, GraphHistory>;
  ask(question: string): void;
}

const marks = {
  proved: ["■", "Proved. Lean's kernel checked it."],
  computed: ["□", "Computed by compiled code, not proved."],
  sampled: ["~", "Floating point: a picture, not a claim."],
} as const;

function trust(t: Trust, details: [string, string][]): HTMLElement | "" {
  const rows = [...details];
  let key: keyof typeof marks | undefined;
  if (t !== "shown") {
    if ("proved" in t) {
      key = "proved";
      const p = t.proved;
      rows.unshift(["Statement", p.statement], ["Proof", p.by_], ["Axioms", p.axioms.join(", ") || (p.by_ === "SymLean" ? "those of SymLean's proof" : "none")]);
    } else if ("computed" in t) { key = "computed"; rows.unshift(["How", t.computed.how]); }
    else { key = "sampled"; rows.unshift(["How", t.sampled.how]); }
  }
  if (!key && rows.length === 0) return "";
  const [mark, words] = key ? marks[key] : ["·", "Shown as entered. Nothing is claimed."];
  return h("details", { class: `trust ${key ?? "shown"}` }, h("summary", { title: words, "aria-label": words }, mark),
    h("div", { class: "why" }, h("p", {}, words), h("dl", {}, ...rows.flatMap(([k, v]) => [h("dt", {}, k), h("dd", {}, v)]))));
}

export function show(v: View, page: Page): HTMLElement {
  if ("tex" in v) return tex(v.tex.s);
  if ("text" in v) return h("span", { class: "plain" }, v.text.s);
  if ("code" in v) return h("pre", { class: "code" }, v.code.s);
  if ("markdown" in v) return markdown(v.markdown.s);
  if ("svg" in v) return h("img", { src: `data:image/svg+xml;utf8,${encodeURIComponent(v.svg.s)}`, alt: "a picture" });
  if ("plot" in v) return plot(v.plot.p);
  if ("scene" in v) return scene(v.scene.s);
  if ("graph" in v) return graph(v.graph.g, v.graph.g.name ? (s) => page.write(s, "graph") : undefined, page.graphs);
  if ("diagram" in v) return diagram(v.diagram.spec, (s) => page.write(s, "diagram"), (s) => page.changes(s, "diagram"));
  if ("column" in v) return h("div", { class: "column" }, ...v.column.vs.map((x) => show(x, page)));
  if ("table" in v) return h("div", { class: "scroll" }, h("table", {},
    v.table.header.some(Boolean) && h("thead", {}, h("tr", {}, ...v.table.header.map((c) => h("th", {}, c)))),
    h("tbody", {}, ...v.table.rows.map((r) => h("tr", {}, ...r.map((c) => h("td", {}, show(c, page))))))));
  if ("ask" in v) return h("div", { class: "column" }, h("p", {}, v.ask.question), h("div", {}, h("button", { class: "small", onclick: () => page.ask(v.ask.question) }, "Ask the AI")));
  const a = v.answer;
  return h("div", { class: "answer" }, h("div", { class: "value" }, show(a.output, page)), trust(a.trust, a.details));
}

export function item(i: Item, page: Page): HTMLElement {
  if ("view" in i) return show(i.view.view, page);
  const m = i.message;
  return h("div", { class: `message ${m.severity}` }, m.severity !== "info" && h("span", { class: "where" }, `${m.severity}, line ${m.line + 1}`), h("pre", {}, m.text));
}

/** The first view of the wanted kind, for the page to act on. */
export const question = (items: Item[]) => {
  for (const i of items) if ("view" in i && "ask" in i.view.view) return i.view.view.ask.question;
  return undefined;
};

