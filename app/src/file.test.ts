import { expect, test } from "bun:test";
import { fromFile, replaceCommand, toFile } from "./file.ts";

test("a notebook comes back from its file", () => {
  const cells = [
    { kind: "text", source: "# Title\n\nwith $x$ and\n\n```js\ncode\n```" },
    { kind: "math", source: "A := [a b; c d]\n\nA * A" },
    { kind: "math", source: "-- a fence ``` inside\n#eval 1" },
    { kind: "math", source: "" },
  ] as const;
  expect(fromFile(toFile([...cells]))).toEqual([...cells]);
});
test("a fence without an end is prose", () => {
  expect(fromFile("```hyper\n1 + 1")).toEqual([{ kind: "text", source: "```hyper\n1 + 1" }]);
});
test("a drawing replaces its own command", () => {
  const cell = "open Limits\ngraph G := 0-1\n  at (0, 0)\ngraph H := 1-2\nG.degree 0";
  expect(replaceCommand(cell, "graph H := 3-4", "graph")).toBe("open Limits\ngraph G := 0-1\n  at (0, 0)\ngraph H := 3-4\nG.degree 0");
  expect(replaceCommand('diagram? "a"\n  obj X := X', 'diagram "b"', "diagram")).toBe('diagram "b"');
});
