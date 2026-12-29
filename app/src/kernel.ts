import type { CellResult } from "./types.ts";

interface Reply { id?: number; event?: any; result?: any; error?: string }

/** How lines get to the kernel and back. */
interface Transport { send(line: string): Promise<void>; listen(on: (line: string) => void): Promise<void> }

const inApp = "__TAURI_INTERNALS__" in window;

async function transport(): Promise<Transport> {
  if (inApp) {
    const { invoke, Channel } = await import("@tauri-apps/api/core");
    return {
      send: (line) => invoke("kernel_send", { line }),
      listen: async (on) => {
        const channel = new Channel<string>();
        channel.onmessage = on;
        await invoke("kernel_listen", { channel });
      },
    };
  }
  return {
    send: async (line) => { await fetch("/kernel", { method: "POST", body: line }); },
    listen: (on) => new Promise((ok) => {
      const source = new EventSource("/kernel");
      source.onmessage = (e) => on(e.data);
      source.onopen = () => ok();
    }),
  };
}

/** The Lean kernel, as the page sees it. */
export class Kernel {
  private next = 1;
  private waiting = new Map<number, { ok: (r: any) => void; no: (e: Error) => void; event?: (e: any) => void }>();
  private t: Promise<Transport>;
  private up!: () => void;
  /** Mathlib is loaded. */
  readonly ready: Promise<void> = new Promise((r) => (this.up = r));
  onProgress: (what: string) => void = () => {};
  onStop: (why: string) => void = () => {};
  startup = "";

  constructor() {
    this.t = transport().then(async (t) => { await t.listen((l) => this.line(l)); return t; });
  }

  private line(line: string) {
    let m: Reply;
    try { m = JSON.parse(line); } catch { return; }
    if (m.id === undefined || m.id === null) {
      if (m.event?.ready) { this.startup = `${m.event.ms} ms`; this.up(); }
      if (m.event?.progress) this.onProgress(m.event.progress);
      if (m.event?.stopped) {
        for (const w of this.waiting.values()) w.no(new Error(m.event.stopped));
        this.waiting.clear();
        this.onStop(m.event.stopped);
      }
      return;
    }
    const w = this.waiting.get(m.id);
    if (!w) return;
    if (m.event !== undefined) { w.event?.(m.event); return; }
    this.waiting.delete(m.id);
    if (m.error !== undefined) w.no(new Error(m.error)); else w.ok(m.result);
  }

  async call<T>(method: string, params: unknown = {}, event?: (e: any) => void): Promise<T> {
    const t = await this.t;
    const id = this.next++;
    return new Promise<T>((ok, no) => {
      this.waiting.set(id, { ok, no, event });
      t.send(JSON.stringify({ id, method, params })).catch((e) => { this.waiting.delete(id); no(new Error(String(e))); });
    });
  }

  /** Runs `cells`; `see` gets the result of each from `from` on, and of any before it that had to run. */
  run(cells: string[], from: number, see: (cell: number, r: CellResult, fresh: boolean) => void) {
    return this.call<{ interrupted: boolean }>("run", { cells, from }, (e) => see(e.cell, { items: e.items, ms: e.ms }, e.fresh));
  }
  tool(cells: string[], name: string, input: unknown) {
    return this.call<{ text: string; isError: boolean }>("tool", { cells, name, input });
  }
  complete(cells: string[], prefix: string) { return this.call<string[]>("complete", { cells, prefix }); }
  describe(cells: string[], name: string) { return this.call<{ text: string }>("describe", { cells, name }); }
  agent() { return this.call<{ system: string; tools: any[] }>("agent"); }
  interrupt() { return this.call<null>("interrupt"); }
}

export { inApp };
