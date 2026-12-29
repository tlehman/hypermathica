# Hypermathica

Like Mathematica but for Lean with AI. <https://tobilehman.com/hypermathica>

A notebook that computes, draws and proves. Lean 4, all of Mathlib and
[SymLean](https://github.com/lean-dojo/SymLean) are inside the app. A ■ beside an answer means that
Lean's kernel checked a proof of it.

```
A := [a b; c d] in SL(2, ℤ)
B := [e f; g h] in SL(2, ℤ)
A * B                                    -- the product, proved
integrate x * exp x for x                -- SymLean
graph G := 0-1, 1-2, 2-0                 -- a drawing, and a SimpleGraph
diagram? "…"                             -- a commutative diagram; Lean finds the missing arrows
```

* [Installation](https://tobilehman.com/hypermathica/#install)
* [Architecture](https://tobilehman.com/hypermathica/docs/)

## Working on it

You need [elan](https://github.com/leanprover/elan), [bun](https://bun.sh) and, for the app, Rust.

```sh
cd kernel && lake exe cache get && lake build     # the first build compiles all of Mathlib to machine code
cd ../app && bun install
LEAN_PATH=$(cd ../kernel && lake env printenv LEAN_PATH) bun run dev    # http://127.0.0.1:1420
```

Tests: `lake test` in `kernel`, `bun test` in `app` (with the same `LEAN_PATH`).

`bun dev/run.ts notebook.md` runs a notebook in the terminal. `app/dev/bundle.ts` makes the app for the
system you are on. `mobile/` has the ports of Lean to iOS and Android.

## About the name

_Acta Hypermathica_ is a journal that does not exist. Herbert Wilf invented it for a guest lecture in Donald Knuth's 1987 Stanford course on mathematical writing. His handout, "From Acta Hypermathica., is by one B. Nimble, and it is a satire of how mathematics is written when nobody is meant to understand it. You can read it in §28 of Mathematical Writing by Knuth, Larrabee and Roberts, on page 61 of the report.

## License

Apache License 2.0
