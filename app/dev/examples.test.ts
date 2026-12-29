// Runs the notebooks the app starts with against the real kernel (HYPERKERNEL, or the one built in ../kernel).
import { expect, test } from "bun:test";
import { examples } from "../src/examples.ts";
import { fromFile } from "../src/file.ts";
import type { Item } from "../src/types.ts";
import { Kernel } from "./kernel.ts";

test("the examples run without an error, and prove what they say", async () => {
  const waiting = new Map<number, (m: any) => void>();
  const items = new Map<number, Item[]>();
  let up!: () => void;
  const ready = new Promise<void>((r) => (up = r));
  const kernel = new Kernel((line) => {
    const m = JSON.parse(line);
    if (m.event?.ready) up();
    else if (m.event) items.set(m.id, [...(items.get(m.id) ?? []), ...m.event.items]);
    else waiting.get(m.id)?.(m);
  });
  await ready;
  for (const [id, e] of examples.entries()) {
    const cells = fromFile(e.text).filter((c) => c.kind === "math").map((c) => c.source);
    await new Promise((ok) => { waiting.set(id, ok); kernel.send(JSON.stringify({ id, method: "run", params: { cells, from: 0 } })); });
    const all = items.get(id) ?? [];
    expect(all.filter((i) => "message" in i && i.message.severity === "error"), e.name).toEqual([]);
    expect(all.length, e.name).toBeGreaterThan(0);
    if (id < 3) expect(JSON.stringify(all), e.name).toContain('"proved"');
  }
  kernel.stop();
}, 90_000);
