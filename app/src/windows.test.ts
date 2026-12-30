import { expect, test } from "bun:test";
(globalThis as any).window ??= {};
const { close, keyOf, lastClosed, restore } = await import("./windows.ts");

const store = (o: Record<string, string>) => {
  const m = new Map(Object.entries(o));
  return { m, get length() { return m.size; }, key: (i: number) => [...m.keys()][i] ?? null, getItem: (k: string) => m.get(k) ?? null, setItem: (k: string, v: string) => void m.set(k, v), removeItem: (k: string) => void m.delete(k) };
};

test("all windows are back at the next start", () => {
  const s = store({ dark: "1", notebook: "a", "notebook:book-2": "c", "notebook:book-1": "b" });
  expect(restore(s)).toEqual(["book-1", "book-2"]);
  expect(s.getItem("notebook")).toBe("a");
});
test("when the first window was closed, another takes its place", () => {
  const s = store({ notebook: "a" });
  s.setItem(keyOf("book-1"), "b");
  close(s, "main", "a", 1);
  close(s, "book-1", "b, edited", 0);
  expect(restore(s)).toEqual([]);
  expect(s.getItem("notebook")).toBe("b, edited");
  expect(lastClosed(s)).toBe("a");
});
test("an empty window leaves nothing, and keeps what was closed before it", () => {
  const s = store({ closed: "x", "notebook:book-1": "" });
  close(s, "book-1", "\n", 1);
  expect([...s.m]).toEqual([["closed", "x"]]);
});
test("a first start has no windows to bring back", () => {
  const s = store({});
  expect(restore(s)).toEqual([]);
  expect(s.getItem("notebook")).toBeNull();
});
