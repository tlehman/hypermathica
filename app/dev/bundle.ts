// bun dev/bundle.ts KERNEL_DIR: makes the app for this computer, with the kernel in it.
// KERNEL_DIR holds `hyperkernel`, and `hypermathica.world` (made by this very program with
// --build-world) or `lib` (made by ../mobile/pack-oleans.sh).
import { $ } from "bun";
import { existsSync } from "node:fs";
import { resolve } from "node:path";

const kernel = resolve(process.argv[2] ?? "");
if (!existsSync(`${kernel}/hyperkernel`) || !(existsSync(`${kernel}/hypermathica.world`) || existsSync(`${kernel}/lib`))) {
  console.error("usage: bun dev/bundle.ts KERNEL_DIR"); process.exit(2);
}
process.chdir(new URL("..", import.meta.url).pathname);
const target = "src-tauri/target/release";
if (process.platform === "darwin") {
  await $`bunx --bun tauri build --bundles app`;
  const app = `${target}/bundle/macos/Hypermathica.app`;
  const to = `${app}/Contents/Resources/kernel`;
  await $`rm -rf ${to}`;
  // a clone: gigabytes, but no copying
  await $`cp -cR ${kernel} ${to}`;
  // the kernel keeps its own signature: the world belongs to this exact program
  await $`codesign --force --sign - ${app}`;
  await $`codesign --verify --strict ${app}`;
  console.log(resolve(app));
} else {
  await $`bunx --bun tauri build --no-bundle`;
  const out = "dist-linux/hypermathica";
  await $`rm -rf ${out} && mkdir -p ${out}`;
  await $`cp ${target}/hypermathica ${out}/ && cp -R ${kernel} ${out}/kernel && cp src-tauri/icons/128x128.png ${out}/icon.png`;
  console.log(resolve(out));
}
