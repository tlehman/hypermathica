// bun dev/run.ts NOTEBOOK.md [method params]...: runs a notebook without the page, and prints what it shows.
import { fromFile } from "../src/file.ts";
import { plain } from "../src/plain.ts";
import type { Item, View } from "../src/types.ts";
import { Kernel } from "./kernel.ts";

const [file, ...more] = process.argv.slice(2);
const cells = fromFile(await Bun.file(file!).text()).filter((c) => c.kind === "math").map((c) => c.source);
const start = performance.now();
const waiting = new Map<number, (m: any) => void>();
let up!: () => void;
const ready = new Promise<void>((r) => (up = r));
const full = (i: Item) => "view" in i && "answer" in i.view.view ? `${plain({ view: { view: i.view.view.answer.input as View } })}  ==>  ${plain(i)}` : plain(i);
let failed = false;
const kernel = new Kernel((line) => {
  const m = JSON.parse(line);
  if (m.event?.ready) { console.log(`ready: ${m.event.ms} ms, world: ${m.event.world}, ${Math.round(performance.now() - start)} ms with the process`); up(); }
  else if (m.event) {
    console.log(`[${m.event.cell}] ${m.event.ms} ms`);
    for (const i of m.event.items as Item[]) { failed ||= "message" in i && i.message.severity === "error"; console.log("    " + full(i).replaceAll("\n", "\n    ").slice(0, 1200)); }
  } else waiting.get(m.id)?.(m);
});
const limit = setTimeout(() => { console.error("no answer in 100 s"); kernel.stop(); process.exit(2); }, 100_000);
await Promise.race([ready, kernel.closed.then(() => process.exit(3))]);
const calls: [string, object][] = [["run", { from: 0 }]];
for (let i = 0; i < more.length; i += 2) calls.push([more[i]!, JSON.parse(more[i + 1]!)]);
for (const [i, [method, params]] of calls.entries()) {
  const t = performance.now();
  const m = await new Promise<any>((ok) => { waiting.set(i, ok); kernel.send(JSON.stringify({ id: i, method, params: { cells, ...params } })); });
  console.log(method, `${Math.round(performance.now() - t)} ms`, JSON.stringify(m.result ?? m.error).slice(0, 1200));
}
clearTimeout(limit);
kernel.stop();
process.exit(failed ? 1 : 0);
