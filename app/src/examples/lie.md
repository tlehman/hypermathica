# Lie groups and Lie algebras

A **Lie group** is a group that is also a smooth space, such as the rotations of a circle. Its **Lie algebra** is the flat space of directions in which you can leave the identity. The flat thing knows almost everything about the curved one.

This notebook follows *Lie Groups and Lie Algebras: A Pocket Primer*, section by section. Change the numbers and run the cells again. In some exercises the theorem has `sorry` in the place of its proof: put yours there, and Lean checks it. Solutions are at the end.

```hyper
symbols θ φ t : ℝ
symbols a b c p q r : ℝ
abbrev M2 := Matrix (Fin 2) (Fin 2) ℝ
abbrev M3 := Matrix (Fin 3) (Fin 3) ℝ
```

## 1. A group shaped like a circle

$\mathrm{SO}(2)$ is the group of rotations of the plane. Multiplying two of them adds the angles.

```hyper
R := fun x : ℝ => ([(cos x) -(sin x); (sin x) (cos x)] : M2)
R θ * R φ
(R θ).det = 1
```

**Try it.** What is `R θ * R (-θ)`? What does `(R θ)ᵀ * R θ` say about lengths?

## 2. The exponential map

$e^{X} = I + X + \frac{X^2}{2!} + \cdots$ is where you are after moving away from $I$ for one unit of time with constant velocity $X$. For $J$ below, $J^2 = -I$, so the even powers give the series of $\cos$ and the odd ones the series of $\sin$: $e^{\theta J} = R(\theta)$.

```hyper
J := ([0 -1; 1 0] : M2)
J^2
cos θ • 1 + sin θ • J - R θ
```

```hyper
series cos x for x → 0, 7
series sin x for x → 0, 7
```

$e^{X} e^{Y} = e^{X+Y}$ needs $XY = YX$. Mathlib knows this rule.

```hyper
#check @Matrix.exp_add_of_commute
```

## 3. The Lie algebra of a group

Differentiate the equation of the group at $I$. From $A^{\mathsf T} A = I$ comes $X^{\mathsf T} + X = 0$; from $\det A = 1$ comes $\operatorname{tr} X = 0$. Curved conditions become linear ones.

The Heisenberg group is the upper triangular $3 \times 3$ matrices with ones on the diagonal. Its algebra is the matrices $N$ below. Their series stops, because $N^3 = 0$.

```hyper
N := ([0 a b; 0 0 c; 0 0 0] : M3)
N^3
1 + t • N + (t^2/2) • N^2
```

**Try it.** Put a number in a corner of `N` that is now 0. Does $N^3$ still vanish?

## 4. The bracket

$[X, Y] = XY - YX$ measures how far a group is from commuting. Walk along $X$, then $Y$, then back along each: you miss the start by about $t^2 [X, Y]$. In the Heisenberg group that is exact.

```hyper
bracket := fun X Y : M3 => X * Y - Y * X
P := ([0 1 0; 0 0 0; 0 0 0] : M3)
Q := ([0 0 0; 0 0 1; 0 0 0] : M3)
bracket P Q
```

```hyper
U := ([1 t 0; 0 1 0; 0 0 1] : M3)
V := ([1 0 0; 0 1 t; 0 0 1] : M3)
W := ([1 -t 0; 0 1 0; 0 0 1] : M3)
Z := ([1 0 0; 0 1 -t; 0 0 1] : M3)
U * V * W * Z
```

**Exercise 1.** The bracket of two skew-symmetric matrices is skew-symmetric.

```hyper
theorem exercise_1 {n : ℕ} (X Y : Matrix (Fin n) (Fin n) ℝ) (hX : Xᵀ = -X) (hY : Yᵀ = -Y) :
    (X * Y - Y * X)ᵀ = -(X * Y - Y * X) := by
  sorry
```

**Exercise 2.** The Jacobi identity: $[X, \cdot\,]$ obeys the product rule. Which property of multiplication does the proof use?

```hyper
theorem exercise_2 {A : Type*} [Ring A] (X Y Z : A) :
    ⁅X, ⁅Y, Z⁆⁆ = ⁅⁅X, Y⁆, Z⁆ + ⁅Y, ⁅X, Z⁆⁆ := by
  sorry
```

## 5. Rotations of space

A skew-symmetric $3 \times 3$ matrix has three free entries, so it is a vector: $L(v)\,w = v \times w$. The bracket is then the cross product, $[L(v), L(w)] = L(v \times w)$.

```hyper
L := fun x y z : ℝ => ([0 -z y; z 0 -x; -y x 0] : M3)
bracket (L 1 0 0) (L 0 1 0)
```

```hyper
bracket (L a b c) (L p q r) - L (b*r - c*q) (c*p - a*r) (a*q - b*p)
```

Rodrigues' formula: the rotation by $\theta$ about a unit vector $v$ is $I + \sin\theta\, L(v) + (1 - \cos\theta)\, L(v)^2$.

```hyper
1 + sin θ • L 0 0 1 + (1 - cos θ) • (L 0 0 1)^2
```

**Try it.** Turn about another axis: `L 1 0 0`, or `L (3/5) 0 (4/5)`. Then put `π` or `π/2` in the place of `θ`.

$\mathfrak{su}(2)$ has a basis with the same brackets, so it is the same Lie algebra as $\mathfrak{so}(3)$.

```hyper
E₁ := ([0 -(Complex.I/2); -(Complex.I/2) 0] : Matrix (Fin 2) (Fin 2) ℂ)
E₂ := ([0 -(1/2); (1/2) 0] : Matrix (Fin 2) (Fin 2) ℂ)
E₃ := ([-(Complex.I/2) 0; 0 (Complex.I/2)] : Matrix (Fin 2) (Fin 2) ℂ)
E₁ * E₂ - E₂ * E₁ - E₃
```

But the groups differ. The first entry of $e^{\theta E_3}$ is $e^{-i\theta/2}$, with real part $\cos(\theta/2)$: after a full turn $\mathrm{SU}(2)$ is at $-I$, and it needs two to get home.

```hyper
plot cos x, cos (x/2) for x in [0, 4*π]
```

## 6. What the exponential misses

Let $X$ be real with trace 0. Its square is a multiple of $I$, so $\operatorname{tr} e^{X}$ is either $2\cosh\mu$ or $2\cos\theta$, and never less than $-2$.

```hyper
X := ([a b; c -a] : M2)
X^2
```

```hyper
plot 2 * Real.cosh x, 2 * cos x, -5/2 for x in [-2*π/3, 2*π/3]
```

**Exercise 3.** This matrix has determinant 1. Why is it not $e^{X}$ for any real $X$ of trace 0?

```hyper
G := ([-2 0; 0 -(1/2)] : M2)
G.det
G.trace
```

## 7. Ladders: representations of $\mathfrak{sl}(2)$

$\mathfrak{sl}(2)$ has the basis $e, f, h$ with $[h, e] = 2e$, $[h, f] = -2f$ and $[e, f] = h$. For each $n$ it acts on a space of dimension $n + 1$ in exactly one irreducible way. Here is $n = 3$: $f$ goes down the ladder one rung at a time, and $e$ goes up with the factors $k(n - k + 1)$, which are 3, 4, 3.

```hyper
e := ([0 3 0 0; 0 0 4 0; 0 0 0 3; 0 0 0 0] : Matrix (Fin 4) (Fin 4) ℚ)
f := ([0 0 0 0; 1 0 0 0; 0 1 0 0; 0 0 1 0] : Matrix (Fin 4) (Fin 4) ℚ)
e * f - f * e
```

The numbers on the diagonal are the **weights**: $3, 1, -1, -3$.

```hyper
eigenvalues (e * f - f * e)
```

**Try it.** Change one of the factors 3, 4, 3. The weights stop going down in steps of 2, and it is no longer a representation. Then make the one with $n = 2$: its factors are 2, 2.

**Exercise 4.** The factors come from this formula. Prove it by induction on $k$.

```hyper
theorem exercise_4 {V : Type*} [AddCommGroup V] [Module ℂ V] (e f h : V →ₗ[ℂ] V)
    (ef : ∀ v, e (f v) = f (e v) + h v) (hf : ∀ v, h (f v) = f (h v) - (2 : ℂ) • f v)
    (v : V) (m : ℂ) (top : e v = 0) (weight : h v = m • v) (k : ℕ) :
    h (f^[k] v) = (m - 2 * k) • f^[k] v ∧
    e (f^[k + 1] v) = ((k + 1) * (m - k)) • f^[k] v := by
  sorry
```

## 8. Roots

In $\mathfrak{sl}(3)$ the diagonal matrices $H$ take the place of $h$. Each $E_{ij}$ is an eigenvector of $[H, \cdot\,]$, with eigenvalue $a_i - a_j$. These six functions are the roots.

```hyper
H := ([a 0 0; 0 b 0; 0 0 c] : M3)
bracket H P
bracket H Q
```

**Try it.** `P` is $E_{12}$ and `Q` is $E_{23}$. What is the root of their bracket, $E_{13}$?

The roots are the corners of a regular hexagon. From vertex 0 on: $a_1 - a_2$, $a_1 - a_3$, $a_2 - a_3$, and their opposites.

```hyper
graph roots := 0-1, 1-2, 2-3, 3-4, 4-5, 5-0 at (2, 0) (1, -1.732) (-1, -1.732) (-2, 0) (-1, 1.732) (1, 1.732)
```

The **Killing form** is $K(X, Y) = \operatorname{tr}(\mathrm{ad}_X\, \mathrm{ad}_Y)$. In the basis $e, h, f$ of $\mathfrak{sl}(2)$, $\mathrm{ad}_h$ is diagonal. The last line checks that $[\mathrm{ad}_e, \mathrm{ad}_f] = \mathrm{ad}_h$.

```hyper
ad_h := ([2 0 0; 0 0 0; 0 0 -2] : Matrix (Fin 3) (Fin 3) ℚ)
ad_e := ([0 -2 0; 0 0 1; 0 0 0] : Matrix (Fin 3) (Fin 3) ℚ)
ad_f := ([0 0 0; -1 0 0; 0 2 0] : Matrix (Fin 3) (Fin 3) ℚ)
ad_e * ad_f - ad_f * ad_e - ad_h
```

**Exercise 5.** Compute $K(h, h)$ and $K(e, f)$. Is $K$ nondegenerate?

```hyper
(ad_h * ad_h).trace
```

## Solutions

**1.** Transposing reverses a product.

```hyper
theorem solution_1 {n : ℕ} (X Y : Matrix (Fin n) (Fin n) ℝ) (hX : Xᵀ = -X) (hY : Yᵀ = -Y) :
    (X * Y - Y * X)ᵀ = -(X * Y - Y * X) := by
  simp [Matrix.transpose_mul, hX, hY]
```

**2.** Write out the brackets. Only associativity is used, and that $+$ commutes.

```hyper
theorem solution_2 {A : Type*} [Ring A] (X Y Z : A) :
    ⁅X, ⁅Y, Z⁆⁆ = ⁅⁅X, Y⁆, Z⁆ + ⁅Y, ⁅X, Z⁆⁆ := by
  simp only [Ring.lie_def]
  noncomm_ring
```

**3.** Its trace is $-5/2$, the line in the plot, and $\operatorname{tr} e^{X} \ge -2$. So $\exp$ does not reach all of $\mathrm{SL}(2, \mathbb{R})$, though the group is connected.

**4.** Both halves go up together: the second needs the first.

```hyper
theorem solution_4 {V : Type*} [AddCommGroup V] [Module ℂ V] (e f h : V →ₗ[ℂ] V)
    (ef : ∀ v, e (f v) = f (e v) + h v) (hf : ∀ v, h (f v) = f (h v) - (2 : ℂ) • f v)
    (v : V) (m : ℂ) (top : e v = 0) (weight : h v = m • v) (k : ℕ) :
    h (f^[k] v) = (m - 2 * k) • f^[k] v ∧
    e (f^[k + 1] v) = ((k + 1) * (m - k)) • f^[k] v := by
  induction k with
  | zero => simp [ef, top, weight]
  | succ k ih =>
    have w : h (f^[k + 1] v) = (m - 2 * (k + 1 : ℕ)) • f^[k + 1] v := by
      rw [Function.iterate_succ_apply', hf, ih.1, map_smul]
      push_cast
      module
    refine ⟨w, ?_⟩
    rw [Function.iterate_succ_apply', ef, ih.2, w, map_smul, ← Function.iterate_succ_apply' f]
    push_cast
    module
```

**5.** $K(h, h) = 8$ and $K(e, f) = 4$, and the pairings not listed vanish. The determinant is not 0, so $K$ is nondegenerate, and $\mathfrak{sl}(2)$ is semisimple.

```hyper
(ad_e * ad_f).trace
K := ([0 0 4; 0 8 0; 4 0 0] : M3)
K.det
```
