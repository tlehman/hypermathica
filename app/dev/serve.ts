// The page in a browser, for development, with the kernel behind /kernel: lines are posted to it,
// and what it says comes back as server-sent events. The app does the same through Tauri.
import { bundle, dist } from "./build.ts";
import { Kernel } from "./kernel.ts";

const pages = new Set<ReadableStreamDefaultController<string>>();
let ready: string | undefined;
const kernel = new Kernel((line) => {
  if (line.includes('"ready"')) ready = line;
  for (const p of pages) p.enqueue(`data: ${line}\n\n`);
});

const server = Bun.serve({
  hostname: "127.0.0.1", port: 1420, idleTimeout: 0,
  routes: {
    "/": async () => { await bundle(false); return new Response(Bun.file(dist + "/index.html")); },
    "/kernel": async (req) => {
      // only this page: a site elsewhere must not run Lean here
      const origin = req.headers.get("origin");
      if (origin && new URL(origin).host !== req.headers.get("host")) return new Response(null, { status: 403 });
      if (req.method === "POST") { kernel.send(await req.text()); return new Response(); }
      let me: ReadableStreamDefaultController<string>;
      return new Response(new ReadableStream<string>({
        start(c) { me = c; pages.add(c); c.enqueue(ready ? `data: ${ready}\n\n` : ": waiting\n\n"); },
        cancel() { pages.delete(me); },
      }), { headers: { "content-type": "text/event-stream", "cache-control": "no-store" } });
    },
  },
  fetch(req) {
    // the parts of the bundle, and nothing above them
    const name = new URL(req.url).pathname.slice(1);
    return /^[\w.-]+$/.test(name) ? new Response(Bun.file(`${dist}/${name}`)) : new Response(null, { status: 404 });
  },
});
console.log(`http://${server.hostname}:${server.port}`);
