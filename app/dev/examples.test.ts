// Runs the notebooks the app starts with against the real kernel (HYPERKERNEL, or the one built in ../kernel).
import { expect, test } from "bun:test";
import { examples } from "../src/examples.ts";
import { fromFile } from "../src/file.ts";
import type { Item } from "../src/types.ts";
import { Kernel } from "./kernel.ts";

/** What the cells of a notebook show, in a kernel of their own. */
function run(text: string): Promise<Item[]> {
  const cells = fromFile(text).filter((c) => c.kind === "math").map((c) => c.source);
  return new Promise((done) => {
    const items: Item[] = [];
    const kernel = new Kernel((line) => {
      const m = JSON.parse(line);
      if (m.event?.ready) kernel.send(JSON.stringify({ id: 1, method: "run", params: { cells, from: 0 } }));
      else if (m.event) items.push(...(m.event.items ?? []));
      else { kernel.stop(); done(items); }
    });
  });
}

const proves = ["Matrices in SL(2, ℤ)", "Algebra and calculus", "Graphs", "Lie groups and Lie algebras"];

test("the examples run without an error, and prove what they say", async () => {
  await Promise.all(examples.map(async (e) => {
    const all = await run(e.text);
    expect(all.filter((i) => "message" in i && i.message.severity === "error"), e.name).toEqual([]);
    expect(all.length, e.name).toBeGreaterThan(0);
    const shown = JSON.stringify(all);
    if (proves.includes(e.name)) expect(shown, e.name).toContain('"proved"');
    // the exercises are the only holes, and the weights of the ladder are right
    if (e.name.startsWith("Lie")) {
      expect(all.filter((i) => "message" in i && i.message.severity === "warning").length).toBe(3);
      expect(shown).toContain("\\\\left[-3, -1, 1, 3\\\\right]");
    }
  }));
}, 300_000);   // half a minute on a fast computer
