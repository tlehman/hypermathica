import type { Solid } from "./types.ts";
import { h } from "./dom.ts";

/** Pictures in space, with three.js, which is loaded when the first one is shown. */
export function scene(solids: Solid[]): HTMLElement {
  const box = h("div", { class: "figure space" }, h("div", { class: "readout" }, "loading"));
  void draw(box, solids).catch((e) => { box.textContent = `This picture cannot be drawn: ${e.message}`; });
  return box;
}

async function draw(box: HTMLElement, solids: Solid[]) {
  const THREE = await import("three");
  const { OrbitControls } = await import("three/examples/jsm/controls/OrbitControls.js");
  const pts: [number, number, number][] = [];
  for (const s of solids) {
    if ("surface" in s) { const { x, y, z } = s.surface; for (const v of z) if (v != null) pts.push([x[0], y[0], v], [x[1], y[1], v]); }
    else if ("mesh" in s) pts.push(...s.mesh.vertices);
    else pts.push(...("curve" in s ? s.curve.points : s.points.points));
  }
  // everything into the cube [-1, 1]³; z is up
  const lo = [0, 1, 2].map((i) => pts.reduce((m, p) => Math.min(m, p[i]!), Infinity));
  const hi = [0, 1, 2].map((i) => pts.reduce((m, p) => Math.max(m, p[i]!), -Infinity));
  const flat = solids.some((s) => "surface" in s);
  const all = Math.max(...[0, 1, 2].map((i) => hi[i]! - lo[i]!), 1e-9);
  const size = [0, 1, 2].map((i) => flat ? Math.max(hi[i]! - lo[i]!, 1e-9) : all);
  const f = (p: number[]) => new THREE.Vector3(...([0, 1, 2].map((i) => ((p[i]! - (lo[i]! + hi[i]!) / 2) / size[i]!) * (flat && i === 2 ? 1.3 : 2)) as [number, number, number]));

  const world = new THREE.Scene();
  const group = new THREE.Group();
  const css = (n: string) => getComputedStyle(box).getPropertyValue(n).trim();
  // one hue, light to dark with the height
  const low = new THREE.Color("#cce3fd"), mid = new THREE.Color("#338ced"), high = new THREE.Color("#0e3d7e");
  const shade = (t: number) => t < 0.5 ? low.clone().lerp(mid, t * 2) : mid.clone().lerp(high, t * 2 - 1);
  for (const s of solids) {
    if ("surface" in s) {
      const { x, y, nx, ny, z } = s.surface;
      const pos: number[] = [], col: number[] = [], idx: number[] = [];
      for (let j = 0; j < ny; j++) for (let i = 0; i < nx; i++) {
        const v = z[j * nx + i] ?? lo[2]!;
        pos.push(...f([x[0] + ((x[1] - x[0]) * i) / (nx - 1), y[0] + ((y[1] - y[0]) * j) / (ny - 1), v]).toArray());
        col.push(...shade((v - lo[2]!) / size[2]!).toArray());
      }
      const has = (k: number) => z[k] != null;
      for (let j = 0; j + 1 < ny; j++) for (let i = 0; i + 1 < nx; i++) {
        const a = j * nx + i, b = a + 1, c = a + nx, d = c + 1;
        if (has(a) && has(b) && has(c) && has(d)) idx.push(a, b, d, a, d, c);
      }
      const g = new THREE.BufferGeometry();
      g.setAttribute("position", new THREE.Float32BufferAttribute(pos, 3));
      g.setAttribute("color", new THREE.Float32BufferAttribute(col, 3));
      g.setIndex(idx); g.computeVertexNormals();
      group.add(new THREE.Mesh(g, new THREE.MeshStandardMaterial({ vertexColors: true, side: THREE.DoubleSide, roughness: 0.65 })));
    } else if ("mesh" in s) {
      const g = new THREE.BufferGeometry().setFromPoints(s.mesh.vertices.map(f));
      g.setIndex(s.mesh.faces.flat()); g.computeVertexNormals();
      group.add(new THREE.Mesh(g, new THREE.MeshStandardMaterial({ color: css("--series-1"), side: THREE.DoubleSide, roughness: 0.65 })));
    } else if ("curve" in s) {
      group.add(new THREE.Line(new THREE.BufferGeometry().setFromPoints(s.curve.points.map(f)), new THREE.LineBasicMaterial({ color: css("--series-1") })));
    } else {
      group.add(new THREE.Points(new THREE.BufferGeometry().setFromPoints(s.points.points.map(f)), new THREE.PointsMaterial({ color: css("--series-1"), size: 0.05 })));
    }
  }
  const h3 = flat ? 1.3 : 2;
  group.add(new THREE.LineSegments(new THREE.EdgesGeometry(new THREE.BoxGeometry(2, 2, h3)), new THREE.LineBasicMaterial({ color: 0x888888, transparent: true, opacity: 0.5 })));
  group.rotation.x = -Math.PI / 2;
  world.add(group, new THREE.HemisphereLight(0xffffff, 0x999999, 2.2));
  const sun = new THREE.DirectionalLight(0xffffff, 1.6);
  sun.position.set(2, 4, 3); world.add(sun);
  const camera = new THREE.PerspectiveCamera(35, 1.6, 0.1, 50);
  camera.position.set(2.7, 2.3, 3.6);
  const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
  renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
  const n = (v: number) => Number(v.toPrecision(3));
  box.replaceChildren(renderer.domElement, h("div", { class: "readout" }, `x ∈ [${n(lo[0]!)}, ${n(hi[0]!)}]   y ∈ [${n(lo[1]!)}, ${n(hi[1]!)}]   z ∈ [${n(lo[2]!)}, ${n(hi[2]!)}]`));
  const controls = new OrbitControls(camera, renderer.domElement);
  // drawn when something changes, so that an idle page costs nothing
  const render = () => renderer.render(world, camera);
  controls.addEventListener("change", render);
  const fit = () => {
    const w = box.clientWidth; if (!w) return;
    renderer.setSize(w, w / 1.6); camera.updateProjectionMatrix(); render();
  };
  const watch = new ResizeObserver(() => {
    if (!box.isConnected) { watch.disconnect(); controls.dispose(); renderer.dispose(); renderer.forceContextLoss(); return; }
    fit();
  });
  watch.observe(box);
}
