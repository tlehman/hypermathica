import type { EditorView } from "@codemirror/view";
import type { Kernel } from "./kernel.ts";
import type { CellResult } from "./types.ts";
import type { CellText } from "./file.ts";
import { replaceCommand } from "./file.ts";
import { editor, finish } from "./editor.ts";
import { plainPowers } from "./symbols.ts";
import type { GraphHistory } from "./graph.ts";
import { h } from "./dom.ts";
import { markdown } from "./tex.ts";
import { item, question } from "./views.ts";
import { plain } from "./plain.ts";

interface Cell extends CellText {
  id: number; box: HTMLElement; out: HTMLElement; label: HTMLElement; view?: EditorView;
  graphs: Map<string, GraphHistory>; result?: CellResult; state: "new" | "running" | "done" | "stale";
}

/** The notebook on the page. Its cells mean what they say from top to bottom: to run a cell is to
 * run the notebook down to it, and the kernel skips what has not changed. */
export class Notebook {
  cells: Cell[] = [];
  private next = 1;
  current?: Cell;
  readonly root = h("main", { class: "notebook" });
  onChange: () => void = () => {};
  onAsk: (q: string) => void = () => {};
  onBusy: (busy: boolean) => void = () => {};
  private running = 0;
  private kernel: Kernel;
  constructor(kernel: Kernel) { this.kernel = kernel; }

  texts(): CellText[] { return this.cells.map(({ kind, source }) => ({ kind, source })); }
  private math() { return this.cells.filter((c) => c.kind === "math"); }
  /** the Lean cells down to the current one */
  upTo(c = this.current): string[] {
    const i = c ? this.cells.indexOf(c) : this.cells.length - 1;
    return this.cells.slice(0, i + 1).filter((x) => x.kind === "math").map((x) => x.source);
  }

  load(cells: CellText[]) {
    for (const c of this.cells) c.view?.destroy();
    this.cells = []; this.choose(undefined); this.root.replaceChildren();
    for (const c of cells.length ? cells : [{ kind: "math", source: "" } as CellText]) this.insert(c, this.cells.length, false);
    if (matchMedia("(hover: none)").matches) this.choose(this.cells[0]); else this.focus(this.cells[0]!);
  }

  insert(c: CellText, at: number, focus = true): Cell {
    const label = h("button", { class: "label", title: "Run this cell (Shift+Enter)" });
    const out = h("div", { class: "out" });
    const cell: Cell = { ...c, source: c.kind === "math" ? plainPowers(c.source) : c.source, id: this.next++, graphs: new Map(), out, label, state: "new", box: h("section", { class: `cell ${c.kind}` }) };
    const input = h("div", { class: "in" });
    // a button that took the focus would move the page under the finger, and the click would be lost
    const more = h("div", { class: "between", onmousedown: (e: Event) => e.preventDefault() },
      h("button", { onclick: () => this.insert({ kind: "math", source: "" }, this.cells.indexOf(cell) + 1) }, "+ cell"),
      h("button", { onclick: () => this.insert({ kind: "text", source: "" }, this.cells.indexOf(cell) + 1) }, "+ text"),
      h("button", { onclick: () => this.remove(cell) }, "delete"));
    cell.box.append(label, h("div", { class: "body" }, input, out), more);
    cell.box.addEventListener("focusin", () => this.choose(cell));
    if (c.kind === "math") {
      label.addEventListener("click", () => void this.run(cell));
      cell.view = editor(input, cell.source, {
        change: (s) => {
          cell.source = s;
          // everything below may mean something else now
          for (const x of this.cells.slice(this.cells.indexOf(cell))) if (x.state === "done") this.mark(x, "stale");
          this.onChange();
        },
        run: (advance) => { void this.run(cell, true); if (advance) this.move(cell, 1, true); },
        leave: (way) => this.move(cell, way),
        remove: () => this.remove(cell),
        complete: (p) => this.kernel.complete(this.upTo(cell).slice(0, -1), p),
      });
    } else this.prose(cell, input, focus);
    this.cells.splice(at, 0, cell);
    const after = this.cells[at + 1];
    if (after) this.root.insertBefore(cell.box, after.box); else this.root.append(cell.box);
    this.number();
    if (focus) this.focus(cell);
    this.onChange();
    return cell;
  }

  private prose(cell: Cell, input: HTMLElement, open: boolean) {
    const area = h("textarea", { rows: 2, "aria-label": "text", placeholder: "Markdown, with formulas in $...$" });
    area.value = cell.source;
    const fit = () => { area.style.height = "0"; area.style.height = `${area.scrollHeight}px`; };
    const close = () => { if (!cell.source.trim()) return; input.hidden = true; cell.out.replaceChildren(markdown(cell.source)); };
    const edit = () => { input.hidden = false; cell.out.replaceChildren(); requestAnimationFrame(fit); area.focus(); };
    area.addEventListener("input", () => { cell.source = area.value; fit(); this.onChange(); });
    area.addEventListener("blur", close);
    area.addEventListener("keydown", (e) => { if (e.key === "Escape" || (e.key === "Enter" && e.shiftKey)) { e.preventDefault(); area.blur(); } });
    cell.out.addEventListener("click", (e) => { if (!(e.target as Element).closest("a")) edit(); });
    input.append(area);
    if (!open) close();
  }

  remove(cell: Cell) {
    const i = this.cells.indexOf(cell);
    if (i < 0) return;
    for (const x of this.cells.slice(i + 1)) if (x.state === "done" && cell.kind === "math") this.mark(x, "stale");
    cell.view?.destroy(); cell.box.remove(); this.cells.splice(i, 1);
    if (!this.cells.length) this.insert({ kind: "math", source: "" }, 0);
    else this.focus(this.cells[Math.max(0, i - 1)]!);
    this.number(); this.onChange();
  }
  private choose(c?: Cell) { this.current?.box.classList.remove("current"); this.current = c; c?.box.classList.add("current"); }
  focus(c: Cell) { this.choose(c); if (c.view) c.view.focus(); else c.box.querySelector("textarea")?.focus(); }
  private move(cell: Cell, way: -1 | 1, make = false) {
    const i = this.cells.indexOf(cell) + way;
    if (this.cells[i]) this.focus(this.cells[i]); else if (make) this.insert({ kind: "math", source: "" }, this.cells.length);
  }
  private number() {
    this.math().forEach((c, i) => { c.label.textContent = c.state === "running" ? "In[*]" : `In[${i + 1}]`; });
  }
  private mark(c: Cell, state: Cell["state"]) { c.state = state; c.box.dataset.state = state; this.number(); }

  private render(c: Cell, r: CellResult, asked: boolean) {
    c.result = r;
    const page = {
      graphs: c.graphs,
      write: (source: string, kind: "diagram" | "graph") => {
        const next = replaceCommand(c.source, source, kind);
        c.view!.dispatch({ changes: { from: 0, to: c.view!.state.doc.length, insert: next } });
        void this.run(c);
      },
      changes: (source: string, kind: "diagram" | "graph") => {
        // a solution that found nothing is the question again
        const words = (s: string) => s.replace(/^(\s*diagram)\?/gm, "$1").replace(/\s+/g, " ").trim();
        return words(replaceCommand(c.source, source, kind)) !== words(c.source);
      },
      ask: (q: string) => this.onAsk(q),
    };
    c.out.replaceChildren(...r.items.map((i) => item(i, page)));
    c.out.title = `${r.ms} ms`;
    const q = question(r.items);
    // a question is sent when a person runs its cell, and never because a file was opened
    if (q && asked) this.onAsk(q);
  }

  async run(cell: Cell, asked = false) {
    if (cell.kind !== "math") return;
    if (this.current?.view) finish(this.current.view);
    const list = this.cells.slice(0, this.cells.indexOf(cell) + 1).filter((c) => c.kind === "math");
    const sources = list.map((c) => c.source);
    this.mark(cell, "running");
    this.onBusy(++this.running > 0);
    try {
      const { interrupted } = await this.kernel.run(sources, list.length - 1, (i, r) => {
        const c = list[i]!;
        // the cell may have been edited while it ran
        const same = c.source === sources[i];
        this.render(c, r, asked && c === cell);
        this.mark(c, same ? "done" : "stale");
      });
      if (interrupted && cell.state === "running") this.mark(cell, "stale");
    } catch (e) {
      cell.out.replaceChildren(h("div", { class: "message error" }, h("pre", {}, String(e instanceof Error ? e.message : e))));
      this.mark(cell, "stale");
    } finally { this.onBusy(--this.running > 0); }
  }
  async runAll() {
    const last = this.math().at(-1);
    if (!last) return;
    const list = this.math(), sources = list.map((c) => c.source);
    list.forEach((c) => this.mark(c, "running"));
    this.onBusy(++this.running > 0);
    try { await this.kernel.run(sources, 0, (i, r) => { this.render(list[i]!, r, false); this.mark(list[i]!, list[i]!.source === sources[i] ? "done" : "stale"); }); }
    finally { for (const c of list) if (c.state === "running") this.mark(c, "stale"); this.onBusy(--this.running > 0); }
  }

  /** The notebook with its results, for the AI. */
  read(): string {
    let n = 0;
    return this.cells.map((c) => {
      const here = c === this.current ? " (current)" : "";
      if (c.kind === "text") return `Text${here}:\n${c.source}`;
      const out = c.result ? c.result.items.map(plain).join("\n").slice(0, 6000) : "(not run)";
      return `In[${++n}]${here}:\n${c.source}\nOut[${n}]${c.state === "stale" ? " (out of date)" : ""}:\n${out}`;
    }).join("\n\n");
  }
}
