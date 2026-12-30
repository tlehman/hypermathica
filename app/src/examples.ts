import lie from "./examples/lie.md" with { type: "text" };

const f = (s: string) => s.replaceAll("~~~", "```").trim() + "\n";

/** Notebooks to start from. `dev/examples.test.ts` runs every one of them. */
export const examples: { name: string; text: string }[] = [
  { name: "Matrices in SL(2, ℤ)", text: f(`
# Matrices in $\\mathrm{SL}(2, \\mathbb{Z})$

Two matrices with integer entries and determinant 1. The entries are symbols, and the condition on each determinant becomes a hypothesis.

~~~hyper
A := [a b; c d] in SL(2, ℤ)
B := [e f; g h] in SL(2, ℤ)
~~~

~~~hyper
A * B
~~~

The square ■ means that Lean's kernel checked a proof. Click it to see the statement.

~~~hyper
A⁻¹
(A * B).val.det
~~~

The same names work in Lean itself.

~~~hyper
theorem det_mul_AB : (A * B).val.det = 1 := (A * B).2
~~~

~~~hyper
S := [0 -1; 1 0] in SL(2, ℤ)
T := [1 1; 0 1] in SL(2, ℤ)
(S * T)^6 = 1
~~~
`) },
  { name: "Algebra and calculus", text: f(`
# Algebra and calculus

SymLean computes, and proves what it computed.

~~~hyper
factor x^4 - 1
simplify (x^4 - 1) / (x^2 - 1)
solve x^2 = 2 for x
~~~

~~~hyper
integrate x * exp x for x
integrate exp (-x^2) for x in [0, 1]
limit sin x / x for x → 0
sum 1/k^2 for k in [1, ∞]
series sin x for x → 0, 7
dsolve y'' + 3*y' + 2*y = 0 for y x
~~~

~~~hyper
M := [2 1; 1 3]
eigenvalues M
M⁻¹
~~~

~~~hyper
plot sin x, x - x^3/6 for x in [-π, π]
~~~

~~~hyper
plot3d x^2 - y^2 for x in [-1, 1], y in [-1, 1]
~~~
`) },
  { name: "Graphs", text: f(`
# Graphs

Draw on the picture and press “Use this graph”: the line above it is written for you, and Lean gets the new definition.

~~~hyper
graph G := 0-1, 1-2, 2-3, 3-4, 4-0
~~~

~~~hyper
G.edgeFinset.card
G.degree 0
Gᶜ
~~~

~~~hyper
theorem not_two_colourable : ¬ ∃ c : Fin 5 → Bool, ∀ u v, G.Adj u v → c u ≠ c v := by decide +kernel
~~~
`) },
  { name: "A commutative diagram", text: f(`
# A product, solved

Three things have no term yet: the dashed arrow and the two ⟳. \`diagram?\` asks Lean to find them.

~~~hyper
open CategoryTheory Limits
variable {𝒞 : Type*} [Category 𝒞] {X Y Z : 𝒞} [HasBinaryProduct X Y] (u : Z ⟶ X) (v : Z ⟶ Y)
~~~

~~~hyper
diagram? "X × Y is a product"
  obj Z at (0, 1) := Z
  obj P at (1, 1) := X ⨯ Y
  obj X at (1, 0) := X
  obj Y at (1, 2) := Y
  hom Z X swap := u
  hom Z Y := v
  hom Z P dashed
  hom P X := (prod.fst : X ⨯ Y ⟶ X)
  hom P Y swap := (prod.snd : X ⨯ Y ⟶ Y)
  comm at (0.7, 0.6)
  comm at (0.7, 1.4)
~~~

Or draw one of your own.

~~~hyper
diagram "drawn"
~~~
`) },
  { name: "Lie groups and Lie algebras", text: lie },
];
