import { expect, test } from "bun:test";
import { abbreviation, plainKeys, plainPowers, shown, symbols } from "./symbols.ts";

/** a cell as the page shows it; `{}` is around what has no raised or lowered character */
const see = (s: string) => { let out = "", i = 0; for (const x of shown(s)) { out += s.slice(i, x.from) + (x.kind === "sign" ? x.text : `{${x.text}}`); i = x.to; } return out + s.slice(i); };

test("powers, indices and arrows are shown as in print", () => {
  for (const [text, want] of [
    ["x^2 + y^3 = z^n", "x² + y³ = zⁿ"], ["x ^ 10", "x¹⁰"], ["(a+b)^(n+1)", "(a+b)ⁿ⁺¹"], ["2^-1", "2⁻¹"], ["x^(-2)", "x⁻²"], ["x^23", "x²³"],
    ["x_1 + a_n", "x₁ + aₙ"], ["x_1^2", "x₁²"], ["ε_0", "ε₀"], ["e^x*y", "eˣ*y".replace("ˣ", "{x}")], ["x^(a*b)", "x{a*b}"], ["2^0.5", "2{0.5}"],
    ["ℕ -> ℕ", "ℕ → ℕ"], ["a <= b", "a ≤ b"], ["fun x => x^2", "fun x ⇒ x²"],
  ] as const) expect(see(text)).toBe(want);
});
test("names, comments, strings and other operators stay as they are", () => {
  for (const s of ["det_mul_AB", "add_2", "C^n⟮I⟯", "a ^^^ b", "x <;> y", "a >>= f", "-- x^2", "/- x^2 -/", '"x^2"', "a <-- b", "x != y", "x^"]) expect(see(s)).toBe(s);
});
test("raised characters become powers, except where Lean means something else", () => {
  for (const [text, want] of [["x² + yⁿ", "x^2 + y^n"], ["x¹⁰", "x^10"], ["x⁻²", "x^(-2)"], ["2ⁿ⁺¹", "2^(n+1)"], ["(a + b)²", "(a + b)^2"], ["x^2³", "x^23"], ["x^n⁺¹", "x^(n+1)"]] as const) expect(plainPowers(text)).toBe(want);
  for (const s of ["A⁻¹", "Aᵀ", "Rˣ", "M⁰", "x⁺", "ℓ²(ι, ℂ)", "L²(μ)", "sᶜ", "Cᵒᵖ", "-- x²", '"x²"', "x₂", "𝕜⁺¹"]) expect(plainPowers(s)).toBe(s);
});
test("every name in Lean's table can be typed", () => {
  for (const [name, sym] of Object.entries(symbols)) expect(abbreviation(`x \\${name}`, true)).toEqual({ from: 2, insert: sym.replace("$CURSOR", ""), cursor: sym.includes("$CURSOR") ? sym.indexOf("$CURSOR") : sym.length });
  expect(abbreviation("\\al", false)).toBeUndefined();
});
test("the quotes and dashes of a phone's keyboard", () => { expect(plainKeys("“a” — it’s…")).toBe('"a" -- it\'s...'); });
