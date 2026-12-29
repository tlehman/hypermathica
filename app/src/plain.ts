import type { Item, View } from "./types.ts";

/** A result in plain words, for the AI. The kernel has its own version for the AI's tools. */
export function plain(i: Item): string {
  if ("message" in i) return `${i.message.severity}: ${i.message.text}`;
  const go = (v: View): string => {
    if ("answer" in v) {
      const t = v.answer.trust;
      return `${go(v.answer.output)}  [${t === "shown" ? "shown" : Object.keys(t)[0]}]`;
    }
    if ("column" in v) return v.column.vs.map(go).join("\n");
    if ("table" in v) return v.table.rows.map((r) => r.map(go).join(" | ")).join("\n");
    if ("plot" in v) return `(plot of ${v.plot.p.traces.map((t) => t.label).join(", ")})`;
    if ("scene" in v) return "(picture in space)";
    if ("svg" in v) return "(picture)";
    if ("graph" in v) return `(graph on ${v.graph.g.n} vertices: ${v.graph.g.edges.map((e) => e.join("-")).join(", ")})`;
    if ("diagram" in v) return `(diagram "${v.diagram.spec.title}", ${v.diagram.spec.status}: ${v.diagram.spec.items.map((x) => `${x.kind} ${x.id ?? x.name ?? ""} ${x.state}${x.why ? ` (${x.why})` : ""}`).join("; ")})`;
    if ("ask" in v) return `(question: ${v.ask.question})`;
    return (Object.values(v)[0] as { s: string }).s;
  };
  return go(i.view.view);
}
