import { expect, test } from "bun:test";
import { crossings, embed, faults, layout } from "./graph.ts";

type E = [number, number][];
const cube: E = [[0,1],[1,2],[2,3],[3,0],[4,5],[5,6],[6,7],[7,4],[0,4],[1,5],[2,6],[3,7]];
const k4: E = [[0,1],[0,2],[0,3],[1,2],[1,3],[2,3]];
const tree: E = [[0,1],[0,2],[1,3],[1,4],[2,5],[2,6]];

test("crossings are counted", () => {
  const square: [number, number][] = [[0,0],[1,0],[1,1],[0,1]];
  expect(crossings(square, [[0,2],[1,3]])).toBe(1);
  expect(crossings(square, [[0,1],[1,2],[2,3],[3,0],[0,2]])).toBe(0);
});
test("a graph that can be drawn without crossings is", () => {
  for (const [n, e] of [[8, cube], [4, k4], [7, tree]] as [number, E][]) for (const turn of [0, 1, 2]) expect(faults(embed(n, e, turn), e)).toBe(0);
});
test("asking again gives another drawing, and the same question the same one", () => {
  expect(embed(8, cube, 0)).toEqual(embed(8, cube, 0));
  expect(embed(8, cube, 1)).not.toEqual(embed(8, cube, 0));
});
test("no edges, one vertex, and parts that are not joined", () => {
  expect(embed(1, [])).toHaveLength(1);
  for (const p of [embed(6, [[0,1],[2,3]]), layout(6, [[0,1],[2,3]])]) for (const [x, y] of p) expect(Math.hypot(x, y)).toBeLessThan(4);
});
test("a large graph is drawn in a moment", () => {
  const e: E = Array.from({ length: 200 }, (_, i) => [i, (i * 7 + 1) % 200] as [number, number]).filter(([a, b]) => a !== b);
  const t = performance.now(); embed(200, e); expect(performance.now() - t).toBeLessThan(1500);
});
