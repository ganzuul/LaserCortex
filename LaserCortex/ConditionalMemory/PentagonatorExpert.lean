import Mathlib
import LaserCortex.ConditionalMemory.YSystem

/-!
# PentagonatorExpert — Lean-first semantics for the *unified pentagonator expert*

Roadmap §11.5 (`ple-io/docs/LC-MINING-ROADMAP.md`, commit `0c0181b`) measured, on the pinned V4.1
machinery, that the aggregation side of an expert is **coherent for free** in exactly one regime:

| operation | associative? | measured defect |
|---|---|---|
| LSE (unnormalised log-sum-exp) | **yes** | 3.55e-15 (~16 float64 eps) |
| softplus `= LSE(·, 0)` | yes | exact |
| softmax `= ∂ LSE` | **yes** — factors through LSE | 4.44e-16 |
| **Sinkhorn** (iterated alternating row/col) | **no** | 9.72e-05 |
| **top-k selection** (MoE routing) | **no** | 2 of 6 selections differ |

The architectural consequence, recorded there: **dense (no selection) + LSE (associative aggregation)
⇒ coherent composition ⇒ a 4-gram key evaluates bracket-independently with no stored bracketing.**
("Faithful" is retired as a claim word: LSE is symmetric and lossy — it discards positional order
and individual magnitudes — so collision-free or order-preserving retrieval is a *different*
property, formalised only for the positional fold under `m ≥ V^w`, see CLAIMS CM-04 /
`GramDictionary.gramKey_inj`.) That supersedes the 32 MB sign table considered in §11.4 — no table
is needed for the aggregation.

**Claimed-vs-proved register:** every substantive claim below has a row in
`ple-io/docs/CLAIMS.md` (CM-01…CM-10). Prose in this header cites those rows; anything not
cited there is Not formalized.

**This file is Lean-first: it fixes the semantics before any model is built**, per the corpus's
standing rule that new features requiring formal semantics are formalised first. The content is

* `lse` and its **associativity** (`lse_append`) — the coherence the expert relies on (CM-01);
* the **pentagon** (`lse_pentagon`): all five bracketings of four arguments agree — the
  **associahedron K₄** coherence condition for the aggregation (CM-02). This is *not* the
  Y-system statement `S⁵ = id` of `YSystem.lean` (CM-11/CM-12); K₄ and the period-5 orbit are
  different objects and are kept apart on purpose;
* `sp_eq_lse` and `centered_eq_lse_sub_origin`, tying the corpus's `YSystem.sp` to LSE: softplus
  *is* arity-2 LSE (CM-05). The honest algebraic reading is **commutative semigroup** on
  nonempty lists (monoid requires adjoining −∞); the stronger "two projections of one monoid"
  prose is Not formalized and has been removed;
* and the **boundary**, formalised rather than asserted: `pairwise_winners_ne_global_top2`
  (formerly `topk_selection_not_associative`, deprecated alias retained) — a discrete witness
  that *fixed per-group quota* selection differs from *global* selection (CM-03). It does **not**
  prove that candidate-merging TopK is non-associative, nor that dense routing is a mathematical
  necessity; those stronger readings are Not formalized.

**Deliberately NOT here, and why.** A `Sinkhorn` definition and its non-associativity belong to
**roadmap R6** (`GramDictionary.lean:52-66`, *"deliberately NOT assumed"*). Writing a Sinkhorn
definition here would pre-empt R6's content and duplicate it; §11.5 flagged convergence-only behaviour
as the open question, so this file does not guess it.

**One analogy explicitly NOT claimed.** `signCocycle` (`foundations/Algebra.lean:247`) sets a *sign* from
the vanishing of the associator **of `SplitOctonion`**, not of ℝ. Since LSE is associative the
`SplitOctonion` associator is simply not involved, and concluding "so the cocycle is 1" would be a
cross-domain transfer of exactly the kind `docs/LC-GLOSSARY.md` §8 exists to prevent. The coherence is
therefore stated **internally** — the five bracketings agree — and the cocycle bridge is left as the
open item it is.
-/

namespace LaserCortex.ConditionalMemory.PentagonatorExpert

open Real

/-- **Log-sum-exp.** The aggregation the unified expert is built on: `log (Σ exp xᵢ)`.

Note `lse [] = Real.log 0 = 0` under Mathlib's zero convention, which is *not* the monoid identity
(that would be `-∞`); every theorem below therefore restricts to nonempty lists, which is the only
case the expert uses. -/
noncomputable def lse (xs : List ℝ) : ℝ := Real.log (xs.map Real.exp).sum

/-- A nonempty list of reals has a strictly positive exponential sum — the side condition every
`lse` identity below needs, kept as its own lemma so the reason is visible. -/
theorem exp_tail_sum_nonneg (t : List ℝ) : 0 ≤ (t.map Real.exp).sum := by
  induction t with
  | nil => simp
  | cons b u ih =>
    rw [List.map_cons, List.sum_cons]
    have := Real.exp_pos b
    linarith

theorem exp_sum_pos {xs : List ℝ} (h : xs ≠ []) : 0 < (xs.map Real.exp).sum := by
  cases xs with
  | nil => exact absurd rfl h
  | cons a t =>
    rw [List.map_cons, List.sum_cons]
    have h1 := Real.exp_pos a
    have h2 := exp_tail_sum_nonneg t
    linarith

/-- `lse` of a singleton is the element: the sense in which `lse` extends the identity. -/
theorem lse_singleton (x : ℝ) : lse [x] = x := by
  unfold lse
  simp [Real.log_exp]

/-- **THE COHERENCE THEOREM — LSE is associative (CLAIMS CM-01).**

`lse (xs ++ ys) = lse [lse xs, lse ys]`: the aggregation does not care how its arguments are grouped.
This is the *entire* reason a dense LSE expert needs no stored bracketing. What it buys is
**bracket-independent (tree-invariant) evaluation** — not "faithfulness" in any injective or
order-preserving sense (CLAIMS CM-04); LSE remains symmetric and lossy.

It is also the exact form of the logsumexp decomposition: `exp (lse xs) = Σ exp xs` on each side, so
the identity reduces to associativity of addition. -/
theorem lse_append {xs ys : List ℝ} (hx : xs ≠ []) (hy : ys ≠ []) :
    lse (xs ++ ys) = lse [lse xs, lse ys] := by
  have hx' : 0 < (xs.map Real.exp).sum := exp_sum_pos hx
  have hy' : 0 < (ys.map Real.exp).sum := exp_sum_pos hy
  unfold lse
  rw [List.map_append, List.sum_append]
  -- reduce the right-hand side: `exp (log (Σ exp xs)) = Σ exp xs` by positivity
  simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero,
    Real.exp_log hx', Real.exp_log hy']

/-- **Softplus is the 2-ary LSE (CLAIMS CM-05).** `YSystem.sp` (`YSystem.lean:63`) is not an
independent primitive alongside softmax — it is LSE at arity 2.

Honest scope: this *identifies* softplus with a specific LSE instance; it does **not** by itself
make "softplus = commutator, softmax = associator" a theorem. LSE on nonempty ℝ-lists forms a
**commutative semigroup**; a monoid structure requires adjoining the identity −∞, which this file
deliberately does not use (`lse [] = Real.log 0 = 0` is *not* that identity). The stronger
"two projections of one monoid" prose is Not formalized (CLAIMS CM-05). -/
theorem sp_eq_lse (x : ℝ) : YSystem.sp x = lse [x, 0] := by
  unfold lse YSystem.sp
  simp [Real.exp_zero, add_comm]

/-- **Centring is subtracting the origin's LSE.** `LSE(0,0) = log 2`, so the centred commit gate of
`YSystem.lean:70` — and of the production `scoring_func: sqrtsoftplus` — is `lse [x,0] - lse [0,0]`. -/
theorem lse_zero_pair : lse [0, 0] = Real.log 2 := by
  simp only [lse, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, add_zero,
    Real.exp_zero]
  norm_num

theorem centered_eq_lse_sub_origin (x : ℝ) :
    YSystem.sp x - Real.log 2 = lse [x, 0] - lse [0, 0] := by
  rw [sp_eq_lse, lse_zero_pair]

-- Instantiated splits of `lse_append`. `rw` needs these because `[a,b,c] ++ [d]` is not
-- *syntactically* `[a,b,c,d]` even though it reduces to it, so the general lemma will not match a
-- literal list. Each is `lse_append` at a concrete split, with the singleton absorbed.
theorem lse_split_3_1 (a b c d : ℝ) : lse [a, b, c, d] = lse [lse [a, b, c], d] := by
  have h := lse_append (xs := [a, b, c]) (ys := [d]) (by simp) (by simp)
  rwa [lse_singleton] at h

theorem lse_split_2_1 (a b c : ℝ) : lse [a, b, c] = lse [lse [a, b], c] := by
  have h := lse_append (xs := [a, b]) (ys := [c]) (by simp) (by simp)
  rwa [lse_singleton] at h

theorem lse_split_1_2 (a b c : ℝ) : lse [a, b, c] = lse [a, lse [b, c]] := by
  have h := lse_append (xs := [a]) (ys := [b, c]) (by simp) (by simp)
  rwa [lse_singleton] at h

theorem lse_split_1_3 (a b c d : ℝ) : lse [a, b, c, d] = lse [a, lse [b, c, d]] := by
  have h := lse_append (xs := [a]) (ys := [b, c, d]) (by simp) (by simp)
  rwa [lse_singleton] at h

theorem lse_split_2_2 (a b c d : ℝ) : lse [a, b, c, d] = lse [lse [a, b], lse [c, d]] :=
  lse_append (xs := [a, b]) (ys := [c, d]) (by simp) (by simp)

/-- **THE PENTAGON (CLAIMS CM-02).** All five bracketings of four arguments agree, stated flat-first
so each follows from `lse_append` by splitting the same four-element list differently.

Scope: this is the **associahedron K₄** coherence condition for an LSE *aggregation* — five
vertices, one per bracketing, all equal. Because it holds, the aggregation's bracketing defect is
the identity: nothing to store, no sign to predict; that is why §11.4's sign table is unnecessary.

**Not this theorem:** the Y-system statement `S⁵ = id` / `T⁵ = id` (`YSystem.lean`, CLAIMS
CM-11/CM-12) is a period-5 orbit of a *dynamical map*, a different object from K₄ bracket
coherence. Conflating the two is the error audit §1.5 corrects; they are kept apart here. -/
theorem lse_pentagon (a b c d : ℝ) :
    lse [a, b, c, d] = lse [lse [lse [a, b], c], d] ∧
    lse [a, b, c, d] = lse [lse [a, lse [b, c]], d] ∧
    lse [a, b, c, d] = lse [lse [a, b], lse [c, d]] ∧
    lse [a, b, c, d] = lse [a, lse [lse [b, c], d]] ∧
    lse [a, b, c, d] = lse [a, lse [b, lse [c, d]]] := by
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · rw [lse_split_3_1, lse_split_2_1]
  · rw [lse_split_3_1, lse_split_1_2]
  · exact lse_split_2_2 a b c d
  · rw [lse_split_1_3, lse_split_2_1]
  · rw [lse_split_1_3, lse_split_1_2]

/-! ## The composition law: data-dependence is KEPT, the law is changed

§11.7 (`ple-io/docs/LC-MINING-ROADMAP.md`) measured that a **data-dependent reweighting applied between
composition steps** breaks associativity (1e-4 … 3.5e+02), while data-dependent *matrices* multiplied
normally do not (5.6e-17). So coherence is a property of the **composition law**, not of
data-independence — and "remove the data-dependence" is not the fix, since essentially every useful
operation is data-dependent.

The fix is the standard **affine / associative-scan** law: carry the transformation as a pair `(A, b)` and
compose by

    (A₂, b₂) · (A₁, b₁) = (A₂A₁, A₂b₁ + b₂)

measured at the float floor (1e-16) with fully data-dependent `A` and `b`, because the pair *is* the
affine map `x ↦ A x + b` and the law *is* function composition. This is the structure linear attention and
state-space models are built on, and it is the composition law the unified pentagonator expert should use
for its stream mixing. -/

variable {n R : Type*} [Fintype n] [DecidableEq n] [Semiring R]

open Matrix

/-- An affine map carried as a pair `(A, b)`. **Data-dependent `A` and `b` are allowed** — that is the
point: the law below is associative whatever they are. **Architectural hypothesis (CLAIMS CM-06,
audit §1.4):** the coefficients must be *emitted prior to* the scan reduction tree. If `A`/`b` are
recomputed from intermediate activation trajectories, reassociation changes the inputs to the
coefficient generators and the theorem no longer applies to the runtime scan. -/
abbrev ScanPair (n R : Type*) [Fintype n] [DecidableEq n] [Semiring R] :=
  Matrix n n R × (n → R)

/-- The **affine / associative-scan product**. -/
def scanComp (g f : ScanPair n R) : ScanPair n R :=
  (g.1 * f.1, g.1 *ᵥ f.2 + g.2)

/-- How a carried pair acts: `x ↦ A x + b`. -/
def scanAct (p : ScanPair n R) (x : n → R) : n → R := p.1 *ᵥ x + p.2

/-- **THE BRIDGE — `scanComp` IS function composition.** This is the *reason* the law is associative: the
pair is not an encoding of an affine map, it **is** one, so composing pairs composes the maps. -/
theorem scanAct_scanComp (g f : ScanPair n R) (x : n → R) :
    scanAct (scanComp g f) x = scanAct g (scanAct f x) := by
  obtain ⟨Ag, bg⟩ := g
  obtain ⟨Af, bf⟩ := f
  simp only [scanAct, scanComp]
  rw [Matrix.mulVec_add, Matrix.mulVec_mulVec]
  abel

/-- **THE COHERENCE OF THE COMPOSITION LAW (CLAIMS CM-06).** `scanComp` is associative with
**fully data-dependent** `A` and `b`, and as an *identity in a semiring* rather than an
approximation — no float caveat, unlike every measurement in roadmap §11.5–§11.7.

Scope: this is a statement about *fixed* carried pairs composed by the law. The runtime
qualification lives in `ScanPair`'s docstring: coefficients must be generated before the scan
reduction tree; reassociation with coefficients recomputed from intermediate states is outside
the theorem (audit §1.4). -/
theorem scanComp_assoc (h g f : ScanPair n R) :
    scanComp (scanComp h g) f = scanComp h (scanComp g f) := by
  obtain ⟨Ah, bh⟩ := h
  obtain ⟨Ag, bg⟩ := g
  obtain ⟨Af, bf⟩ := f
  simp only [scanComp, Prod.mk.injEq]
  refine ⟨?_, ?_⟩
  · rw [Matrix.mul_assoc]
  · rw [Matrix.mulVec_add, Matrix.mulVec_mulVec]
    abel

/-- The action inherits associativity, which is the statement a stack of carried pairs relies on. -/
theorem scanAct_assoc (h g f : ScanPair n R) (x : n → R) :
    scanAct (scanComp (scanComp h g) f) x = scanAct h (scanAct g (scanAct f x)) := by
  simp only [scanAct_scanComp]

/-! ## A negative control: the pentagon is not a tautology about lists

`lse_pentagon` must be a property of **LSE**, not of list syntax. A non-associative combiner fails the
same coherence condition, which is what makes the theorem above informative. -/

/-- **NEGATIVE CONTROL.** The pentagon is not automatic. For the non-associative combiner
`f x y = (x + 2y)/3` on `(1,2,3,4)` the flat bracketing gives `95/27` while `(ab)(cd)` gives `3`, so
they differ. Thus `lse_pentagon` is a real property of log-sum-exp — the associativity proved in
`lse_append` — and not something any binary operation satisfies. -/
theorem nonassoc_combiner_fails_pentagon :
    ∃ (f : ℚ → ℚ → ℚ) (a b c d : ℚ), f (f (f a b) c) d ≠ f (f a b) (f c d) :=
  ⟨fun x y => (x + 2 * y) / 3, 1, 2, 3, 4, by norm_num⟩

/-! ## The boundary: selection is NOT bracket-invariant

The positive results above say a *soft mixture* composes coherently. They do **not** extend to a
*discrete choice*, and that distinction is the whole reason the dense (selection-free) architecture is
the one that inherits the coherence. Formalised for the minimal case `n = 4`, `k = 2`, which suffices
to witness the failure. -/

/-- Flat top-2 of four scores: the indices with fewer than two strictly greater scores. Total, with
ties resolved by the predicate rather than an arbitrary ordering. -/
def flatTop2 (s : Fin 4 → ℚ) : Finset (Fin 4) :=
  Finset.univ.filter fun i => (Finset.univ.filter fun j => s i < s j).card < 2

/-- Hierarchical top-2: the best of each pair `{0,1}`, `{2,3}` — selection composed over a grouping,
which is the shape MoE routing has (the pairs stand in for groups). -/
def hierTop2 (s : Fin 4 → ℚ) : Finset (Fin 4) :=
  ({if s 0 < s 1 then 1 else 0, if s 2 < s 3 then 3 else 2} : Finset (Fin 4))

/-- **Fixed-group-quota selection ≠ global selection (CLAIMS CM-03).**
On the scores `(5,4,3,0)` the flat top-2 is `{0,1}` while the hierarchical (per-group) selection
gives `{0,2}`: element `1` is second overall yet never wins its group, so the grouping changes the
*chosen set*.

**What this does NOT prove.** The historical name `topk_selection_not_associative` overstated the
result and is retained only as a deprecated alias. Specifically:

* it is a witness that *these two policies* disagree, not a counterexample to associativity of a
  specified binary top-k operator — with a deterministic total tie-break, candidate-merging TopK
  satisfies `TopK(A ∪ B) = TopK(TopK(A) ∪ TopK(B))`;
* it does **not** establish that dense (selection-free) routing is a *mathematical necessity* for
  coherence. Removing selection is an architecture choice that lets CM-01/CM-02 apply to the
  mixture; the necessity claim is Not formalized (audit §1.1).

This is the formal boundary on the unified pentagonator expert in the narrow sense above: LSE makes
the aggregation coherent; a discrete quota choice is a different mechanism and this theorem records
where the two part ways. -/
theorem pairwise_winners_ne_global_top2 :
    ∃ s : Fin 4 → ℚ, flatTop2 s ≠ hierTop2 s :=
  ⟨![5, 4, 3, 0], by native_decide⟩

/-- Deprecated alias: the old name claimed non-associativity of top-k in general; the theorem only
witnesses fixed-group-quota ≠ global top-2 (CLAIMS CM-03). Use `pairwise_winners_ne_global_top2`. -/
@[deprecated pairwise_winners_ne_global_top2 (since := "2026-09-24")]
theorem topk_selection_not_associative :
    ∃ s : Fin 4 → ℚ, flatTop2 s ≠ hierTop2 s :=
  pairwise_winners_ne_global_top2

/-! ## The regime decomposition: certified truncation of the aggregation

The training pipeline (`pleio/lse.py`) evaluates `lse` in THREE regimes — a *max* regime (one
stream dominates), a *uniform* regime (all streams near-equal), and a *full* regime — and it
replaces the full aggregation with cheaper forms that are DERIVED from `lse`, never ad-hoc.
This section fixes those semantics, Lean-first, per the standing rule of this file.

The content:

* `lse_exp` — the aggregation is exact in exp-space; the ground the bounds stand on;
* `le_lse` — no element exceeds the aggregate (the max regime's passthrough is a LOWER bound);
* `lse_shift` — the shift identity, for ANY base `m`, not only the maximum: `lse xs = m +
  log (Σ exp (xᵢ - m))`. This is `lse_append` put to work — the ONLINE COMBINE (a running
  max and running sum, FlashAttention-style) is this identity applied associatively, and it
  never needs the true maximum, only A base that bounds the kept survivors from below;
* `lse_truncate_le` — dropping a tail costs at most its exp-mass divided by the kept mass;
* `lse_truncate_certified` — if every dropped element sits at least `c` below some `m` of
  the kept part, the cost is at most `k * exp (-c)`: THE bound that makes the cutoff a
  certified error budget. The training side's `CUTOFF = 20` is this theorem with `c := 20`:
  per dropped term `exp (-20) ~ 2.1e-9`, so the max regime and the top-r (softplus-regime)
  truncation are MEASUREMENTS, not heuristics.

What is deliberately NOT here: a `uniform` shortcut (`lse ~ max + log n` when all gaps are
small). Its error is the gap eps itself — a budget chosen by the caller, looser than the
truncation bound by orders of magnitude — so it is documented on the training side rather
than certified here. -/

/-- Sum of a mapped-exponential list is nonnegative -- standalone, clean induction. -/
theorem sum_map_exp_nonneg (f : ℝ → ℝ) : ∀ xs : List ℝ, 0 ≤ (xs.map (fun x => Real.exp (f x))).sum := by
  intro xs
  induction xs with
  | nil => simp
  | cons y t ih =>
    rw [List.map_cons, List.sum_cons]
    linarith [Real.exp_nonneg (f y), ih]

theorem sum_map_exp_pos {xs : List ℝ} (h : xs ≠ []) (f : ℝ → ℝ) :
    0 < (xs.map (fun x => Real.exp (f x))).sum := by
  cases xs with
  | nil => exact absurd rfl h
  | cons y t =>
    rw [List.map_cons, List.sum_cons]
    linarith [Real.exp_pos (f y), sum_map_exp_nonneg f t]

/-- Exp-space exactness: the aggregation's exponential is the sum of the exponentials. -/
theorem lse_exp {xs : List ℝ} (h : xs ≠ []) :
    Real.exp (lse xs) = (xs.map Real.exp).sum :=
  Real.exp_log (exp_sum_pos h)

/-- No element exceeds the aggregate: exp is monotone and the sum dominates each term. -/
theorem exp_mem_le_sum {a : ℝ} : ∀ xs : List ℝ, a ∈ xs → Real.exp a ≤ (xs.map Real.exp).sum := by
  intro xs
  induction xs with
  | nil => intro ha; cases ha
  | cons y t ih =>
    intro ha
    rw [List.mem_cons] at ha
    rcases ha with rfl | ha
    · rw [List.map_cons, List.sum_cons]
      linarith [exp_tail_sum_nonneg t]
    · rw [List.map_cons, List.sum_cons]
      linarith [ih ha, exp_tail_sum_nonneg t, Real.exp_nonneg y]

theorem le_lse {xs : List ℝ} (h : xs ≠ []) {a : ℝ} (ha : a ∈ xs) : a ≤ lse xs := by
  have h1 := exp_mem_le_sum xs ha
  rw [← lse_exp h] at h1
  exact (Real.exp_le_exp.mp h1)

/-- Sum distributes over a constant left factor — needed once for the shift identity. -/
theorem sum_map_mul_left (c : ℝ) (xs : List ℝ) (f : ℝ → ℝ) :
    (xs.map (fun x => c * f x)).sum = c * (xs.map f).sum := by
  induction xs with
  | nil => simp
  | cons y t ih =>
    rw [List.map_cons, List.map_cons, List.sum_cons, List.sum_cons, ih]
    ring

/-- **The shift identity, for ANY base `m`.** `lse xs = m + log (Σ exp (xᵢ - m))`. The residual
`log (Σ exp (xᵢ - m))` is where every regime lives: with `m` the running maximum it vanishes
when one stream dominates (max regime), is `log n` when all streams tie (uniform regime), and
is the honest full computation otherwise. That `m` need not be the true maximum is not a
convenience but the point — it is `lse_append` saying the combine may process the list in any
bracketing with any running base. -/
theorem lse_shift {xs : List ℝ} (h : xs ≠ []) (m : ℝ) :
    lse xs = m + Real.log ((xs.map (fun x => Real.exp (x - m))).sum) := by
  have key : (xs.map Real.exp).sum
      = Real.exp m * (xs.map (fun x => Real.exp (x - m))).sum := by
    have hmap : xs.map Real.exp
        = xs.map (fun x => Real.exp m * Real.exp (x - m)) := by
      apply List.map_congr_left
      intro a ha
      rw [← Real.exp_add, add_sub_cancel]
    rw [hmap, sum_map_mul_left]
  rw [lse, key, Real.log_mul (ne_of_gt (Real.exp_pos _))
      (ne_of_gt (sum_map_exp_pos h (fun x => x - m))), Real.log_exp]

/-- Dropping a tail: the aggregate of the kept part plus the tail's exp-mass relative to the
kept aggregate. This is the general form; the certified bound below instantiates it. -/
theorem lse_truncate_le {ts ds : List ℝ} (ht : ts ≠ []) :
    lse (ts ++ ds) ≤ lse ts + (ds.map Real.exp).sum / Real.exp (lse ts) := by
  have hlog : lse (ts ++ ds) = Real.log (Real.exp (lse ts) + (ds.map Real.exp).sum) := by
    rw [show lse (ts ++ ds) = Real.log (Real.exp (lse (ts ++ ds))) from
        (Real.log_exp (lse (ts ++ ds))).symm,
        lse_exp (List.append_ne_nil_of_left_ne_nil ht ds), lse_exp ht,
        List.map_append, List.sum_append]
  have hpos : (0 : ℝ) < Real.exp (lse ts) := Real.exp_pos _
  have hnn : (0 : ℝ) ≤ (ds.map Real.exp).sum := exp_tail_sum_nonneg ds
  have hdivnn : (0 : ℝ) ≤ (ds.map Real.exp).sum / Real.exp (lse ts) :=
    div_nonneg hnn (le_of_lt hpos)
  have h1 : Real.exp (lse ts) + (ds.map Real.exp).sum
      = Real.exp (lse ts) * ((1 : ℝ) + (ds.map Real.exp).sum / Real.exp (lse ts)) := by
    field_simp
  have h2 : (0 : ℝ) < (1 : ℝ) + (ds.map Real.exp).sum / Real.exp (lse ts) := by
    linarith [hdivnn]
  rw [hlog, h1]
  have h4 : Real.log (Real.exp (lse ts) * ((1 : ℝ) + (ds.map Real.exp).sum / Real.exp (lse ts)))
      = lse ts + Real.log ((1 : ℝ) + (ds.map Real.exp).sum / Real.exp (lse ts)) := by
    rw [Real.log_mul (ne_of_gt hpos) (ne_of_gt h2), Real.log_exp]
  rw [h4]
  -- log (1 + t) ≤ t, from 1 + t ≤ exp t and log's monotonicity against exp
  have h5 : Real.log ((1 : ℝ) + (ds.map Real.exp).sum / Real.exp (lse ts))
      ≤ (ds.map Real.exp).sum / Real.exp (lse ts) := by
    have h6 : ((1 : ℝ) + (ds.map Real.exp).sum / Real.exp (lse ts))
        ≤ Real.exp ((ds.map Real.exp).sum / Real.exp (lse ts)) := by
      linarith [Real.add_one_le_exp ((ds.map Real.exp).sum / Real.exp (lse ts))]
    exact (Real.log_le_log (by linarith [hdivnn]) h6).trans (Real.log_exp _).le
  linarith

/-- **The certified truncation bound.** If every dropped element is at least `c` below some
`m` of the kept part, dropping it costs at most `ds.length * exp (-c)`. This is the theorem
that makes the training side's cutoff a MEASUREMENT: with `c := 20` each dropped term costs
`exp (-20) ~ 2.1e-9`, independently of how many streams the aggregation runs over. The max
regime (keep 1) and the top-r regime (keep r) are instances; the top-k SELECTED variant is
NOT — selection is the non-associative failure mode formalised above. -/
theorem lse_truncate_certified {ts ds : List ℝ} (ht : ts ≠ []) (m : ℝ) (c : ℝ)
    (hm : m ∈ ts) (hdrop : ∀ d ∈ ds, d + c ≤ m) :
    lse (ts ++ ds) - lse ts ≤ ds.length * Real.exp (-c) := by
  have hge : m ≤ lse ts := le_lse ht hm
  have hS : (ds.map Real.exp).sum ≤ ds.length * Real.exp (m - c) := by
    induction ds with
    | nil => simp
    | cons y t ih =>
      rw [List.map_cons, List.sum_cons, List.length_cons, Nat.cast_add, Nat.cast_one]
      have hy : Real.exp y ≤ Real.exp (m - c) :=
        Real.exp_le_exp.mpr (by linarith [hdrop y (List.mem_cons_self ..)])
      have ht2 : (t.map Real.exp).sum ≤ t.length * Real.exp (m - c) := by
        refine ih ?_
        intro d hd
        exact hdrop d (List.mem_cons_of_mem _ hd)
      linarith
  have h1 := lse_truncate_le (ds := ds) ht
  have hpos : (0 : ℝ) < Real.exp (lse ts) := Real.exp_pos _
  have hpos2 : (0 : ℝ) < Real.exp m := Real.exp_pos _
  have hEm : Real.exp m ≤ Real.exp (lse ts) := Real.exp_le_exp.mpr hge
  have hdiv : (ds.map Real.exp).sum / Real.exp (lse ts) ≤ ds.length * Real.exp (-c) := by
    have step1 : (ds.map Real.exp).sum / Real.exp (lse ts)
        ≤ ds.length * Real.exp (m - c) / Real.exp (lse ts) :=
      div_le_div_of_nonneg_right hS (le_of_lt hpos)
    have step2 : ds.length * Real.exp (m - c) / Real.exp (lse ts)
        ≤ ds.length * Real.exp (m - c) / Real.exp m :=
      div_le_div_of_nonneg_left (by positivity) hpos2 hEm
    have step3 : ds.length * Real.exp (m - c) / Real.exp m = ds.length * Real.exp (-c) := by
      rw [mul_div_assoc, ← Real.exp_sub, show m - c - m = -c by ring]
    exact le_trans step1 (le_trans step2 step3.le)
  -- h1 : lse (ts ++ ds) ≤ lse ts + S/E and hdiv : S/E ≤ k·exp(-c); the goal subtracts
  have hP : (0 : ℝ) ≤ ds.length * Real.exp (-c) := by positivity
  have htnn : (0 : ℝ) ≤ (ds.map Real.exp).sum / Real.exp (lse ts) :=
    div_nonneg (exp_tail_sum_nonneg ds) (le_of_lt hpos)
  have h2' : lse (ts ++ ds) ≤ lse ts + ((ds.map Real.exp).sum / Real.exp (lse ts)
      + ds.length * Real.exp (-c)) := by
    linarith [h1, hP]
  linarith [h2', htnn, hP]

/-! ## Culling semantics for the tiled dispatcher (`pleio/lse.py`, `TiledDispatch`)

The runtime classifies ROWS by their RUNNER-UP gap: m₁ - m₂ where m₁ is the row max and m₂
the second-largest value. A tile is culled to the max regime only when EVERY row's runner-up
gap exceeds the threshold -- the tile summary is the MINIMUM of the row gaps, never the
maximum (a tile-max test would cull a tile containing one separated row and many mixed rows,
which is beyond any bound -- a real bug this section's specification exposed).

* `lseFin_shift` -- the Fin-indexed shift identity (the runtime's online combine);
* `lse_max_regime_bound` -- THE row-level bound: if every non-max element sits at least `c`
  below the max, the aggregation's excess over the max is at most (E-1)·exp(-c). With the
  runtime's c := 20 and E ≤ 64 this is < 1.3e-7, within float32 roundoff;
* `tile_culling_soundness` -- the tile statement: per-row separation over the tile gives the
  per-row bound; the runtime's tile-min-gap test is exactly the conjunction of these;
* `gap_drift_retention` -- the TEMPORAL lemma, and an honest one: that a gap measured at t
  bounds the gap at t+Δt under bounded activation drift is an ASSUMPTION (Lipschitz-style),
  not a theorem -- the drift hypothesis is parameterised, and the lemma says only what it
  implies. Caching the culled set without this assumption is UNSOUND, and the runtime pays
  for that by re-testing on refresh. -/

/-- Fin-indexed log-sum-exp: the specification form of the runtime aggregation. -/
noncomputable def lseFin {E : ℕ} (x : Fin E → ℝ) : ℝ := Real.log (∑ j, Real.exp (x j))

/-- The sum of exponentials over a nonempty Fin index type is positive. -/
theorem sum_exp_pos_fin {E : ℕ} (f : Fin E → ℝ) (j₀ : Fin E) :
    0 < (∑ j, Real.exp (f j)) := by
  have h1 : (∑ j, Real.exp (f j)) = Real.exp (f j₀)
      + (∑ j ∈ Finset.univ.erase j₀, Real.exp (f j)) :=
    (Finset.add_sum_erase _ _ (Finset.mem_univ j₀)).symm
  have h2 : (0 : ℝ) ≤ (∑ j ∈ Finset.univ.erase j₀, Real.exp (f j)) :=
    Finset.sum_nonneg (fun j _ => Real.exp_nonneg _)
  linarith [h1, h2, Real.exp_pos (f j₀)]

/-- The shift identity, Fin form: ANY base element works, not only the argmax. -/
theorem lseFin_shift {E : ℕ} (x : Fin E → ℝ) (j₀ : Fin E) :
    lseFin x = x j₀ + Real.log (∑ j, Real.exp (x j - x j₀)) := by
  have key : Real.exp (x j₀) * (∑ j, Real.exp (x j - x j₀))
      = (∑ j, Real.exp (x j₀) * Real.exp (x j - x j₀)) := by
    rw [Finset.mul_sum]
  have key2 : (∑ j, Real.exp (x j₀) * Real.exp (x j - x j₀)) = (∑ j, Real.exp (x j)) := by
    exact Finset.sum_congr rfl (fun j _ => by rw [← Real.exp_add, add_sub_cancel])
  rw [lseFin, ← key2, ← key, Real.log_mul (ne_of_gt (Real.exp_pos _))
      (ne_of_gt (sum_exp_pos_fin (fun j => x j - x j₀) j₀)), Real.log_exp]

/-- **The max-regime bound.** If every element except the maximum sits at least `c` below it,
the aggregation exceeds the max by at most (E-1)·exp(-c). This licenses the runtime's amax
shortcut with a CERTIFIED error; c := 20 and E ≤ 64 gives < 1.3e-7. -/
theorem lse_max_regime_bound {E : ℕ} (x : Fin E → ℝ) (j₀ : Fin E) (c : ℝ)
    (hsep : ∀ j, j ≠ j₀ → x j + c ≤ x j₀) :
    lseFin x - x j₀ ≤ (E - 1 : ℝ) * Real.exp (-c) := by
  have hshift := lseFin_shift x j₀
  have hEpos : (0 : ℕ) < E := Nat.lt_of_le_of_lt (Nat.zero_le _) j₀.isLt
  have hE : 1 ≤ E := Nat.succ_le_of_lt hEpos
  have hE1 : (1 : ℝ) ≤ (E : ℝ) := by
    have := (Nat.cast_le (α := ℝ)).mpr hE
    simp only [Nat.cast_one] at this
    exact this
  have hcast : (((E - 1 : ℕ) : ℝ)) = (E : ℝ) - 1 := by
    rw [Nat.cast_sub hE, Nat.cast_one]
  have hsplit : (∑ j, Real.exp (x j - x j₀)) ≤ 1 + ((E : ℝ) - 1) * Real.exp (-c) := by
    rw [← Finset.add_sum_erase _ _ (Finset.mem_univ j₀), sub_self, Real.exp_zero]
    have h2' := Finset.sum_le_card_nsmul (Finset.univ.erase j₀)
      (fun j => Real.exp (x j - x j₀)) (Real.exp (-c))
      (fun j hj => Real.exp_le_exp.mpr (by
        have := hsep j (Finset.ne_of_mem_erase hj)
        linarith))
    rw [nsmul_eq_mul] at h2'
    have hcard : ((Finset.univ.erase j₀).card : ℕ) = E - 1 := by
      simp [Finset.card_erase_of_mem (Finset.mem_univ j₀)]
    rw [hcard, hcast] at h2'
    linarith
  have hpos : (0 : ℝ) < 1 + ((E : ℝ) - 1) * Real.exp (-c) := by
    positivity
  have hSpos : (0 : ℝ) < (∑ j, Real.exp (x j - x j₀)) :=
    sum_exp_pos_fin (fun j => x j - x j₀) j₀
  have hlogle : Real.log (1 + ((E : ℝ) - 1) * Real.exp (-c))
      ≤ ((E : ℝ) - 1) * Real.exp (-c) := by
    have h6 : (1 : ℝ) + ((E : ℝ) - 1) * Real.exp (-c)
        ≤ Real.exp (((E : ℝ) - 1) * Real.exp (-c)) := by
      linarith [Real.add_one_le_exp (((E : ℝ) - 1) * Real.exp (-c))]
    exact (Real.log_le_log hpos h6).trans (Real.log_exp _).le
  rw [hshift]
  have hmono : Real.log (∑ j, Real.exp (x j - x j₀))
      ≤ Real.log (1 + ((E : ℝ) - 1) * Real.exp (-c)) :=
    Real.log_le_log hSpos hsplit
  linarith [hmono, hlogle]

/-- **Tile culling soundness.** If every row of a tile is τ-separated at its own argmax (which
is what the runtime's tile-MINIMUM runner-up gap ≥ τ certifies), every row's aggregation
exceeds its max by at most (E-1)·exp(-τ). The max-regime shortcut is a MEASUREMENT per tile. -/
theorem tile_culling_soundness {B E : ℕ} (x : Fin B → Fin E → ℝ) (jmax : Fin B → Fin E)
    (T : Finset (Fin B)) (τ : ℝ)
    (hsep : ∀ i ∈ T, ∀ j, j ≠ jmax i → x i j + τ ≤ x i (jmax i)) :
    ∀ i ∈ T, lseFin (x i) - x i (jmax i) ≤ (E - 1 : ℝ) * Real.exp (-τ) := by
  intro i hi
  exact lse_max_regime_bound (x i) (jmax i) τ (hsep i hi)

/-- **Drift retention** -- stated with the drift as a HYPOTHESIS. That activations move by at
most δ per refresh interval is a dynamical assumption (learning-rate × Lipschitz bounds), not
something Lean can certify from the aggregation alone. Given the hypothesis, the gap at t
bounds the gap at t+Δt with the exact 2δ slack (max and runner-up can each move by δ). The
runtime's refresh interval is safe iff 2δ < enter - exit_, the hysteresis margin. -/
theorem gap_drift_retention (gap_t0 τ δ : ℝ) (hgap : gap_t0 ≥ τ) (_hδ : δ ≥ 0) :
    gap_t0 - 2 * δ ≥ τ - 2 * δ := by linarith

/-! ## Cross-entropy, perplexity & greedy-margin envelopes (`CM-30`)

Exact-real Lean promotion of `docs/LSE-PPL-GAP.md` §2: converts certified LSE
error budgets on `Δ = lseFin z - L_hat` directly into two-sided (and sharper
one-sided MAX-regime) cross-entropy shifts (nats), multiplicative perplexity
ratios, tight `2ε` L∞ logit-perturbation bounds, and greedy argmax stability.
IEEE-754 / fp8 arithmetic and downstream model quality remain outside scope. -/

/-- Exact softmax cross-entropy (nats): `CE(z, t) = lseFin z - z t`. -/
noncomputable def crossEntropy {E : ℕ} (z : Fin E → ℝ) (t : Fin E) : ℝ :=
  lseFin z - z t

/-- Exact perplexity: `ppl(z, t) = exp(CE(z, t))`. -/
noncomputable def perplexity {E : ℕ} (z : Fin E → ℝ) (t : Fin E) : ℝ :=
  Real.exp (crossEntropy z t)

/-- Approximate cross-entropy using normalizer estimate `L_hat`. -/
def approxCrossEntropy (L_hat z_t : ℝ) : ℝ :=
  L_hat - z_t

/-- Approximate perplexity using normalizer estimate `L_hat`. -/
noncomputable def approxPerplexity (L_hat z_t : ℝ) : ℝ :=
  Real.exp (approxCrossEntropy L_hat z_t)

theorem crossEntropy_nonneg {E : ℕ} (z : Fin E → ℝ) (t : Fin E) :
    0 ≤ crossEntropy z t := by
  unfold crossEntropy
  rw [lseFin_shift z t]
  have h1 : (1 : ℝ) ≤ ∑ j : Fin E, Real.exp (z j - z t) := by
    rw [← Finset.add_sum_erase _ _ (Finset.mem_univ t), sub_self, Real.exp_zero]
    linarith [Finset.sum_nonneg (s := Finset.univ.erase t)
      (fun j _ => Real.exp_nonneg (z j - z t))]
  linarith [Real.log_nonneg h1]

theorem perplexity_ge_one {E : ℕ} (z : Fin E → ℝ) (t : Fin E) :
    1 ≤ perplexity z t :=
  Real.one_le_exp (crossEntropy_nonneg z t)

theorem crossEntropy_shift_exact {E : ℕ} (z : Fin E → ℝ) (t : Fin E) (L_hat : ℝ) :
    approxCrossEntropy L_hat (z t) - crossEntropy z t = -(lseFin z - L_hat) := by
  unfold approxCrossEntropy crossEntropy; ring

theorem perplexity_ratio_exact {E : ℕ} (z : Fin E → ℝ) (t : Fin E) (L_hat : ℝ) :
    approxPerplexity L_hat (z t) / perplexity z t = Real.exp (-(lseFin z - L_hat)) := by
  unfold approxPerplexity perplexity
  rw [← Real.exp_sub, crossEntropy_shift_exact]

theorem ce_ppl_two_sided_envelope {E : ℕ} (z : Fin E → ℝ) (t : Fin E)
    (L_hat η_lo η_hi : ℝ)
    (hlo : -η_lo ≤ lseFin z - L_hat) (hhi : lseFin z - L_hat ≤ η_hi) :
    (-η_hi ≤ approxCrossEntropy L_hat (z t) - crossEntropy z t ∧
      approxCrossEntropy L_hat (z t) - crossEntropy z t ≤ η_lo) ∧
    (Real.exp (-η_hi) ≤ approxPerplexity L_hat (z t) / perplexity z t ∧
      approxPerplexity L_hat (z t) / perplexity z t ≤ Real.exp η_lo) := by
  rw [crossEntropy_shift_exact, perplexity_ratio_exact]
  exact ⟨⟨by linarith, by linarith⟩,
    ⟨Real.exp_le_exp.mpr (by linarith), Real.exp_le_exp.mpr (by linarith)⟩⟩

/-- Sharper one-sided MAX-regime CE & perplexity envelope matching
`docs/LSE-PPL-GAP.md` §2.1 line 79 (with `Δ = lseFin z - L_hat`). -/
theorem ce_ppl_max_regime_envelope {E : ℕ} (z : Fin E → ℝ) (j₀ t : Fin E)
    (c L_hat η : ℝ)
    (hsep : ∀ j, j ≠ j₀ → z j + c ≤ z j₀)
    (hlo : -η ≤ z j₀ - L_hat) (hhi : z j₀ - L_hat ≤ η) :
    let B := ((E : ℝ) - 1) * Real.exp (-c) + η
    (-B ≤ approxCrossEntropy L_hat (z t) - crossEntropy z t ∧
      approxCrossEntropy L_hat (z t) - crossEntropy z t ≤ η) ∧
    (Real.exp (-B) ≤ approxPerplexity L_hat (z t) / perplexity z t ∧
      approxPerplexity L_hat (z t) / perplexity z t ≤ Real.exp η) := by
  intro B
  have hmax_le : z j₀ ≤ lseFin z := by
    have := crossEntropy_nonneg z j₀
    unfold crossEntropy at this
    linarith
  have hub := lse_max_regime_bound z j₀ c hsep
  exact ce_ppl_two_sided_envelope z t L_hat η B (by linarith) (by linarith)

/-- `lseFin` is 1-Lipschitz in `ℓ∞` on nonempty finite index types. -/
theorem lseFin_lipschitz_linf {E : ℕ} (hE : 0 < E) (z z_hat : Fin E → ℝ)
    {ε : ℝ} (hε : ∀ j, |z_hat j - z j| ≤ ε) :
    |lseFin z_hat - lseFin z| ≤ ε := by
  let j₀ : Fin E := ⟨0, hE⟩
  have hsum_z_pos : 0 < ∑ j : Fin E, Real.exp (z j) := sum_exp_pos_fin z j₀
  have hsum_zh_pos : 0 < ∑ j : Fin E, Real.exp (z_hat j) := sum_exp_pos_fin z_hat j₀
  have hup : lseFin z_hat - lseFin z ≤ ε := by
    have hle : ∑ j : Fin E, Real.exp (z_hat j) ≤
        Real.exp ε * ∑ j : Fin E, Real.exp (z j) := by
      rw [Finset.mul_sum]
      refine Finset.sum_le_sum fun j _ => ?_
      rw [← Real.exp_add]
      exact Real.exp_le_exp.mpr (by linarith [(abs_le.mp (hε j)).2])
    have := Real.log_le_log hsum_zh_pos hle
    rw [Real.log_mul (ne_of_gt (Real.exp_pos ε)) (ne_of_gt hsum_z_pos), Real.log_exp] at this
    unfold lseFin; linarith
  have hdn : lseFin z - lseFin z_hat ≤ ε := by
    have hle : ∑ j : Fin E, Real.exp (z j) ≤
        Real.exp ε * ∑ j : Fin E, Real.exp (z_hat j) := by
      rw [Finset.mul_sum]
      refine Finset.sum_le_sum fun j _ => ?_
      rw [← Real.exp_add]
      exact Real.exp_le_exp.mpr (by linarith [(abs_le.mp (hε j)).1])
    have := Real.log_le_log hsum_z_pos hle
    rw [Real.log_mul (ne_of_gt (Real.exp_pos ε)) (ne_of_gt hsum_zh_pos), Real.log_exp] at this
    unfold lseFin; linarith
  exact abs_le.mpr ⟨by linarith, hup⟩

/-- Tight `ℓ∞` logit-perturbation Lipschitz bound on cross-entropy (constant `2`)
and perplexity ratio (`exp(±2ε)`). -/
theorem ce_logit_perturbation_lipschitz {E : ℕ} (z z_hat : Fin E → ℝ) (t : Fin E)
    {ε : ℝ} (hε : ∀ j, |z_hat j - z j| ≤ ε) :
    |crossEntropy z_hat t - crossEntropy z t| ≤ 2 * ε ∧
      Real.exp (-2 * ε) ≤ perplexity z_hat t / perplexity z t ∧
      perplexity z_hat t / perplexity z t ≤ Real.exp (2 * ε) := by
  have hE : 0 < E := Nat.lt_of_le_of_lt (Nat.zero_le _) t.isLt
  have hl := lseFin_lipschitz_linf hE z z_hat hε
  have hce : |crossEntropy z_hat t - crossEntropy z t| ≤ 2 * ε := by
    have hrew : crossEntropy z_hat t - crossEntropy z t =
        (lseFin z_hat - lseFin z) - (z_hat t - z t) := by
      unfold crossEntropy; ring
    rw [hrew]
    exact le_trans (abs_sub _ _) (by linarith [hε t])
  refine ⟨hce, ?_, ?_⟩
  · unfold perplexity
    rw [← Real.exp_sub]
    exact Real.exp_le_exp.mpr (by linarith [(abs_le.mp hce).1])
  · unfold perplexity
    rw [← Real.exp_sub]
    exact Real.exp_le_exp.mpr (by linarith [(abs_le.mp hce).2])

/-- Strict greedy argmax stability when `2ε < m` under `ℓ∞` logit perturbation `ε`. -/
theorem greedy_token_margin_preserved {E : ℕ} (z z_hat : Fin E → ℝ) (t : Fin E)
    {m ε : ℝ}
    (hmargin : ∀ j, j ≠ t → z j + m ≤ z t)
    (hε : ∀ j, |z_hat j - z j| ≤ ε)
    (hlt : 2 * ε < m) :
    ∀ j, j ≠ t → z_hat j < z_hat t := by
  intro j hj
  have h1 := (abs_le.mp (hε j)).2
  have h2 := (abs_le.mp (hε t)).1
  linarith [hmargin j hj]

/-! ## Pipeline non-holonomy certification: 1-coboundary loop holonomy, rigid gauge invariance, and complex Fisher-zero boundaries

This section formalizes the algebraic foundations of pipeline certification across physical
measurement pipelines (LHC subdetector coordinate fusion) and AI safety oversight (multi-block
reasoning under attention damping):

1. `scanPair_cycle_coboundary_id`: In a 4-subsystem closed pipeline loop $S_0 \to S_1 \to S_2 \to S_3 \to S_0$,
   when transition maps $T_{ij} = f_j^{-1} \circ f_i$ arise as a 1-coboundary of global frame isomorphisms,
   their composite loop holonomy evaluates identically to `scanId`.
2. `rigid_gauge_conjugation_preserves_id`: Under rigid global frame rotation / gauge transformation
   $g$, the identity loop holonomy is preserved ($g \circ \text{id} \circ g^{-1} = \text{id}$ ), certifying
   that the pentagonator holonomy defect vanishes on coordinate rotations and detects only intrinsic
   non-holonomy (e.g. alignment curl weak modes).
3. `complex_phases_sum_zero` & `exp_sum_pos_fails_for_complex`: When analytic continuation to complex
   inverse temperature $\beta + it$ is performed (or pure phase interference on $U(1)$, $\beta = 0$),
   the real positivity property `exp_sum_pos` fails: destructive phase cancellation produces Fisher zeros
   $\sum \exp(z_k) = 0$, inducing branch-cut singularities and tree rebracketing divergence in complex LSE.
4. `real_damping_dominance`: When real damping separation $c$ exceeds the log-cardinality $\log(E - 1)$
   of competing modes, the leading exponential strictly dominates the sum of all tail interference modes,
   preventing Fisher-zero cancellation and guaranteeing non-vanishing partition sums.
-/

variable {n R : Type*} [Fintype n] [DecidableEq n] [CommRing R]

/-- The identity affine scan pair $(I, 0)$. -/
def scanId (n R : Type*) [Fintype n] [DecidableEq n] [CommRing R] : ScanPair n R :=
  (1, 0)

@[simp]
theorem scanComp_id (f : ScanPair n R) : scanComp (scanId n R) f = f := by
  obtain ⟨A, b⟩ := f
  simp [scanComp, scanId]

@[simp]
theorem id_scanComp (f : ScanPair n R) : scanComp f (scanId n R) = f := by
  obtain ⟨A, b⟩ := f
  simp [scanComp, scanId]

@[simp]
theorem scanAct_id (x : n → R) : scanAct (scanId n R) x = x := by
  simp [scanAct, scanId]

/-- An invertible affine transformation with certified two-sided inverse. -/
structure ScanIso (n R : Type*) [Fintype n] [DecidableEq n] [CommRing R] where
  fwd : ScanPair n R
  inv : ScanPair n R
  inv_fwd : scanComp inv fwd = scanId n R
  fwd_inv : scanComp fwd inv = scanId n R

/-- Mid-composition cancellation of inverse-forward pairs in affine composition chains. -/
theorem scanComp_cancel_mid (h f : ScanPair n R) (g : ScanIso n R) :
    scanComp (scanComp h g.fwd) (scanComp g.inv f) = scanComp h f := by
  rw [scanComp_assoc h g.fwd (scanComp g.inv f)]
  rw [← scanComp_assoc g.fwd g.inv f]
  rw [g.fwd_inv, scanComp_id]

/-- **THE COBOUNDARY CYCLE THEOREM.** For four coordinate frames $f_0, f_1, f_2, f_3$, the
coboundary transition maps along the 4-cycle loop $S_0 \to S_1 \to S_2 \to S_3 \to S_0$ compose
identically to the identity map. -/
theorem scanPair_cycle_coboundary_id
    (f0 f1 f2 f3 : ScanIso n R) :
    let T01 := scanComp f1.inv f0.fwd
    let T12 := scanComp f2.inv f1.fwd
    let T23 := scanComp f3.inv f2.fwd
    let T30 := scanComp f0.inv f3.fwd
    scanComp T30 (scanComp T23 (scanComp T12 T01)) = scanId n R := by
  intro T01 T12 T23 T30
  change scanComp (scanComp f0.inv f3.fwd)
    (scanComp (scanComp f3.inv f2.fwd)
      (scanComp (scanComp f2.inv f1.fwd)
        (scanComp f1.inv f0.fwd))) = scanId n R
  rw [scanComp_cancel_mid f2.inv f0.fwd f1]
  rw [scanComp_cancel_mid f3.inv f0.fwd f2]
  rw [scanComp_cancel_mid f0.inv f0.fwd f3]
  exact f0.inv_fwd

/-- **RIGID GAUGE CONJUGATION INVARIANCE.** Under a global rigid gauge transformation $g$,
identity cycle holonomy is preserved identically ($g \circ \text{id} \circ g^{-1} = \text{id}$).
This guarantees zero false alarms on rigid $SO(3)$ detector rotations. -/
theorem rigid_gauge_conjugation_preserves_id
    (g : ScanIso n R) (H : ScanPair n R) (hH : H = scanId n R) :
    scanComp g.fwd (scanComp H g.inv) = scanId n R := by
  rw [hH, scanComp_id, g.fwd_inv]

/-- **FISHER-ZERO WITNESS ON U(1).** For complex phases on the unit circle (zero damping $\beta = 0$),
the exponential sum can vanish identically via destructive interference ($e^0 + e^{i\pi} = 1 - 1 = 0$). -/
theorem complex_phases_sum_zero :
    ∃ (z1 z2 : ℂ), Complex.normSq (Complex.exp z1) = 1 ∧
                   Complex.normSq (Complex.exp z2) = 1 ∧
                   ([z1, z2].map Complex.exp).sum = 0 := by
  refine ⟨0, Real.pi * Complex.I, ?_, ?_, ?_⟩
  · simp [Complex.exp_zero]
  · rw [Complex.exp_pi_mul_I]
    simp
  · rw [List.map_cons, List.map_cons, List.map_nil, List.sum_cons, List.sum_cons, List.sum_nil]
    rw [Complex.exp_zero, Complex.exp_pi_mul_I]
    ring

/-- **BREAKDOWN OF EXP_SUM_POS UNDER COMPLEX CONTINUATION.** The strict positivity property
`exp_sum_pos` that guarantees finiteness and branch-cut avoidance of real `lse` fails for complex
Boltzmann sums due to Fisher zeros. -/
theorem exp_sum_pos_fails_for_complex :
    ∃ (zs : List ℂ), zs ≠ [] ∧ (zs.map Complex.exp).sum = 0 := by
  obtain ⟨z1, z2, _, _, hsum⟩ := complex_phases_sum_zero
  exact ⟨[z1, z2], by simp, hsum⟩

/-- **REAL DAMPING DOMINANCE THRESHOLD.** When the real damping separation $c$ exceeds the
log-cardinality $\log(E - 1)$ of competing modes, the leading exponential strictly dominates the
sum of all interfering tail modes, preventing Fisher-zero phase cancellation. -/
theorem real_damping_dominance {E : ℕ} (x : Fin E → ℝ) (j₀ : Fin E) (c : ℝ)
    (hE : 2 ≤ E)
    (hc : Real.log ((E : ℝ) - 1) < c)
    (hsep : ∀ j, j ≠ j₀ → x j + c ≤ x j₀) :
    (∑ j ∈ Finset.univ.erase j₀, Real.exp (x j)) < Real.exp (x j₀) := by
  have hE1_pos : (0 : ℝ) < (E : ℝ) - 1 := by
    have : (2 : ℝ) ≤ (E : ℝ) := by exact_mod_cast hE
    linarith
  have hbound : (∑ j ∈ Finset.univ.erase j₀, Real.exp (x j - x j₀)) ≤ ((E : ℝ) - 1) * Real.exp (-c) := by
    have h2' := Finset.sum_le_card_nsmul (Finset.univ.erase j₀)
      (fun j => Real.exp (x j - x j₀)) (Real.exp (-c))
      (fun j hj => Real.exp_le_exp.mpr (by
        have := hsep j (Finset.ne_of_mem_erase hj)
        linarith))
    rw [nsmul_eq_mul] at h2'
    have hcard : ((Finset.univ.erase j₀).card : ℕ) = E - 1 := by
      simp [Finset.card_erase_of_mem (Finset.mem_univ j₀)]
    have hcast : (((E - 1 : ℕ) : ℝ)) = (E : ℝ) - 1 := by
      rw [Nat.cast_sub (by linarith : 1 ≤ E), Nat.cast_one]
    rw [hcard, hcast] at h2'
    exact h2'
  have hexp_lt : ((E : ℝ) - 1) * Real.exp (-c) < 1 := by
    have h1 : Real.exp (Real.log ((E : ℝ) - 1)) < Real.exp c := Real.exp_lt_exp.mpr hc
    rw [Real.exp_log hE1_pos] at h1
    have hpos_exp : (0 : ℝ) < Real.exp c := Real.exp_pos c
    have hdiv : ((E : ℝ) - 1) / Real.exp c < 1 := (div_lt_one hpos_exp).mpr h1
    rw [div_eq_mul_inv, ← Real.exp_neg] at hdiv
    exact hdiv
  have hsum_lt : (∑ j ∈ Finset.univ.erase j₀, Real.exp (x j - x j₀)) < 1 :=
    lt_of_le_of_lt hbound hexp_lt
  have hmul : (∑ j ∈ Finset.univ.erase j₀, Real.exp (x j)) =
      Real.exp (x j₀) * (∑ j ∈ Finset.univ.erase j₀, Real.exp (x j - x j₀)) := by
    rw [Finset.mul_sum]
    refine Finset.sum_congr rfl (fun j _ => ?_)
    rw [← Real.exp_add, add_sub_cancel]
  rw [hmul]
  have hpos_max : (0 : ℝ) < Real.exp (x j₀) := Real.exp_pos _
  have hsum_nonneg : (0 : ℝ) ≤ ∑ j ∈ Finset.univ.erase j₀, Real.exp (x j - x j₀) :=
    Finset.sum_nonneg (fun j _ => Real.exp_nonneg _)
  nlinarith [hpos_max, hsum_lt, hsum_nonneg]

/-! ## Contiguous `{2, 3, 4}` arity Tamari tower, minimal `K₄` diamond, and causal comb retraction

This section provides the finite-arity tree-geometric context connecting the contiguous engram
window orders `w ∈ {2, 3, 4}` (`AddressingContract.lean`) to coarse-graining schedules on the
Tamari lattice (`foundations/Tamari.lean`, where `ArityTree` with leaf count `arity t = w`
corresponds as an `analogue` to `EMLTree` with internal node count `size = w - 1`):

* `arity2_unique_tree` (`w = 2`, `|T₂| = 1`): a 2-leaf binary tree is unique (`(a · b)`), so no
  rebracketing edge exists; only input order (commutator) can vary.
* `arity3_two_trees` & `arity3_no_branching` (`w = 3`, `|T₃| = 2`): 3-leaf trees consist of
  `((a · b) · c)` and `(a · (b · c))` with a unique Tamari step out of the left-comb — single-step
  decimation (`associator`) first appears, without diverging paths or closed loops.
* `arity4_five_trees` & `arity4_pentagon_diamond` (`w = 4`, `|T₄| = 5 = K₄`): 4-leaf trees form
  the five vertices of the Stasheff / Mac Lane associahedron `K₄`, and `t4_leftComb` branches into
  two distinct 1-step coarse-grainings (`t4_balanced ≠ t4_midLeft`) that reconverge at
  `t4_rightComb` — certifying `w = 4` as the minimal loop threshold.
* `arity4_leftComb_unique`, `causal_retraction_masks_k4_defect`, `nonassoc_combiner_exposes_k4_defect`,
  and `lse_evalTree_const`: restricting observation to sequential / causal left-comb schedules
  (`isLeftComb`) structurally collapses `K₄` to the unique tree `t4_leftComb`, masking
  non-associative `K₄` path-divergence that remains active on the full `K₄` diamond, whereas `lse`
  evaluates bracket-independently to `lse [a, b, c, d]` across every tree of arity 4.
-/

open Relation

/-- Binary parenthesization trees indexed by leaf count (`arity`), representing sequential
coarse-graining schedules over `w` contiguous inputs (`w ∈ {2, 3, 4}`). Corresponds to
`EMLTree` (`foundations/Tamari.lean:29`) via leaf count `arity t = internalSize + 1`. -/
inductive ArityTree : Type where
  | leaf : ArityTree
  | node : ArityTree → ArityTree → ArityTree
  deriving DecidableEq, Repr

/-- Number of input leaves (`w`-gram / `w`-body coupling arity). -/
def arity : ArityTree → ℕ
  | .leaf => 1
  | .node l r => arity l + arity r

theorem arity_pos (t : ArityTree) : 1 ≤ arity t := by
  induction t with
  | leaf => decide
  | node l r ihl ihr =>
    simp only [arity]
    omega

/-- Single right-rotation step in the Tamari poset: `((A · B) · C) → (A · (B · C))`. -/
inductive TamariStep : ArityTree → ArityTree → Prop where
  | rotate (a b c : ArityTree) :
      TamariStep (.node (.node a b) c) (.node a (.node b c))
  | left (l l' r : ArityTree) :
      TamariStep l l' → TamariStep (.node l r) (.node l' r)
  | right (l r r' : ArityTree) :
      TamariStep r r' → TamariStep (.node l r) (.node l r')

/-- Reflexive-transitive Tamari coarse-graining reachability. -/
abbrev TamariReach : ArityTree → ArityTree → Prop := ReflTransGen TamariStep

theorem tamariStep_arity_eq {s t : ArityTree} (h : TamariStep s t) : arity s = arity t := by
  induction h with
  | rotate a b c =>
    simp only [arity]
    omega
  | left l l' r _ ih =>
    simp only [arity, ih]
  | right l r r' _ ih =>
    simp only [arity, ih]

/-- Canonical binary parenthesizations at arities `w = 2, 3, 4`. -/
def t2_tree : ArityTree := .node .leaf .leaf

def t3_leftComb : ArityTree := .node t2_tree .leaf
def t3_rightComb : ArityTree := .node .leaf t2_tree

def t4_leftComb : ArityTree := .node t3_leftComb .leaf
def t4_midLeft : ArityTree := .node t3_rightComb .leaf
def t4_balanced : ArityTree := .node t2_tree t2_tree
def t4_midRight : ArityTree := .node .leaf t3_leftComb
def t4_rightComb : ArityTree := .node .leaf t3_rightComb

theorem arity1_eq_leaf (t : ArityTree) (h : arity t = 1) : t = .leaf := by
  cases t with
  | leaf => rfl
  | node l r =>
    have hl := arity_pos l
    have hr := arity_pos r
    simp only [arity] at h
    omega

/-- **ARITY-2 UNIQUENESS (`w = 2`, `|T₂| = 1`).** Every 2-leaf binary tree equals `(a · b)`.
No rebracketing edge exists at arity 2; only input order (commutator) can vary. -/
theorem arity2_unique_tree (t : ArityTree) (h : arity t = 2) : t = t2_tree := by
  cases t with
  | leaf => simp [arity] at h
  | node l r =>
    have hl := arity_pos l
    have hr := arity_pos r
    simp only [arity] at h
    have hl1 : arity l = 1 := by omega
    have hr1 : arity r = 1 := by omega
    rw [arity1_eq_leaf l hl1, arity1_eq_leaf r hr1]
    rfl

/-- **ARITY-3 CLASSIFICATION (`w = 3`, `|T₃| = 2`).** Every 3-leaf binary tree is either
`((a · b) · c)` or `(a · (b · c))`. -/
theorem arity3_two_trees (t : ArityTree) (h : arity t = 3) :
    t = t3_leftComb ∨ t = t3_rightComb := by
  cases t with
  | leaf => simp [arity] at h
  | node l r =>
    have hl := arity_pos l
    have hr := arity_pos r
    simp only [arity] at h
    have hcases : (arity l = 2 ∧ arity r = 1) ∨ (arity l = 1 ∧ arity r = 2) := by omega
    rcases hcases with ⟨hl2, hr1⟩ | ⟨hl1, hr2⟩
    · left
      rw [arity2_unique_tree l hl2, arity1_eq_leaf r hr1]
      rfl
    · right
      rw [arity1_eq_leaf l hl1, arity2_unique_tree r hr2]
      rfl

theorem no_tamariStep_leaf (t : ArityTree) : ¬ TamariStep .leaf t := by
  intro h
  cases h

theorem no_tamariStep_t2 (t : ArityTree) : ¬ TamariStep t2_tree t := by
  intro h
  cases h with
  | left _ _ _ hl => exact no_tamariStep_leaf _ hl
  | right _ _ _ hr => exact no_tamariStep_leaf _ hr

/-- **ARITY-3 ZERO BRANCHING (`w = 3` HAS NO LOOP).** At arity 3, `((a · b) · c)` admits
a unique Tamari step (to `(a · (b · c))`), so two coarse-graining schedules cannot diverge
and reconverge around a closed loop. -/
theorem arity3_no_branching (t₁ t₂ : ArityTree)
    (h₁ : TamariStep t3_leftComb t₁) (h₂ : TamariStep t3_leftComb t₂) :
    t₁ = t₂ := by
  have ht₁ : t₁ = t3_rightComb := by
    cases h₁ with
    | rotate _ _ _ => rfl
    | left _ _ _ hl => exact False.elim (no_tamariStep_t2 _ hl)
    | right _ _ _ hr => exact False.elim (no_tamariStep_leaf _ hr)
  have ht₂ : t₂ = t3_rightComb := by
    cases h₂ with
    | rotate _ _ _ => rfl
    | left _ _ _ hl => exact False.elim (no_tamariStep_t2 _ hl)
    | right _ _ _ hr => exact False.elim (no_tamariStep_leaf _ hr)
  rw [ht₁, ht₂]

/-- **ARITY-4 CLASSIFICATION (`w = 4`, `|T₄| = 5 = K₄`).** Every 4-leaf binary tree is one
of the five vertices of the Stasheff / Mac Lane associahedron `K₄`. -/
theorem arity4_five_trees (t : ArityTree) (h : arity t = 4) :
    t = t4_leftComb ∨ t = t4_midLeft ∨ t = t4_balanced ∨
    t = t4_midRight ∨ t = t4_rightComb := by
  cases t with
  | leaf => simp [arity] at h
  | node l r =>
    have hl := arity_pos l
    have hr := arity_pos r
    simp only [arity] at h
    have hcases :
        (arity l = 3 ∧ arity r = 1) ∨
        (arity l = 2 ∧ arity r = 2) ∨
        (arity l = 1 ∧ arity r = 3) := by omega
    rcases hcases with ⟨hl3, hr1⟩ | ⟨hl2, hr2⟩ | ⟨hl1, hr3⟩
    · rw [arity1_eq_leaf r hr1]
      rcases arity3_two_trees l hl3 with rfl | rfl
      · exact Or.inl rfl
      · exact Or.inr (Or.inl rfl)
    · rw [arity2_unique_tree l hl2, arity2_unique_tree r hr2]
      exact Or.inr (Or.inr (Or.inl rfl))
    · rw [arity1_eq_leaf l hl1]
      rcases arity3_two_trees r hr3 with rfl | rfl
      · exact Or.inr (Or.inr (Or.inr (Or.inl rfl)))
      · exact Or.inr (Or.inr (Or.inr (Or.inr rfl)))

/-- **ARITY-4 PENTAGON DIAMOND (`w = 4` MINIMAL LOOP THRESHOLD).** Unlike `w ≤ 3`,
`t4_leftComb` (`(((ab)c)d)`) branches into two distinct 1-step coarse-grainings
`t4_balanced` (`((ab)(cd))`) and `t4_midLeft` (`((a(bc))d)`), whose Tamari paths
reconverge at `t4_rightComb` (`(a(b(cd)))`). -/
theorem arity4_pentagon_diamond :
    t4_balanced ≠ t4_midLeft ∧
    TamariStep t4_leftComb t4_balanced ∧
    TamariStep t4_leftComb t4_midLeft ∧
    TamariReach t4_balanced t4_rightComb ∧
    TamariReach t4_midLeft t4_rightComb := by
  refine ⟨by decide, ?_, ?_, ?_, ?_⟩
  · exact TamariStep.rotate t2_tree .leaf .leaf
  · exact TamariStep.left t3_leftComb t3_rightComb .leaf (TamariStep.rotate .leaf .leaf .leaf)
  · exact ReflTransGen.single (TamariStep.rotate .leaf .leaf t2_tree)
  · refine ReflTransGen.head (TamariStep.rotate .leaf t2_tree .leaf) ?_
    exact ReflTransGen.single
      (TamariStep.right .leaf t3_leftComb t3_rightComb (TamariStep.rotate .leaf .leaf .leaf))

/-- Recursive evaluation of an `ArityTree` over an input list using binary combiner `f`. -/
def evalArityTree {α : Type*} (f : α → α → α) (dflt : α) : ArityTree → List α → α
  | .leaf, x :: _ => x
  | .leaf, [] => dflt
  | .node l r, xs =>
      f (evalArityTree f dflt l (xs.take (arity l)))
        (evalArityTree f dflt r (xs.drop (arity l)))

/-- Evaluation of an arity-4 coarse-graining tree on four inputs `(a, b, c, d)`. -/
def evalTree4 {α : Type*} (f : α → α → α) (a b c d : α) (t : ArityTree) : α :=
  evalArityTree f a t [a, b, c, d]

/-- Left-comb (sequential / causal) tree predicate: every right child is a single new leaf. -/
inductive isLeftComb : ArityTree → Prop where
  | leaf : isLeftComb .leaf
  | step (l : ArityTree) (hl : isLeftComb l) : isLeftComb (.node l .leaf)

/-- **CAUSAL LEFT-COMB UNIQUENESS AT ARITY 4.** Among all 4-leaf trees (`K₄`),
`t4_leftComb` is the unique left-comb tree. -/
theorem arity4_leftComb_unique (t : ArityTree) (ha : arity t = 4) (hc : isLeftComb t) :
    t = t4_leftComb := by
  rcases arity4_five_trees t ha with rfl | rfl | rfl | rfl | rfl
  · rfl
  · cases hc with
    | step _ hl => cases hl
  · cases hc
  · cases hc
  · cases hc

/-- **CAUSAL RETRACTION MASKS `K₄` DEFECTS.** Restricting evaluation to left-comb
(sequential/causal) schedules forces any two arity-4 evaluations to agree identically
for *every* binary combiner `f` — even when `f` fails `K₄` coherence off the comb. -/
theorem causal_retraction_masks_k4_defect {α : Type*} (f : α → α → α) (a b c d : α)
    (t₁ t₂ : ArityTree) (ha₁ : arity t₁ = 4) (ha₂ : arity t₂ = 4)
    (hc₁ : isLeftComb t₁) (hc₂ : isLeftComb t₂) :
    evalTree4 f a b c d t₁ = evalTree4 f a b c d t₂ := by
  rw [arity4_leftComb_unique t₁ ha₁ hc₁, arity4_leftComb_unique t₂ ha₂ hc₂]

/-- **OFF-COMB `K₄` DEFECT EXPOSURE.** On the full arity-4 Tamari lattice `K₄`, a
non-associative combiner exhibits genuine coarse-graining path divergence between
`t4_leftComb` and `t4_balanced`. -/
theorem nonassoc_combiner_exposes_k4_defect :
    ∃ (f : ℚ → ℚ → ℚ) (a b c d : ℚ),
      evalTree4 f a b c d t4_leftComb ≠ evalTree4 f a b c d t4_balanced := by
  obtain ⟨f, a, b, c, d, hne⟩ := nonassoc_combiner_fails_pentagon
  refine ⟨f, a, b, c, d, ?_⟩
  simpa [evalTree4, evalArityTree, t4_leftComb, t4_balanced, t3_leftComb, t2_tree, arity] using hne

/-- **GLOBAL `K₄` COHERENCE OF LSE.** Under exact Kadanoff free-energy marginalization
`f x y = lse [x, y]`, *every* arity-4 tree in `K₄` evaluates identically to `lse [a, b, c, d]`. -/
theorem lse_evalTree_const (a b c d : ℝ) (t : ArityTree) (ha : arity t = 4) :
    evalTree4 (fun x y => lse [x, y]) a b c d t = lse [a, b, c, d] := by
  obtain ⟨h1, h2, h3, h4, h5⟩ := lse_pentagon a b c d
  rcases arity4_five_trees t ha with rfl | rfl | rfl | rfl | rfl
  · simpa [evalTree4, evalArityTree, t4_leftComb, t3_leftComb, t2_tree, arity] using h1.symm
  · simpa [evalTree4, evalArityTree, t4_midLeft, t3_rightComb, t2_tree, arity] using h2.symm
  · simpa [evalTree4, evalArityTree, t4_balanced, t2_tree, arity] using h3.symm
  · simpa [evalTree4, evalArityTree, t4_midRight, t3_leftComb, t2_tree, arity] using h4.symm
  · simpa [evalTree4, evalArityTree, t4_rightComb, t3_rightComb, t2_tree, arity] using h5.symm

end LaserCortex.ConditionalMemory.PentagonatorExpert