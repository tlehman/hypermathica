// Bundles the page into dist/, which the app carries.
import { rmSync } from "node:fs";

const root = new URL("..", import.meta.url).pathname;
export const dist = root + "dist";

export async function bundle(minify: boolean) {
  rmSync(dist, { recursive: true, force: true });
  const r = await Bun.build({ entrypoints: [root + "index.html"], outdir: dist, minify, splitting: true, target: "browser" });
  for (const l of r.logs) console.log(l);
  return r;
}

if (import.meta.main) {
  const r = await bundle(true);
  if (!r.success) process.exit(1);
  console.log(`dist: ${r.outputs.length} files, ${(r.outputs.reduce((n, o) => n + o.size, 0) / 1e6).toFixed(1)} MB`);
}
