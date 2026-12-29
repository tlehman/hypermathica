import type { Diagram, DiagramItem } from "./types.ts";
import { at, h, s } from "./dom.ts";

/** What the picture means, in the language of lean-tikz. `diagram?` also asks Lean to fill the holes. */
export function diagramSource(title: string, items: DiagramItem[], solve: boolean): string {
  const num = (x?: number) => String(Math.round((x ?? 0) * 100) / 100);
  const lines = items.map((i) => {
    const opts = [
      i.tex ? `tex r${JSON.stringify(i.tex).replace(/\\\\/g, "\\")}` : "", i.bend ? `bend ${num(i.bend)}` : "",
      i.swap ? "swap" : "", i.dashed ? "dashed" : ""].filter(Boolean).map((o) => " " + o).join("");
    const term = i.term?.trim() ? ` := ${i.term.trim()}` : "";
    const name = i.name ? `${i.name} : ` : "";
    switch (i.kind) {
      case "obj": return `  obj ${i.id} at (${num(i.row)}, ${num(i.col)})${opts}${term}`;
      case "comm": return `  comm at (${num(i.row)}, ${num(i.col)})${opts}${term}`;
      default: return `  ${i.kind} ${name}${i.src} ${i.tgt}${opts}${term}`;
    }
  });
  return [`diagram${solve ? "?" : ""} ${JSON.stringify(title)}`, ...lines].join("\n");
}

const words: Record<string, string> = {
  ok: "checked", loose: "fits, but not proved", open: "waits for one of its ends", hole: "no term yet", mismatch: "does not fit", error: "wrong",
};

/** A commutative diagram as Lean reported it, and a canvas to draw on. */
export function diagram(d: Diagram, write?: (source: string) => void, changes: (source: string) => boolean = () => true): HTMLElement {
  const box = h("div", { class: "figure diagram" });
  const view = () => {
    const pic = h("div", { class: "drawn" });
    // the SVG is made by the kernel, but its labels are the user's: it is shown as an image, which runs nothing
    if (d.svg) pic.append(h("img", { src: `data:image/svg+xml;utf8,${encodeURIComponent(d.svg)}`, alt: `the diagram ${d.title}` }));
    const bad = d.items.filter((i) => i.state !== "ok");
    const label = (i: DiagramItem) => i.kind === "obj" ? i.id : i.kind === "comm" ? "⟳" : i.name ?? `${i.src} → ${i.tgt}`;
    box.replaceChildren(pic,
      h("p", { class: `status ${d.status ?? ""}` }, d.items.length === 0 ? "An empty diagram." : bad.length === 0 ? "Checked: every object, arrow and ⟳ is bound to a term that fits." : `${d.items.length - bad.length} of ${d.items.length} checked.`),
      bad.length > 0 && h("ul", { class: "states" }, ...bad.map((i) => h("li", { class: i.state }, h("b", {}, label(i) ?? ""), ` ${words[i.state] ?? i.state}${i.why ? `: ${i.why}` : ""}`))) || "",
      (d.notes?.length ?? 0) > 0 && h("ul", { class: "states" }, ...d.notes!.map((n) => h("li", {}, n))) || "",
      h("div", { class: "tools" },
        d.source && write && changes(d.source) && h("button", { class: "small", onclick: () => write(d.source!) }, "Use the solution"),
        write && h("button", { class: "small", onclick: edit }, "Draw"),
        write && bad.length > 0 && !d.source && h("button", { class: "small", onclick: () => write(diagramSource(d.title, d.items, true)) }, "Solve"),
        d.tikz && h("button", { class: "small", onclick: (e: Event) => { void navigator.clipboard.writeText(d.tikz!); (e.target as Element).textContent = "Copied"; } }, "Copy TikZ")));
  };

  const edit = () => {
    const items = d.items.map((i) => ({ ...i }));
    const objs = () => items.filter((i) => i.kind === "obj");
    const U = 110;
    const cols = Math.max(3, ...items.map((i) => (i.col ?? 0) + 1)), rows = Math.max(2, ...items.map((i) => (i.row ?? 0) + 1));
    const svg = s("svg", { viewBox: `${-U * 0.6} ${-U * 0.6} ${cols * U + U * 0.2} ${rows * U + U * 0.2}`, class: "canvas" });
    const P = (i: DiagramItem): [number, number] => [(i.col ?? 0) * U, (i.row ?? 0) * U];
    let selected: DiagramItem | undefined, from: DiagramItem | undefined, tip: [number, number] | undefined, moved = false;
    let mode: "draw" | "move" | "comm" = "draw";
    const near = ([x, y]: [number, number]) => items.find((i) => (i.kind === "obj" || i.kind === "comm") && Math.hypot(P(i)[0] - x, P(i)[1] - y) < 20);
    const title = h("input", { value: d.title, "aria-label": "title" });
    const panel = h("div", { class: "panel" });
    const curve = (a: [number, number], b: [number, number], bend = 0) => {
      const dx = b[0] - a[0], dy = b[1] - a[1], l = Math.hypot(dx, dy) || 1;
      // the ends keep clear of the letters; a bend to the left is positive, as in TikZ
      const k = 20 / l, p = [a[0] + dx * k, a[1] + dy * k], q = [b[0] - dx * k, b[1] - dy * k];
      const o = Math.tan((bend * Math.PI) / 360) * l, c = [(a[0] + b[0]) / 2 + (dy / l) * o, (a[1] + b[1]) / 2 - (dx / l) * o];
      return { d: `M${p[0]} ${p[1]}Q${c[0]} ${c[1]} ${q[0]} ${q[1]}`, mid: [(p[0]! + 2 * c[0]! + q[0]!) / 4, (p[1]! + 2 * c[1]! + q[1]!) / 4] as [number, number], end: q, way: Math.atan2(q[1]! - c[1]!, q[0]! - c[0]!) };
    };
    const pathOf = (i: DiagramItem) => {
      const end = (n?: string): [number, number] | undefined => {
        const o = objs().find((x) => x.id === n); if (o) return P(o);
        const f = items.find((x) => x.kind === "hom" && x.name === n), c: ReturnType<typeof curve> | undefined = f && f !== i ? pathOf(f) : undefined;
        return c?.mid;
      };
      const a = end(i.src), b = end(i.tgt);
      return a && b ? curve(a, b, i.bend) : undefined;
    };
    const redraw = () => {
      const kids: (Node | string)[] = [];
      for (const i of items) {
        const on = i === selected ? " on" : "";
        if (i.kind === "hom" || i.kind === "cell") {
          const c = pathOf(i); if (!c) continue;
          const g = s("g", { class: `arrow${on}`, onclick: (e: Event) => { e.stopPropagation(); select(i); } },
            s("path", { d: c.d, class: "hit" }), s("path", { d: c.d, class: "line", "stroke-dasharray": i.dashed ? "6 5" : undefined }),
            s("path", { d: "M-9 -4.5L0 0L-9 4.5", class: "line", transform: `translate(${c.end[0]} ${c.end[1]}) rotate(${(c.way * 180) / Math.PI})` }),
            s("text", { x: c.mid[0] + 9, y: c.mid[1] - 7 }, i.tex ?? i.term ?? i.name ?? "?"));
          kids.push(g);
        } else {
          const [x, y] = P(i);
          kids.push(s("g", { class: `node${on}` }, s("circle", { cx: x, cy: y, r: 18 }), s("text", { x, y: y + 6, "text-anchor": "middle" }, i.kind === "comm" ? "⟳" : i.id ?? "")));
        }
      }
      if (from && tip) kids.push(s("path", { d: curve(P(from), tip).d, class: "line new" }));
      svg.replaceChildren(...kids);
    };
    const field = (label: string, value: string, set: (v: string) => void) =>
      h("label", {}, label, h("input", { value, spellcheck: "false", autocapitalize: "off", oninput: (e: Event) => { set((e.target as HTMLInputElement).value); redraw(); } }));
    const select = (i?: DiagramItem) => {
      selected = i; redraw();
      if (!i) { panel.replaceChildren(h("span", { class: "hint" }, "Click to place an object. Drag from one object to another for an arrow.")); return; }
      const check = (label: string, key: "dashed" | "swap") => h("label", {}, h("input", { type: "checkbox", checked: !!i[key], onchange: (e: Event) => { i[key] = (e.target as HTMLInputElement).checked; redraw(); } }), label);
      panel.replaceChildren(
        i.kind === "obj" ? field("name", i.id ?? "", (v) => {
          if (!/^[\p{L}_][\p{L}\p{N}_']*$/u.test(v) || objs().some((o) => o !== i && o.id === v)) return;
          for (const x of items) { if (x.src === i.id) x.src = v; if (x.tgt === i.id) x.tgt = v; }
          i.id = v;
        }) : "",
        field("term", i.term ?? "", (v) => (i.term = v)),
        i.kind === "hom" ? h("label", {}, "bend", h("input", { type: "range", min: -60, max: 60, step: 10, value: i.bend ?? 0, oninput: (e: Event) => { i.bend = Number((e.target as HTMLInputElement).value); redraw(); } })) : "",
        i.kind === "hom" ? check("dashed", "dashed") : "", i.kind === "hom" ? check("label on the other side", "swap") : "",
        h("button", { class: "small", onclick: () => {
          const gone = new Set<DiagramItem>([i]);
          for (let again = true; again;) {
            again = false;
            for (const x of items) if (!gone.has(x) && [...gone].some((g) => { const n = g.kind === "obj" ? g.id : g.name; return n && (x.src === n || x.tgt === n); })) { gone.add(x); again = true; }
          }
          for (let k = items.length - 1; k >= 0; k--) if (gone.has(items[k]!)) items.splice(k, 1);
          select();
        } }, "Delete"));
    };
    const snap = (v: number) => Math.round((v / U) * 4) / 4;
    svg.addEventListener("pointerdown", (e) => {
      if ((e.target as Element).closest(".arrow")) return;
      const p = at(svg, e), i = near(p);
      moved = false;
      if (i) { from = i; tip = undefined; svg.setPointerCapture(e.pointerId); return; }
      if (mode === "comm") { const c: DiagramItem = { kind: "comm", state: "hole", col: snap(p[0]), row: snap(p[1]) }; items.push(c); return select(c); }
      if (mode === "move") return select();
      const id = [..."ABCDEFGHIJKLMNOPQRSTUVWXYZ"].find((n) => !objs().some((o) => o.id === n)) ?? `X${objs().length}`;
      const o: DiagramItem = { kind: "obj", state: "hole", id, col: snap(p[0]), row: snap(p[1]) };
      // an arrow names its ends above it, so objects come first
      items.splice(objs().length ? items.lastIndexOf(objs().at(-1)!) + 1 : 0, 0, o);
      select(o);
    });
    svg.addEventListener("pointermove", (e) => {
      if (!from) return;
      const p = at(svg, e); moved = true;
      if (mode === "move" || from.kind === "comm") { from.col = snap(p[0]); from.row = snap(p[1]); } else tip = p;
      redraw();
    });
    svg.addEventListener("pointerup", (e) => {
      if (!from) return;
      const a = from, b = near(at(svg, e)), drew = moved && tip;
      from = tip = undefined;
      if (drew && b && b !== a && a.kind === "obj" && b.kind === "obj") {
        const m: DiagramItem = { kind: "hom", state: "hole", src: a.id, tgt: b.id };
        const last = items.findLastIndex((x) => x.kind === "obj" || x.kind === "hom");
        items.splice(last + 1, 0, m); select(m);
      } else if (!moved) select(a); else redraw();
    });
    const modes: ["draw" | "comm" | "move", string][] = [["draw", "Objects and arrows"], ["comm", "⟳"], ["move", "Move"]];
    const buttons = modes.map(([m, l]) => h("button", { class: "small", "aria-pressed": String(m === mode), onclick: () => { mode = m; buttons.forEach((b, k) => b.setAttribute("aria-pressed", String(modes[k]![0] === m))); } }, l));
    const done = (solve: boolean) => write!(diagramSource(title.value, items, solve));
    box.replaceChildren(h("div", { class: "tools" }, title, ...buttons), svg, panel,
      h("div", { class: "tools" }, h("button", { class: "small", onclick: () => done(false) }, "Check"), h("button", { class: "small", onclick: () => done(true) }, "Solve"), h("button", { class: "small", onclick: view }, "Cancel")));
    select();
  };
  if (write && d.items.length === 0) edit(); else view();
  return box;
}
