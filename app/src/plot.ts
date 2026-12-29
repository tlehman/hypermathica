import type { Plot } from "./types.ts";
import { h, s } from "./dom.ts";
import { tex } from "./tex.ts";

/** Round numbers that divide [a, b] into about `n` parts. */
export function ticks(a: number, b: number, n: number): number[] {
  const raw = (b - a) / n, p = 10 ** Math.floor(Math.log10(raw)), m = raw / p;
  const step = p * (m < 1.5 ? 1 : m < 3.5 ? 2 : m < 7.5 ? 5 : 10);
  const out: number[] = [];
  for (let k = Math.ceil(a / step - 1e-9); k * step <= b + step * 1e-9; k++) out.push(k * step);
  return out;
}
const num = (x: number) => String(Number(x.toPrecision(5))).replace("-", "−");

export function plot(p: Plot): HTMLElement {
  const W = 640, H = 380, L = 54, R = 14, T = 12, B = 30;
  const [x0, x1] = p.x, [y0, y1] = p.y ?? [-1, 1];
  const X = (x: number) => L + ((x - x0) / (x1 - x0)) * (W - L - R);
  const Y = (y: number) => H - B - ((y - y0) / (y1 - y0)) * (H - T - B);
  const clip = `c${Math.random().toString(36).slice(2)}`;
  const svg = s("svg", { viewBox: `0 0 ${W} ${H}`, class: "plot", role: "img", "aria-label": "plot" },
    s("clipPath", { id: clip }, s("rect", { x: L, y: T, width: W - L - R, height: H - T - B })));
  for (const t of ticks(x0, x1, 7)) svg.append(
    s("line", { x1: X(t), x2: X(t), y1: T, y2: H - B, class: Math.abs(t) < 1e-12 ? "axis" : "grid" }),
    s("text", { x: X(t), y: H - B + 18, "text-anchor": "middle" }, num(t)));
  for (const t of ticks(y0, y1, 6)) svg.append(
    s("line", { x1: L, x2: W - R, y1: Y(t), y2: Y(t), class: Math.abs(t) < 1e-12 ? "axis" : "grid" }),
    s("text", { x: L - 7, y: Y(t) + 4, "text-anchor": "end" }, num(t)));
  p.traces.forEach((t, i) => {
    let d = "", pen = false;
    for (let k = 0; k + 1 < t.points.length; k += 2) {
      const x = t.points[k], y = t.points[k + 1];
      if (x == null || y == null) { pen = false; continue; }
      // far outside the window, SVG coordinates lose their meaning
      const v = Math.max(-1e4, Math.min(1e4, Y(y)));
      d += `${pen ? "L" : "M"}${X(x).toFixed(2)} ${v.toFixed(2)}`;
      pen = true;
    }
    svg.append(s("path", { d, class: "curve", style: `stroke: var(--series-${(i % 8) + 1})`, "clip-path": `url(#${clip})` }));
  });
  // the crosshair reads the samples, not a new evaluation
  const line = s("line", { y1: T, y2: H - B, class: "cross", visibility: "hidden" });
  const dots = p.traces.map((_, i) => s("circle", { r: 4, class: "dot", style: `fill: var(--series-${(i % 8) + 1})`, visibility: "hidden" }));
  svg.append(line, ...dots);
  const read = h("div", { class: "readout" });
  const show = (e: PointerEvent) => {
    const r = svg.getBoundingClientRect();
    const x = x0 + ((((e.clientX - r.left) / r.width) * W - L) / (W - L - R)) * (x1 - x0);
    if (x < x0 || x > x1) return hide();
    let text = `${p.xlabel} = ${num(x)}`;
    line.setAttribute("x1", String(X(x))); line.setAttribute("x2", String(X(x))); line.setAttribute("visibility", "visible");
    p.traces.forEach((t, i) => {
      let best: [number, number] | undefined;
      for (let k = 0; k + 1 < t.points.length; k += 2) {
        const a = t.points[k], b = t.points[k + 1];
        if (a != null && b != null && (!best || Math.abs(a - x) < Math.abs(best[0] - x))) best = [a, b];
      }
      const on = best && best[1] >= y0 && best[1] <= y1;
      dots[i]!.setAttribute("visibility", on ? "visible" : "hidden");
      if (!best) return;
      dots[i]!.setAttribute("cx", String(X(best[0]))); dots[i]!.setAttribute("cy", String(Y(best[1])));
      text += `   ${p.traces.length > 1 ? `(${i + 1}) ` : ""}${num(best[1])}`;
    });
    read.textContent = text;
  };
  const hide = () => { line.setAttribute("visibility", "hidden"); dots.forEach((d) => d.setAttribute("visibility", "hidden")); read.textContent = ""; };
  svg.addEventListener("pointermove", show);
  svg.addEventListener("pointerleave", hide);
  const legend = p.traces.length > 1 && h("div", { class: "legend" }, ...p.traces.map((t, i) =>
    h("span", {}, h("i", { style: `background: var(--series-${(i % 8) + 1})` }), `(${i + 1}) `, tex(t.label, false))));
  return h("div", { class: "figure" }, legend, svg, read);
}
