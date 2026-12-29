import type { GraphPic } from "./types.ts";
import { at, h, s } from "./dom.ts";

/** Positions for a graph that has none: a circle first, then springs. Always the same for the same graph. */
export function layout(n: number, edges: [number, number][]): [number, number][] {
  const p: [number, number][] = Array.from({ length: n }, (_, i) => [Math.cos((2 * Math.PI * i) / n - Math.PI / 2), Math.sin((2 * Math.PI * i) / n - Math.PI / 2)]);
  const k = Math.sqrt(4 / Math.max(n, 1)) * 0.8;
  for (let step = 0; step < 300; step++) {
    const f = p.map(() => [0, 0] as [number, number]);
    for (let i = 0; i < n; i++) for (let j = 0; j < i; j++) {
      const dx = p[i]![0] - p[j]![0] || 1e-3, dy = p[i]![1] - p[j]![1], d2 = dx * dx + dy * dy + 1e-6, r = (k * k) / d2;
      f[i]![0] += dx * r; f[i]![1] += dy * r; f[j]![0] -= dx * r; f[j]![1] -= dy * r;
    }
    for (const [i, j] of edges) {
      const dx = p[i]![0] - p[j]![0], dy = p[i]![1] - p[j]![1], d = Math.hypot(dx, dy) / k;
      f[i]![0] -= dx * d; f[i]![1] -= dy * d; f[j]![0] += dx * d; f[j]![1] += dy * d;
    }
    const heat = 0.1 * (1 - step / 300);
    for (let i = 0; i < n; i++) {
      const [x, y] = f[i]!, m = Math.hypot(x, y) || 1;
      p[i]![0] += (x / m) * Math.min(m, heat); p[i]![1] += (y / m) * Math.min(m, heat);
    }
  }
  return p;
}

/** The command that declares the graph as it is drawn. */
export function graphSource(name: string, pos: [number, number][], edges: [number, number][]): string {
  const f = (x: number) => { const r = Math.round(x * 100) / 100; return Object.is(r, -0) ? "0" : String(r); };
  return `graph ${name || "G"} on ${pos.length} := ${edges.map(([a, b]) => `${a}-${b}`).join(", ")}` +
    (pos.length ? `\n  at ${pos.map(([x, y]) => `(${f(x)}, ${f(y)})`).join(" ")}` : "");
}

/** A graph, to look at, or with `write` also to draw. */
export function graph(g: GraphPic, write?: (source: string) => void): HTMLElement {
  const W = 460, H = 340, R = 13;
  let raw = g.positions.length === g.n && g.n ? g.positions.map((p) => [...p] as [number, number]) : layout(g.n, g.edges);
  // fit once; what is drawn after that keeps its scale
  const xs = raw.map((p) => p[0]), ys = raw.map((p) => p[1]);
  const lo = [Math.min(...xs, 0), Math.min(...ys, 0)], hi = [Math.max(...xs, 0), Math.max(...ys, 0)];
  const scale = raw.length > 1 ? Math.min((W - 60) / Math.max(hi[0]! - lo[0]!, 1e-6), (H - 60) / Math.max(hi[1]! - lo[1]!, 1e-6)) : 100;
  const mid = [(lo[0]! + hi[0]!) / 2, (lo[1]! + hi[1]!) / 2];
  const pos = raw.map(([x, y]) => [W / 2 + (x - mid[0]!) * scale, H / 2 + (y - mid[1]!) * scale] as [number, number]);
  let edges = g.edges.map((e) => [...e] as [number, number]);
  let colours = g.colours;
  let changed = false;
  const svg = s("svg", { viewBox: `0 0 ${W} ${H}`, class: write ? "graph editable" : "graph", role: "img", "aria-label": `graph with ${g.n} vertices and ${g.edges.length} edges` });
  const save = h("button", { class: "small", hidden: true, onclick: () => write!(graphSource(g.name, pos.map(([x, y]) => [(x - W / 2) / 100, (y - H / 2) / 100]), edges)) }, "Use this graph");
  let mode: "join" | "move" | "erase" = "join";
  let from: number | undefined, tip: [number, number] | undefined;
  const near = ([x, y]: [number, number]) => { const i = pos.findIndex((p) => Math.hypot(p[0] - x, p[1] - y) < R + 7); return i < 0 ? undefined : i; };
  const redraw = () => {
    svg.replaceChildren(
      ...edges.map(([a, b], i) => s("line", { x1: pos[a]![0], y1: pos[a]![1], x2: pos[b]![0], y2: pos[b]![1], class: "edge", "data-edge": i })),
      from !== undefined && tip && mode === "join" ? s("line", { x1: pos[from]![0], y1: pos[from]![1], x2: tip[0], y2: tip[1], class: "edge new" }) : "",
      ...pos.map(([x, y], i) => s("g", {},
        s("circle", { cx: x, cy: y, r: R, class: "vertex", style: !changed && colours[i] !== undefined ? `stroke: var(--series-${(colours[i]! % 8) + 1})` : undefined }),
        s("text", { x, y: y + 4.5, "text-anchor": "middle" }, g.labels[i] ?? String(i)))));
  };
  const touch = () => { changed = true; colours = []; save.hidden = false; };
  redraw();
  if (!write) return h("div", { class: "figure" }, svg);
  svg.addEventListener("pointerdown", (e) => {
    const p = at(svg, e), v = near(p);
    if (mode === "erase") {
      const edge = (e.target as Element).getAttribute("data-edge");
      if (v !== undefined) {
        pos.splice(v, 1);
        edges = edges.filter((x) => !x.includes(v)).map(([a, b]) => [a > v ? a - 1 : a, b > v ? b - 1 : b]);
        touch();
      } else if (edge !== null) { edges.splice(Number(edge), 1); touch(); }
      return redraw();
    }
    if (v === undefined) { if (mode === "join") { pos.push(p); touch(); redraw(); } return; }
    from = v; tip = p; svg.setPointerCapture(e.pointerId);
  });
  svg.addEventListener("pointermove", (e) => {
    if (from === undefined) return;
    tip = at(svg, e);
    if (mode === "move") { pos[from] = tip; changed = true; save.hidden = false; }
    redraw();
  });
  svg.addEventListener("pointerup", (e) => {
    if (from === undefined) return;
    const a = from, b = near(at(svg, e));
    from = tip = undefined;
    if (mode === "join" && b !== undefined && a !== b) {
      const i = edges.findIndex((x) => x.includes(a) && x.includes(b));
      if (i < 0) edges.push(a < b ? [a, b] : [b, a]); else edges.splice(i, 1);
      touch();
    }
    redraw();
  });
  const modes: ["join" | "move" | "erase", string, string][] = [["join", "Draw", "Click to add a vertex. Drag from one vertex to another to join them, or to part them."], ["move", "Move", "Drag a vertex."], ["erase", "Erase", "Click a vertex or an edge."]];
  const hint = h("span", { class: "hint" }, modes[0]![2]);
  const buttons = modes.map(([m, label, tip]) => h("button", { class: "small", "aria-pressed": String(m === mode), onclick: () => {
    mode = m; hint.textContent = tip; buttons.forEach((b, i) => b.setAttribute("aria-pressed", String(modes[i]![0] === m)));
  } }, label));
  return h("div", { class: "figure" }, svg, h("div", { class: "tools" }, ...buttons, save, hint));
}
