import type { GraphPic } from "./types.ts";
import { at, h, s } from "./dom.ts";

type Point = [number, number];
type Edge = [number, number];

/** Positions for a graph that has none: a circle first, then springs. Always the same for the same
 * graph and `seed`; another seed starts from other places. */
export function layout(n: number, edges: Edge[], seed = 0): Point[] {
  let r = seed * 2654435761 >>> 0;
  const random = () => { r = (r + 0x6d2b79f5) >>> 0; let t = Math.imul(r ^ (r >>> 15), 1 | r); t ^= t + Math.imul(t ^ (t >>> 7), 61 | t); return ((t ^ (t >>> 14)) >>> 0) / 2 ** 32; };
  const p: Point[] = Array.from({ length: n }, (_, i) => seed ? [2 * random() - 1, 2 * random() - 1] : [Math.cos((2 * Math.PI * i) / n - Math.PI / 2), Math.sin((2 * Math.PI * i) / n - Math.PI / 2)]);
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
    // a little pull to the middle, or parts that are not joined would drift apart
    for (let i = 0; i < n; i++) { f[i]![0] -= p[i]![0] * k * 0.3; f[i]![1] -= p[i]![1] * k * 0.3; }
    const heat = 0.1 * (1 - step / 300);
    for (let i = 0; i < n; i++) {
      const [x, y] = f[i]!, m = Math.hypot(x, y) || 1;
      p[i]![0] += (x / m) * Math.min(m, heat); p[i]![1] += (y / m) * Math.min(m, heat);
    }
  }
  return p;
}

/** How many pairs of edges cross. */
export function crossings(p: Point[], edges: Edge[]): number {
  const side = (a: Point, b: Point, c: Point) => Math.sign((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]));
  let count = 0;
  edges.forEach(([a, b], i) => { for (const [c, d] of edges.slice(0, i)) {
    if (a === c || a === d || b === c || b === d) continue;
    const [A, B, C, D] = [p[a]!, p[b]!, p[c]!, p[d]!];
    if (side(A, B, C) !== side(A, B, D) && side(C, D, A) !== side(C, D, B)) count++;
  } });
  return count;
}

/** Tutte's drawing: a cycle around the outside, and every other vertex in the middle of its
 * neighbours. If the graph is planar and 3-connected and the cycle is a face, no edges cross. */
function tutte(n: number, near: number[][], cycle: number[]): Point[] {
  const p: Point[] = Array.from({ length: n }, () => [0, 0]);
  const fixed = new Set(cycle);
  cycle.forEach((v, i) => { const t = (2 * Math.PI * (i + 0.5)) / cycle.length + Math.PI / 2; p[v] = [Math.cos(t), Math.sin(t)]; });
  for (let step = 0; step < 200; step++) for (let v = 0; v < n; v++) {
    const m = near[v]!;
    if (fixed.has(v) || !m.length) continue;
    p[v] = [m.reduce((s, w) => s + p[w]![0], 0) / m.length, m.reduce((s, w) => s + p[w]![1], 0) / m.length];
  }
  return p;
}

/** A shortest cycle through the edge a-b. */
function cycleOn(a: number, b: number, near: number[][]): number[] | undefined {
  const back = new Map<number, number>([[a, a]]), queue = [a];
  for (const v of queue) for (const w of near[v]!) {
    if (back.has(w) || (v === a && w === b)) continue;
    back.set(w, v); queue.push(w);
    if (w === b) { const c = [b]; while (c.at(-1) !== a) c.push(back.get(c.at(-1)!)!); return c; }
  }
}

/** What is wrong with a drawing: edges that cross, and vertices that lie on each other or on an edge. */
export function faults(p: Point[], edges: Edge[]): number {
  const xs = p.map((q) => q[0]), ys = p.map((q) => q[1]);
  const close = 0.05 * Math.max(Math.max(...xs) - Math.min(...xs), Math.max(...ys) - Math.min(...ys));
  let bad = crossings(p, edges);
  for (let i = 0; i < p.length; i++) for (let j = 0; j < i; j++) if (Math.hypot(p[i]![0] - p[j]![0], p[i]![1] - p[j]![1]) < close) bad += 2;
  for (const [a, b] of edges) p.forEach((q, v) => {
    if (v === a || v === b) return;
    const [A, B] = [p[a]!, p[b]!], dx = B[0] - A[0], dy = B[1] - A[1], d = Math.hypot(dx, dy) || 1;
    const t = ((q[0] - A[0]) * dx + (q[1] - A[1]) * dy) / (d * d);
    if (t > 0 && t < 1 && Math.abs((q[0] - A[0]) * dy - (q[1] - A[1]) * dx) / d < close) bad++;
  });
  return bad;
}

/** A new drawing with as few faults as can be found, by springs from several starts and by Tutte's
 * way. `turn` counts the requests: asking again gives another of the best ones. */
export function embed(n: number, edges: Edge[], turn = 0): Point[] {
  const starts = n > 60 ? 2 : n > 25 ? 8 : 20;
  const drawings = Array.from({ length: starts }, (_, i) => layout(n, edges, turn * starts + i + 1));
  if (n <= 60) {
    const near: number[][] = Array.from({ length: n }, () => []);
    for (const [a, b] of edges) { near[a]!.push(b); near[b]!.push(a); }
    const seen = new Set<string>();
    for (const [a, b] of edges.slice(0, 40)) {
      const c = cycleOn(a, b, near), key = c && [...c].sort().join();
      if (c && !seen.has(key!)) { seen.add(key!); drawings.push(tutte(n, near, c)); }
    }
  }
  const uneven = (p: Point[]) => { const l = edges.map(([a, b]) => Math.hypot(p[a]![0] - p[b]![0], p[a]![1] - p[b]![1])); return l.length ? 1 - Math.min(...l) / Math.max(...l) : 0; };
  const rated = drawings.map((p) => ({ p, bad: faults(p, edges), uneven: uneven(p) })).sort((x, y) => x.bad - y.bad || x.uneven - y.uneven);
  const best = rated.filter((d) => d.bad === rated[0]!.bad);
  return best[turn % best.length]!.p;
}

/** What an edit replaced. `saved`: the edit was written into the cell, and so is its undoing. */
interface Step { pos: Point[]; edges: Edge[]; saved: boolean }
/** The edits of a graph. It outlives the picture, which is made again whenever the cell runs. */
export interface GraphHistory { steps: Step[]; kept: number; turn: number; shape: string }

/** The command that declares the graph as it is drawn. */
export function graphSource(name: string, pos: [number, number][], edges: [number, number][]): string {
  const f = (x: number) => { const r = Math.round(x * 100) / 100; return Object.is(r, -0) ? "0" : String(r); };
  return `graph ${name || "G"} on ${pos.length} := ${edges.map(([a, b]) => `${a}-${b}`).join(", ")}` +
    (pos.length ? `\n  at ${pos.map(([x, y]) => `(${f(x)}, ${f(y)})`).join(" ")}` : "");
}

const W = 460, H = 340, R = 13;

/** Puts a drawing into the middle of the picture, as large as it fits. */
function fit(raw: Point[]): Point[] {
  const xs = raw.map((p) => p[0]), ys = raw.map((p) => p[1]);
  const lo = [Math.min(...xs), Math.min(...ys)], hi = [Math.max(...xs), Math.max(...ys)];
  const scale = raw.length > 1 ? Math.min((W - 60) / Math.max(hi[0]! - lo[0]!, 1e-6), (H - 60) / Math.max(hi[1]! - lo[1]!, 1e-6)) : 100;
  return raw.map(([x, y]) => [W / 2 + (x - (lo[0]! + hi[0]!) / 2) * scale, H / 2 + (y - (lo[1]! + hi[1]!) / 2) * scale]);
}

/** A graph, to look at, or with `write` also to draw. */
export function graph(g: GraphPic, write?: (source: string) => void, memory = new Map<string, GraphHistory>()): HTMLElement {
  // fit once; what is drawn after that keeps its scale
  let pos = fit(g.positions.length === g.n && g.n ? g.positions : layout(g.n, g.edges));
  let edges = g.edges.map((e) => [...e] as Edge);
  const shape = () => JSON.stringify([pos.length, edges]);
  const first = { shape: shape(), pos: JSON.stringify(pos) };
  const svg = s("svg", { viewBox: `0 0 ${W} ${H}`, class: write ? "graph editable" : "graph", role: "img", "aria-label": `graph with ${g.n} vertices and ${g.edges.length} edges` });
  let mode: "join" | "move" | "erase" = "join";
  let from: number | undefined, tip: Point | undefined;
  const near = ([x, y]: Point) => { const i = pos.findIndex((p) => Math.hypot(p[0] - x, p[1] - y) < R + 7); return i < 0 ? undefined : i; };
  const redraw = () => {
    const same = shape() === first.shape;
    svg.replaceChildren(
      ...edges.map(([a, b], i) => s("line", { x1: pos[a]![0], y1: pos[a]![1], x2: pos[b]![0], y2: pos[b]![1], class: "edge", "data-edge": i })),
      from !== undefined && tip && mode === "join" ? s("line", { x1: pos[from]![0], y1: pos[from]![1], x2: tip[0], y2: tip[1], class: "edge new" }) : "",
      ...pos.map(([x, y], i) => s("g", {},
        s("circle", { cx: x, cy: y, r: R, class: "vertex", style: same && g.colours[i] !== undefined ? `stroke: var(--series-${(g.colours[i]! % 8) + 1})` : undefined }),
        s("text", { x, y: y + 4.5, "text-anchor": "middle" }, g.labels[i] ?? String(i)))));
  };
  redraw();
  if (!write) return h("div", { class: "figure" }, svg);

  let past = memory.get(g.name);
  // somebody wrote another graph into the cell: the old edits are not about it
  if (!past || past.shape !== first.shape) memory.set(g.name, past = { steps: [], kept: 0, turn: 0, shape: first.shape });
  const history = past;
  // edits that were not kept are gone with their picture
  history.steps.length = Math.min(history.steps.length, history.kept);

  const use = () => {
    history.kept = history.steps.length; history.shape = shape();
    write(graphSource(g.name, pos.map(([x, y]) => [(x - W / 2) / 100, (y - H / 2) / 100]), edges));
  };
  const save = h("button", { class: "small", onclick: use }, "Use this graph");
  const undo = h("button", { class: "small", title: "Take back the last edit", onclick: () => {
    const last = history.steps.pop();
    if (!last) return;
    pos = last.pos; edges = last.edges;
    show();
    if (last.saved) use();
  } }, "Undo");
  const show = () => {
    redraw();
    undo.disabled = !history.steps.length;
    save.hidden = shape() === first.shape && JSON.stringify(pos) === first.pos;
  };
  /** Call it before an edit. */
  const remember = (saved = false) => { history.steps.push({ pos: pos.map((p) => [...p] as Point), edges: edges.map((e) => [...e] as Edge), saved }); if (history.steps.length > 200) history.steps.shift(); };

  const again = h("button", { class: "small", title: "Draw the graph anew, with few crossings, and save where its vertices are", onclick: () => {
    if (!pos.length) return;
    remember(true);
    const start = pos, end = fit(embed(pos.length, edges, history.turn++));
    tools.inert = true; svg.style.pointerEvents = "none";
    const t0 = performance.now(), time = matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : 450;
    const step = () => {
      const t = time ? Math.min((performance.now() - t0) / time, 1) : 1, e = 1 - (1 - t) ** 3;
      pos = t < 1 ? start.map(([x, y], i) => [x + (end[i]![0] - x) * e, y + (end[i]![1] - y) * e]) : end;
      if (t < 1) { redraw(); return void requestAnimationFrame(step); }
      tools.inert = false; svg.style.pointerEvents = "";
      show(); use();
    };
    step();
  } }, "Re-embed");

  let moved = false;
  svg.addEventListener("pointerdown", (e) => {
    const p = at(svg, e), v = near(p);
    if (mode === "erase") {
      const edge = (e.target as Element).getAttribute("data-edge");
      if (v !== undefined) {
        remember();
        pos.splice(v, 1);
        edges = edges.filter((x) => !x.includes(v)).map(([a, b]) => [a > v ? a - 1 : a, b > v ? b - 1 : b]);
      } else if (edge !== null) { remember(); edges.splice(Number(edge), 1); }
      return show();
    }
    if (v === undefined) { if (mode === "join") { remember(); pos.push(p); show(); } return; }
    from = v; tip = p; moved = false; svg.setPointerCapture(e.pointerId);
  });
  svg.addEventListener("pointermove", (e) => {
    if (from === undefined) return;
    tip = at(svg, e);
    if (mode === "move") { if (!moved) { remember(); moved = true; } pos[from] = tip; show(); } else redraw();
  });
  svg.addEventListener("pointerup", (e) => {
    if (from === undefined) return;
    const a = from, b = near(at(svg, e));
    from = tip = undefined;
    if (mode === "join" && b !== undefined && a !== b) {
      remember();
      const i = edges.findIndex((x) => x.includes(a) && x.includes(b));
      if (i < 0) edges.push(a < b ? [a, b] : [b, a]); else edges.splice(i, 1);
    }
    show();
  });
  svg.addEventListener("pointercancel", () => { from = tip = undefined; redraw(); });
  const modes: ["join" | "move" | "erase", string, string][] = [["join", "Draw", "Click to add a vertex. Drag from one vertex to another to join them, or to part them."], ["move", "Move", "Drag a vertex."], ["erase", "Erase", "Click a vertex or an edge."]];
  const hint = h("span", { class: "hint" }, modes[0]![2]);
  const buttons = modes.map(([m, label, tip]) => h("button", { class: "small", "aria-pressed": String(m === mode), onclick: () => {
    mode = m; hint.textContent = tip; buttons.forEach((b, i) => b.setAttribute("aria-pressed", String(modes[i]![0] === m)));
  } }, label));
  const tools = h("div", { class: "tools" }, ...buttons, undo, again, save, hint);
  show();
  return h("div", { class: "figure" }, svg, tools);
}
