import Mathlib
import LaserCortex.ConditionalMemory.BridgeDither

/-!
# OnlineWrite — Vector-valued `DeltaStore`, writer nullspace invariance, Hedge regret & quantile circuit breaker

Lean-first formalization of the online write, adaptation, and stream-weighting
surfaces in `pleio/reader.py` (`DeltaStore`, `DualChannelOverlay`),
`pleio/adaptive.py` (`OnlineWriteAdapter`, `ReflexCircuitBreaker`,
`commit_online_step`), and `pleio/platonic_wta.py` (`HedgeStreamWeighter`):

1. **Vector-valued `DeltaStore` transactional algebra & snapshot rollback (`CM-58`):**
   `vecDelta_wellFormed_applyBatch`, `vecDelta_commit_append`,
   `vecDelta_commit_perm`, `vecDelta_commit_isolation`,
   `vecDelta_count_monotone`, `vecDelta_gate_closed_noop`,
   `vecDelta_snapshot_rollback_exact`, `vecDelta_overlay_read_linear`.
2. **Writer-side bridge nullspace invariance & minimum-norm write projection (`CM-59`):**
   `bridge_writer_kernel_invariance`, `writer_orthog_decomp_norm_minimal`,
   `writer_rowspace_norm_minimal`, `writer_svd_tail_zero_invariance`.
3. **Hedge / MWU stream weighting regret bounds (`CM-60`):**
   `hedgeWeights_pos`, `hedgeWeights_sum_one`, `hedge_step_eq_cumulative`,
   `exp_neg_mul_le_linear`, `one_sub_exp_neg_ge`, `hedge_regret_exact`,
   `hedge_regret_bound`, `hedge_regret_optimal_eta`, `hedge_min_weight_simplex`.
4. **Empirical `method="higher"` quantile circuit-breaker bounds (`CM-61`):**
   `quantileHigherIdx_eq_sub_floor`, `sorted_gt_iff_ge_count_le`,
   `quantile_higher_insample_fpr_le`, `quantile_higher_exchangeable_fpr_bound`,
   `quantile_higher_perm_fpr_eq_index_fpr`.

All theorems are proved cleanly over exact reals / finite sets with zero
sorries and zero compiler-trust axioms (standard three axioms only:
`propext`, `Classical.choice`, `Quot.sound`).

## Honest boundaries (Hypothesized / Not formalized)

- **§1 (`CM-58`, `DeltaStore`):** Models exact-real additive vector bags with
  `WellFormed` (`count r = 0 → delta r = 0`) matching `read_rows` masking
  (`pleio/reader.py:3044-3054`). Branching `order_tags` (`reader.py:2900-2932`),
  sparse slot recycling (`_free_slots`), `store_id` guards, `threading.Lock`,
  `scale = 0` count-increment vs `gate ≤ 0` no-op (`reader.py:3001-3021` vs
  `3423-3424`), dtype casting, and fp64→fp32 canonical byte-sort
  (`reader.py:3005`) remain outside this module.
- **§2 (`CM-59`, writer nullspace):** Per-head `ker(W_h)` invisibility assumes
  disjoint-head tables (shared rows require `⋂_{h reaching r} ker(W_h)`), and
  full invisibility across the RMS key gate requires `ker(W_K) ∩ ker(W_V)`.
- **§3 (`CM-60`, Hedge / MWU):** `hedge_regret_bound` and
  `hedge_regret_optimal_eta` hold for ALL `η > 0` on fixed stream sets with
  `min_weight = 0`. `hedge_min_weight_simplex` bounds *one-step* mix overhead
  `≤ N μ`; coupled multi-step `min_weight > 0` feedback (Fixed-Share dynamics),
  dynamic `register_stream` mid-run (including the runtime `n * min_weight > 1`
  edge case), FP64 `total <= 0.0` reset fallback, and `_t0_source_weights`
  clamping remain outside this module.
- **§4 (`CM-61`, `ReflexCircuitBreaker`):** `method="higher"` hits the upper
  envelope `α + (1 - 2α)/(n + 1)` whenever `α(n - 1) ∈ ℤ` at *arbitrarily large*
  `n` (e.g., `α = 0.05, n = 21 → 2/22`, `n = 101 → 6/102`), contrasting with
  fail-closed `FirewallDominance.conformal_fpr_le_alpha`. Certifies *per-sample*
  FPR only: `ReflexCircuitBreaker.evaluate` (`adaptive.py:484`) triggers on
  `max_prob > threshold` across an entire batch, inflating trigger rate up to
  `m×` without union-bound correction. FP64 `1.0 - fpr_target` rounding inside
  `np.quantile` (`adaptive.py:466`) also remains outside this module.

Register: `engram-lse/docs/CLAIMS.md` (`CM-58`–`CM-61`).
-/

namespace LaserCortex.ConditionalMemory.OnlineWrite

open scoped BigOperators Matrix
open LaserCortex.ConditionalMemory.BridgeDither

/-! ### 1. Vector-Valued `DeltaStore` Transactional Algebra & Snapshot Rollback (`CM-58`) -/

structure VecDeltaState (Row E : Type*) where
  count : Row → ℕ
  delta : Row → E

section VecDelta

variable {Row E : Type*} [DecidableEq Row] [AddCommGroup E] [Module ℝ E]

/-- Matches `DeltaStore.read_rows` masking (`counts > 0`, `pleio/reader.py:3044-3054`). -/
def VecDeltaState.WellFormed (s : VecDeltaState Row E) : Prop :=
  ∀ r : Row, s.count r = 0 → s.delta r = 0

/-- Single-entry commit: increments `count e.1` by `1` and adds `scale • e.2` to `delta e.1`. -/
def applyEntry (s : VecDeltaState Row E) (scale : ℝ) (e : Row × E) : VecDeltaState Row E where
  count r := if r = e.1 then s.count r + 1 else s.count r
  delta r := if r = e.1 then s.delta r + scale • e.2 else s.delta r

/-- Atomic batch commit over a list of `(row, vector)` entries. -/
def applyBatch (s : VecDeltaState Row E) (entries : List (Row × E)) (scale : ℝ) :
    VecDeltaState Row E :=
  entries.foldl (fun st e => applyEntry st scale e) s

/-- Gated commit: no-op when `gate ≤ 0`; otherwise commits with effective scale `gate * scale`
(specializing to `adaptive.py:725` at `scale = 1` and `reader.py:3425` in general). -/
noncomputable def gatedCommit (s : VecDeltaState Row E) (entries : List (Row × E)) (gate scale : ℝ) :
    VecDeltaState Row E :=
  if gate ≤ 0 then s else applyBatch s entries (gate * scale)

/-- Exact per-key snapshot over finite key set `K` (`DeltaStore.snapshot_keys`). -/
def snapshotKeys (s : VecDeltaState Row E) (K : Finset Row) (r : Row) : Option (ℕ × E) :=
  if r ∈ K then some (s.count r, s.delta r) else none

/-- Exact state restoration without floating-point subtraction (`DeltaStore.restore_snapshot`). -/
def restoreSnapshot (s' : VecDeltaState Row E) (snap : Row → Option (ℕ × E)) :
    VecDeltaState Row E where
  count r := match snap r with | some (c, _) => c | none => s'.count r
  delta r := match snap r with | some (_, v) => v | none => s'.delta r

private theorem vecDelta_wellFormed_applyEntry (s : VecDeltaState Row E) (scale : ℝ)
    (e : Row × E) (hs : s.WellFormed) : (applyEntry s scale e).WellFormed := by
  intro r hr
  dsimp [applyEntry] at hr ⊢
  by_cases hre : r = e.1
  · simp [hre] at hr
  · simp only [hre, ↓reduceIte] at hr ⊢
    exact hs r hr

theorem vecDelta_wellFormed_applyBatch (s : VecDeltaState Row E) (entries : List (Row × E))
    (scale : ℝ) (hs : s.WellFormed) : (applyBatch s entries scale).WellFormed := by
  unfold applyBatch
  induction entries generalizing s with
  | nil => exact hs
  | cons e es ih =>
      exact ih (applyEntry s scale e) (vecDelta_wellFormed_applyEntry s scale e hs)

/-- Batch atomicity: sequential commits compose identically to a single concatenated commit. -/
theorem vecDelta_commit_append (s : VecDeltaState Row E) (b₁ b₂ : List (Row × E)) (scale : ℝ) :
    applyBatch (applyBatch s b₁ scale) b₂ scale = applyBatch s (b₁ ++ b₂) scale := by
  simp [applyBatch, List.foldl_append]

private theorem applyEntry_comm (s : VecDeltaState Row E) (scale : ℝ) (e₁ e₂ : Row × E) :
    applyEntry (applyEntry s scale e₁) scale e₂ =
      applyEntry (applyEntry s scale e₂) scale e₁ := by
  cases s with
  | mk cnt del =>
      dsimp [applyEntry]
      congr 1
      · funext r
        by_cases h1 : r = e₁.1 <;> by_cases h2 : r = e₂.1 <;> simp [h1, h2] <;> split_ifs <;> omega
      · funext r
        by_cases h1 : r = e₁.1 <;> by_cases h2 : r = e₂.1 <;> simp [h1, h2] <;> split_ifs <;> abel

/-- Exact-real permutation invariance of vector batch commits (`writes_perm` lift). -/
theorem vecDelta_commit_perm (s : VecDeltaState Row E) {b₁ b₂ : List (Row × E)}
    (scale : ℝ) (hp : b₁.Perm b₂) :
    applyBatch s b₁ scale = applyBatch s b₂ scale := by
  unfold applyBatch
  induction hp generalizing s with
  | nil => rfl
  | cons x _ ih =>
      simp only [List.foldl_cons]
      exact ih (applyEntry s scale x)
  | swap x y l =>
      simp only [List.foldl_cons]
      rw [applyEntry_comm]
  | trans _ _ ih1 ih2 =>
      exact (ih1 s).trans (ih2 s)

/-- Isolation: keys absent from `entries` are strictly untouched. -/
theorem vecDelta_commit_isolation (s : VecDeltaState Row E) (entries : List (Row × E))
    (scale : ℝ) (r : Row) (hr : ∀ e ∈ entries, e.1 ≠ r) :
    (applyBatch s entries scale).count r = s.count r ∧
      (applyBatch s entries scale).delta r = s.delta r := by
  unfold applyBatch
  induction entries generalizing s with
  | nil => exact ⟨rfl, rfl⟩
  | cons e es ih =>
      have hne : r ≠ e.1 := (hr e List.mem_cons_self).symm
      have ih' := ih (applyEntry s scale e) (fun x hx => hr x (List.mem_cons_of_mem e hx))
      dsimp only [List.foldl_cons]
      exact ⟨ih'.1.trans (by simp [applyEntry, hne]), ih'.2.trans (by simp [applyEntry, hne])⟩

/-- Count monotonicity for `applyBatch` / `gatedCommit` (does NOT apply to `restoreSnapshot`). -/
theorem vecDelta_count_monotone (s : VecDeltaState Row E) (entries : List (Row × E))
    (scale : ℝ) (r : Row) :
    s.count r ≤ (applyBatch s entries scale).count r := by
  unfold applyBatch
  induction entries generalizing s with
  | nil => exact le_refl _
  | cons e es ih =>
      have hstep : s.count r ≤ (applyEntry s scale e).count r := by
        dsimp [applyEntry]
        split_ifs <;> omega
      exact le_trans hstep (ih (applyEntry s scale e))

/-- Closed commit gate (`gate ≤ 0`) is an exact no-op. -/
theorem vecDelta_gate_closed_noop (s : VecDeltaState Row E) (entries : List (Row × E))
    {gate : ℝ} (scale : ℝ) (hg : gate ≤ 0) :
    gatedCommit s entries gate scale = s := by
  simp [gatedCommit, hg]

/-- Exact pre-commit snapshot rollback without subtraction when all written keys lie in `K`. -/
theorem vecDelta_snapshot_rollback_exact (s : VecDeltaState Row E) (entries : List (Row × E))
    (scale : ℝ) (K : Finset Row) (hK : ∀ e ∈ entries, e.1 ∈ K) :
    restoreSnapshot (applyBatch s entries scale) (snapshotKeys s K) = s := by
  cases s with
  | mk cnt del =>
      dsimp [restoreSnapshot, snapshotKeys]
      congr 1
      · funext r
        by_cases hr : r ∈ K
        · simp [hr]
        · simp only [hr, ↓reduceIte]
          exact (vecDelta_commit_isolation ⟨cnt, del⟩ entries scale r
            (fun e he heq => hr (heq ▸ hK e he))).1
      · funext r
        by_cases hr : r ∈ K
        · simp [hr]
        · simp only [hr, ↓reduceIte]
          exact (vecDelta_commit_isolation ⟨cnt, del⟩ entries scale r
            (fun e he heq => hr (heq ▸ hK e he))).2

/-- Exact-real overlay read linearity matching un-casted `base + delta`. -/
theorem vecDelta_overlay_read_linear (base : Row → E) (s : VecDeltaState Row E)
    (entries : List (Row × E)) (scale : ℝ) (r : Row) :
    base r + (applyBatch s entries scale).delta r =
      (base r + s.delta r) + scale • ((entries.filter (fun e => decide (e.1 = r))).map Prod.snd).sum := by
  unfold applyBatch
  induction entries generalizing s with
  | nil => simp
  | cons e es ih =>
      simp only [List.foldl_cons, ih]
      by_cases hre : e.1 = r
      · simp [applyEntry, hre, List.filter_cons, smul_add, add_assoc]
      · have hnr : r ≠ e.1 := Ne.symm hre
        simp [applyEntry, hre, hnr, List.filter_cons]

end VecDelta

/-! ### 2. Writer-Side Bridge Nullspace Invariance & Minimum-Norm Projection (`CM-59`) -/

/-- Writer-side nullspace invariance group `(ker W_h)^H` (assumes disjoint-head tables;
shared rows require `δ ∈ ⋂_{h reaching r} ker(W_h)` and full gate invisibility requires
`ker(W_K) ∩ ker(W_V)`). -/
theorem bridge_writer_kernel_invariance {H D d : ℕ}
    (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v δ : Fin H → Fin d → ℝ)
    (hker : ∀ h : Fin H, (W h).mulVec (δ h) = 0) :
    bridgeSum W (fun h => v h + δ h) = bridgeSum W v := by
  unfold bridgeSum
  refine Finset.sum_congr rfl fun h _ => ?_
  rw [Matrix.mulVec_add, hker h, add_zero]

/-- Orthogonal decomposition `v = v_row + v_ker` (`v_ker ∈ ker W`, `v_row ⊥ v_ker`):
zeroing `v_ker` preserves `W v` identically and strictly minimizes `l2Sq`. -/
theorem writer_orthog_decomp_norm_minimal {D d : ℕ}
    (W : Matrix (Fin D) (Fin d) ℝ) (v_row v_ker : Fin d → ℝ)
    (hker : W.mulVec v_ker = 0) (horth : dotProduct v_row v_ker = 0) :
    W.mulVec (v_row + v_ker) = W.mulVec v_row ∧
      l2Sq (v_row + v_ker) = l2Sq v_row + l2Sq v_ker ∧
      l2Sq v_row ≤ l2Sq (v_row + v_ker) ∧
      (v_ker ≠ 0 → l2Sq v_row < l2Sq (v_row + v_ker)) := by
  have hw : W.mulVec (v_row + v_ker) = W.mulVec v_row := by
    rw [Matrix.mulVec_add, hker, add_zero]
  have hpyth : l2Sq (v_row + v_ker) = l2Sq v_row + l2Sq v_ker := by
    rw [l2Sq_eq_dotProduct, l2Sq_eq_dotProduct, l2Sq_eq_dotProduct]
    have hexp : dotProduct (v_row + v_ker) (v_row + v_ker) =
        dotProduct v_row v_row + dotProduct v_ker v_ker + 2 * dotProduct v_row v_ker := by
      unfold dotProduct
      rw [show 2 * ∑ i : Fin d, v_row i * v_ker i =
          ∑ i : Fin d, 2 * (v_row i * v_ker i) by rw [Finset.mul_sum],
        ← Finset.sum_add_distrib, ← Finset.sum_add_distrib]
      refine Finset.sum_congr rfl fun i _ => by simp [Pi.add_apply]; ring
    rw [hexp, horth, mul_zero, add_zero]
  refine ⟨hw, hpyth, by linarith [l2Sq_nonneg v_ker], ?_⟩
  intro hne
  have hpos : 0 < l2Sq v_ker := by
    have ⟨i, hi⟩ : ∃ i : Fin d, v_ker i ≠ 0 := by
      by_contra hall
      push Not at hall
      exact hne (funext hall)
    have hsi : 0 < (v_ker i) ^ 2 := sq_pos_of_ne_zero hi
    unfold l2Sq
    exact lt_of_lt_of_le hsi
      (Finset.single_le_sum (f := fun j : Fin d => (v_ker j) ^ 2)
        (fun j _ => sq_nonneg _) (Finset.mem_univ i))
  linarith

/-- Row-space corollary witnessing `ker(W)^⊥ = range(Wᵀ)`. -/
theorem writer_rowspace_norm_minimal {D d : ℕ}
    (W : Matrix (Fin D) (Fin d) ℝ) (u : Fin D → ℝ) (v_ker : Fin d → ℝ)
    (hker : W.mulVec v_ker = 0) :
    let v_row := Wᵀ.mulVec u
    W.mulVec (v_row + v_ker) = W.mulVec v_row ∧
      l2Sq (v_row + v_ker) = l2Sq v_row + l2Sq v_ker ∧
      l2Sq v_row ≤ l2Sq (v_row + v_ker) := by
  intro v_row
  have horth : dotProduct v_row v_ker = 0 := by
    calc dotProduct (Wᵀ.mulVec u) v_ker
        = dotProduct v_ker (Wᵀ.mulVec u) := dotProduct_comm _ _
      _ = dotProduct (v_ker ᵥ* Wᵀ) u := Matrix.dotProduct_mulVec v_ker Wᵀ u
      _ = dotProduct (W.mulVec v_ker) u := by
            congr 1; ext i; simp [Matrix.vecMul, Matrix.mulVec, dotProduct, mul_comm]
      _ = 0 := by rw [hker, zero_dotProduct]
  have h := writer_orthog_decomp_norm_minimal W v_row v_ker hker horth
  exact ⟨h.1, h.2.1, h.2.2.1⟩

/-- In any orthogonal basis `Q ∈ O(d)`, zeroing tail coordinates `c ∉ P` with
`colEnergy (W * Qᵀ) c = 0` preserves `W v` identically and saves `∑_{c ∉ P} (Q v)_c²`
in squared row norm. -/
theorem writer_svd_tail_zero_invariance {D d : ℕ}
    (W : Matrix (Fin D) (Fin d) ℝ)
    {Q : Matrix (Fin d) (Fin d) ℝ}
    (hQ : Q ∈ Matrix.orthogonalGroup (Fin d) ℝ)
    (P : Finset (Fin d)) (v : Fin d → ℝ)
    (hzero : ∀ c : Fin d, c ∉ P → colEnergy (W * Qᵀ) c = 0) :
    let z := Q.mulVec v
    let v_P := Qᵀ.mulVec (fun c => if c ∈ P then z c else 0)
    W.mulVec v_P = W.mulVec v ∧
      l2Sq v = l2Sq v_P + ∑ c ∈ Pᶜ, (z c) ^ 2 := by
  intro z v_P
  have hQt_mem : Qᵀ ∈ Matrix.orthogonalGroup (Fin d) ℝ := by
    rw [Matrix.mem_orthogonalGroup_iff, Matrix.transpose_transpose]
    exact (Matrix.mem_orthogonalGroup_iff' (A := Q)).mp hQ
  have hQtQ : Qᵀ * Q = 1 := (Matrix.mem_orthogonalGroup_iff' (A := Q)).mp hQ
  have hzv : Qᵀ.mulVec z = v := by
    simp only [z, Matrix.mulVec_mulVec, hQtQ, Matrix.one_mulVec]
  constructor
  · have hW1 : W.mulVec v = (W * Qᵀ).mulVec z := by
      rw [← hzv, Matrix.mulVec_mulVec]
    have hW2 : W.mulVec v_P = (W * Qᵀ).mulVec (fun c => if c ∈ P then z c else 0) := by
      simp only [v_P, Matrix.mulVec_mulVec]
    rw [hW1, hW2]
    ext a
    simp only [Matrix.mulVec, dotProduct]
    refine Finset.sum_congr rfl fun c _ => ?_
    by_cases hc : c ∈ P
    · simp [hc]
    · have hcol := hzero c hc
      have hent : (W * Qᵀ) a c = 0 := by
        have hle : ((W * Qᵀ) a c) ^ 2 ≤ colEnergy (W * Qᵀ) c :=
          Finset.single_le_sum (f := fun r : Fin D => ((W * Qᵀ) r c) ^ 2)
            (fun r _ => sq_nonneg _) (Finset.mem_univ a)
        have hsq : ((W * Qᵀ) a c) ^ 2 = 0 := le_antisymm (by linarith) (sq_nonneg _)
        exact sq_eq_zero_iff.mp hsq
      simp [hc, hent]
  · have hlz : l2Sq v = l2Sq z := (l2Sq_orthog_mulVec hQ v).symm
    have hlp : l2Sq v_P = l2Sq (fun c => if c ∈ P then z c else 0) :=
      l2Sq_orthog_mulVec hQt_mem _
    rw [hlz, hlp]
    unfold l2Sq
    have hsplit := (Finset.sum_add_sum_compl P (fun c : Fin d => (z c) ^ 2)).symm
    rw [hsplit]
    congr 1
    have hP : ∑ c : Fin d, (if c ∈ P then z c else 0) ^ 2 = ∑ c ∈ P, (z c) ^ 2 := by
      rw [← Finset.sum_add_sum_compl P (fun c : Fin d => (if c ∈ P then z c else 0) ^ 2)]
      have h1 : ∑ c ∈ P, (if c ∈ P then z c else 0) ^ 2 = ∑ c ∈ P, (z c) ^ 2 :=
        Finset.sum_congr rfl fun c hc => by simp [hc]
      have h2 : ∑ c ∈ Pᶜ, (if c ∈ P then z c else 0) ^ 2 = 0 :=
        Finset.sum_eq_zero fun c hc => by simp [Finset.mem_compl.mp hc]
      rw [h1, h2, add_zero]
    exact hP.symm

/-! ### 3. Hedge / MWU Stream Weighting Regret Bounds (`CM-60`) -/

noncomputable def hedgeWeights {N : ℕ} (η : ℝ) (L : Fin N → ℝ) (i : Fin N) : ℝ :=
  Real.exp (-η * L i) / ∑ j : Fin N, Real.exp (-η * L j)

def cumLoss {N : ℕ} (ℓ : ℕ → Fin N → ℝ) (t : ℕ) (i : Fin N) : ℝ :=
  ∑ s ∈ Finset.range t, ℓ s i

noncomputable def hedgeRoundLoss {N : ℕ} (η : ℝ) (ℓ : ℕ → Fin N → ℝ) (t : ℕ) : ℝ :=
  ∑ i : Fin N, hedgeWeights η (cumLoss ℓ t) i * ℓ t i

private theorem hedgeDenom_pos {N : ℕ} (hN : 0 < N) (η : ℝ) (L : Fin N → ℝ) :
    0 < ∑ j : Fin N, Real.exp (-η * L j) := by
  let j0 : Fin N := ⟨0, hN⟩
  exact lt_of_lt_of_le (Real.exp_pos (-η * L j0))
    (Finset.single_le_sum (f := fun j : Fin N => Real.exp (-η * L j))
      (fun j _ => Real.exp_nonneg _) (Finset.mem_univ j0))

theorem hedgeWeights_pos {N : ℕ} (hN : 0 < N) (η : ℝ) (L : Fin N → ℝ) (i : Fin N) :
    0 < hedgeWeights η L i :=
  div_pos (Real.exp_pos _) (hedgeDenom_pos hN η L)

theorem hedgeWeights_sum_one {N : ℕ} (hN : 0 < N) (η : ℝ) (L : Fin N → ℝ) :
    ∑ i : Fin N, hedgeWeights η L i = 1 := by
  unfold hedgeWeights
  rw [← Finset.sum_div, div_self (ne_of_gt (hedgeDenom_pos hN η L))]

/-- Multiplicative one-step update followed by normalization equals cumulative Hedge weights. -/
theorem hedge_step_eq_cumulative {N : ℕ} (hN : 0 < N) (η : ℝ) (L loss : Fin N → ℝ) (i : Fin N) :
    (hedgeWeights η L i * Real.exp (-η * loss i)) /
      (∑ j : Fin N, hedgeWeights η L j * Real.exp (-η * loss j)) =
      hedgeWeights η (fun j => L j + loss j) i := by
  have hZ : ∑ j : Fin N, Real.exp (-η * L j) ≠ 0 := ne_of_gt (hedgeDenom_pos hN η L)
  unfold hedgeWeights
  have hnum : Real.exp (-η * L i) / (∑ j : Fin N, Real.exp (-η * L j)) * Real.exp (-η * loss i) =
      Real.exp (-η * (L i + loss i)) / ∑ j : Fin N, Real.exp (-η * L j) := by
    rw [div_mul_eq_mul_div, ← Real.exp_add]
    congr 2; ring
  have hden : ∑ j : Fin N,
      Real.exp (-η * L j) / (∑ k : Fin N, Real.exp (-η * L k)) * Real.exp (-η * loss j) =
      (∑ j : Fin N, Real.exp (-η * (L j + loss j))) / ∑ k : Fin N, Real.exp (-η * L k) := by
    rw [Finset.sum_div]
    refine Finset.sum_congr rfl fun j _ => ?_
    rw [div_mul_eq_mul_div, ← Real.exp_add]
    congr 2; ring
  rw [hnum, hden, div_div_div_cancel_right₀ hZ]

/-- Convexity inequality: `exp(-η x) ≤ 1 - (1 - exp(-η)) x` for all `x ∈ [0, 1]`. -/
theorem exp_neg_mul_le_linear (η : ℝ) {x : ℝ} (hx0 : 0 ≤ x) (hx1 : x ≤ 1) :
    Real.exp (-η * x) ≤ 1 - (1 - Real.exp (-η)) * x := by
  have hconv := convexOn_exp.2 (Set.mem_univ (0 : ℝ)) (Set.mem_univ (-η))
    (show 0 ≤ 1 - x by linarith) hx0 (by ring)
  simp only [smul_eq_mul, mul_zero, zero_add, Real.exp_zero, mul_one] at hconv
  have heq : x * -η = -η * x := by ring
  rw [heq] at hconv
  linarith

/-- Quadratic lower bound: `η - η² / 2 ≤ 1 - exp(-η)` for all `η ≥ 0`. -/
theorem one_sub_exp_neg_ge {η : ℝ} (hη : 0 ≤ η) :
    η - η ^ 2 / 2 ≤ 1 - Real.exp (-η) := by
  let g : ℝ → ℝ := fun t => 1 - t + t ^ 2 / 2 - Real.exp (-t)
  have hderiv : ∀ t : ℝ, HasDerivAt g (-1 + t + Real.exp (-t)) t := by
    intro t
    have h1 : HasDerivAt (fun s : ℝ => 1 - s) (-1) t := by
      have := (hasDerivAt_const t (1 : ℝ)).sub (hasDerivAt_id t)
      have heq : (0 : ℝ) - 1 = -1 := by ring
      exact heq ▸ this
    have h2 : HasDerivAt (fun s : ℝ => s ^ 2 / 2) t t := by
      simpa [show ((2 : ℕ) : ℝ) * t ^ (2 - 1) / 2 = t by norm_num] using
        (hasDerivAt_pow 2 t).div_const (2 : ℝ)
    have h3 : HasDerivAt (fun s : ℝ => Real.exp (-s)) (-Real.exp (-t)) t := by
      have := (hasDerivAt_id t).neg.exp
      have heq : Real.exp (-t) * -1 = -Real.exp (-t) := by ring
      exact heq ▸ this
    have htot := (h1.add h2).sub h3
    have heq : (-1 + t) - -Real.exp (-t) = -1 + t + Real.exp (-t) := by ring
    exact heq ▸ htot
  have hmono : Monotone g := monotone_of_deriv_nonneg
    (fun t => (hderiv t).differentiableAt)
    (fun t => by
      rw [(hderiv t).deriv]
      linarith [Real.add_one_le_exp (-t)])
  have h0 : g 0 = 0 := by simp [g]
  have hge := hmono hη
  rw [h0] at hge
  dsimp [g] at hge
  linarith

/-- Exact Hedge potential inequality for ALL `η > 0` and losses in `[0, 1]`. -/
theorem hedge_regret_exact {N : ℕ} (hN : 0 < N) {η : ℝ} (hη : 0 < η)
    (ℓ : ℕ → Fin N → ℝ) (T : ℕ)
    (hloss : ∀ t < T, ∀ i : Fin N, 0 ≤ ℓ t i ∧ ℓ t i ≤ 1)
    (i_star : Fin N) :
    (1 - Real.exp (-η)) * ∑ t ∈ Finset.range T, hedgeRoundLoss η ℓ t ≤
      η * cumLoss ℓ T i_star + Real.log (N : ℝ) := by
  let Φ : ℕ → ℝ := fun t => Real.log (∑ i : Fin N, Real.exp (-η * cumLoss ℓ t i))
  have hstep : ∀ t < T, Φ (t + 1) - Φ t ≤ -(1 - Real.exp (-η)) * hedgeRoundLoss η ℓ t := by
    intro t ht
    have hZt_pos : 0 < ∑ i : Fin N, Real.exp (-η * cumLoss ℓ t i) :=
      hedgeDenom_pos hN η (cumLoss ℓ t)
    have hZt1_pos : 0 < ∑ i : Fin N, Real.exp (-η * cumLoss ℓ (t + 1) i) :=
      hedgeDenom_pos hN η (cumLoss ℓ (t + 1))
    have hratio : (∑ i : Fin N, Real.exp (-η * cumLoss ℓ (t + 1) i)) /
        (∑ i : Fin N, Real.exp (-η * cumLoss ℓ t i)) =
        ∑ i : Fin N, hedgeWeights η (cumLoss ℓ t) i * Real.exp (-η * ℓ t i) := by
      rw [Finset.sum_div]
      refine Finset.sum_congr rfl fun i _ => ?_
      have hc : cumLoss ℓ (t + 1) i = cumLoss ℓ t i + ℓ t i := by
        simp [cumLoss, Finset.sum_range_succ]
      unfold hedgeWeights
      rw [hc, div_mul_eq_mul_div, ← Real.exp_add]
      congr 2; ring
    have hbound : ∑ i : Fin N, hedgeWeights η (cumLoss ℓ t) i * Real.exp (-η * ℓ t i) ≤
        1 - (1 - Real.exp (-η)) * hedgeRoundLoss η ℓ t := by
      calc ∑ i : Fin N, hedgeWeights η (cumLoss ℓ t) i * Real.exp (-η * ℓ t i)
          ≤ ∑ i : Fin N, hedgeWeights η (cumLoss ℓ t) i * (1 - (1 - Real.exp (-η)) * ℓ t i) :=
              Finset.sum_le_sum fun i _ =>
                mul_le_mul_of_nonneg_left
                  (exp_neg_mul_le_linear η (hloss t ht i).1 (hloss t ht i).2)
                  (le_of_lt (hedgeWeights_pos hN η (cumLoss ℓ t) i))
        _ = (∑ i : Fin N, hedgeWeights η (cumLoss ℓ t) i) -
              (1 - Real.exp (-η)) * ∑ i : Fin N, hedgeWeights η (cumLoss ℓ t) i * ℓ t i := by
              rw [Finset.mul_sum, ← Finset.sum_sub_distrib]
              refine Finset.sum_congr rfl fun i _ => by ring
        _ = 1 - (1 - Real.exp (-η)) * hedgeRoundLoss η ℓ t := by
              rw [hedgeWeights_sum_one hN η (cumLoss ℓ t)]; rfl
    have hlog_eq : Φ (t + 1) - Φ t =
        Real.log ((∑ i : Fin N, Real.exp (-η * cumLoss ℓ (t + 1) i)) /
          (∑ i : Fin N, Real.exp (-η * cumLoss ℓ t i))) := by
      dsimp [Φ]
      exact (Real.log_div (ne_of_gt hZt1_pos) (ne_of_gt hZt_pos)).symm
    rw [hlog_eq, hratio]
    have hsum_pos : 0 < ∑ i : Fin N, hedgeWeights η (cumLoss ℓ t) i * Real.exp (-η * ℓ t i) := by
      rw [← hratio]; exact div_pos hZt1_pos hZt_pos
    calc Real.log (∑ i : Fin N, hedgeWeights η (cumLoss ℓ t) i * Real.exp (-η * ℓ t i))
        ≤ Real.log (1 - (1 - Real.exp (-η)) * hedgeRoundLoss η ℓ t) :=
            Real.log_le_log hsum_pos hbound
      _ ≤ -(1 - Real.exp (-η)) * hedgeRoundLoss η ℓ t := by
            have hle := Real.add_one_le_exp (-(1 - Real.exp (-η)) * hedgeRoundLoss η ℓ t)
            have hpos : 0 < 1 - (1 - Real.exp (-η)) * hedgeRoundLoss η ℓ t :=
              lt_of_lt_of_le hsum_pos hbound
            exact (Real.log_le_log hpos (by linarith)).trans (Real.log_exp _).le
  have htel : Φ T - Φ 0 ≤ -(1 - Real.exp (-η)) * ∑ t ∈ Finset.range T, hedgeRoundLoss η ℓ t := by
    have hsum_tel : ∑ t ∈ Finset.range T, (Φ (t + 1) - Φ t) = Φ T - Φ 0 :=
      Finset.sum_range_sub Φ T
    rw [← hsum_tel, Finset.mul_sum]
    exact Finset.sum_le_sum fun t ht => hstep t (Finset.mem_range.mp ht)
  have hΦ0 : Φ 0 = Real.log (N : ℝ) := by
    dsimp [Φ, cumLoss]
    simp [Finset.card_fin]
  have hΦT : -η * cumLoss ℓ T i_star ≤ Φ T := by
    dsimp [Φ]
    have hle : Real.exp (-η * cumLoss ℓ T i_star) ≤ ∑ i : Fin N, Real.exp (-η * cumLoss ℓ T i) :=
      Finset.single_le_sum (f := fun i : Fin N => Real.exp (-η * cumLoss ℓ T i))
        (fun i _ => Real.exp_nonneg _) (Finset.mem_univ i_star)
    have hlog := Real.log_le_log (Real.exp_pos _) hle
    rwa [Real.log_exp] at hlog
  linarith

/-- Standard Hedge regret bound valid for ALL `η > 0` (no `η ≤ 1` restriction needed). -/
theorem hedge_regret_bound {N : ℕ} (hN : 0 < N) {η : ℝ} (hη : 0 < η)
    (ℓ : ℕ → Fin N → ℝ) (T : ℕ)
    (hloss : ∀ t < T, ∀ i : Fin N, 0 ≤ ℓ t i ∧ ℓ t i ≤ 1)
    (i_star : Fin N) :
    ∑ t ∈ Finset.range T, hedgeRoundLoss η ℓ t - cumLoss ℓ T i_star ≤
      Real.log (N : ℝ) / η + (η / 2) * (T : ℝ) := by
  let S := ∑ t ∈ Finset.range T, hedgeRoundLoss η ℓ t
  have hS0 : 0 ≤ S := by
    refine Finset.sum_nonneg fun t ht => ?_
    refine Finset.sum_nonneg fun i _ => ?_
    exact mul_nonneg (le_of_lt (hedgeWeights_pos hN η (cumLoss ℓ t) i))
      (hloss t (Finset.mem_range.mp ht) i).1
  have hST : S ≤ (T : ℝ) := by
    calc S ≤ ∑ _t ∈ Finset.range T, (1 : ℝ) := by
            refine Finset.sum_le_sum fun t ht => ?_
            calc ∑ i : Fin N, hedgeWeights η (cumLoss ℓ t) i * ℓ t i
                ≤ ∑ i : Fin N, hedgeWeights η (cumLoss ℓ t) i * 1 :=
                    Finset.sum_le_sum fun i _ =>
                      mul_le_mul_of_nonneg_left (hloss t (Finset.mem_range.mp ht) i).2
                        (le_of_lt (hedgeWeights_pos hN η (cumLoss ℓ t) i))
              _ = 1 := by simp [hedgeWeights_sum_one hN η (cumLoss ℓ t)]
      _ = (T : ℝ) := by simp
  have hex := hedge_regret_exact hN hη ℓ T hloss i_star
  have hq := one_sub_exp_neg_ge (le_of_lt hη)
  have hcomb : (η - η ^ 2 / 2) * S ≤ η * cumLoss ℓ T i_star + Real.log (N : ℝ) :=
    le_trans (mul_le_mul_of_nonneg_right hq hS0) hex
  have hlin : η * (S - cumLoss ℓ T i_star) ≤ Real.log (N : ℝ) + (η ^ 2 / 2) * (T : ℝ) := by
    have : η ^ 2 / 2 * S ≤ η ^ 2 / 2 * (T : ℝ) :=
      mul_le_mul_of_nonneg_left hST (by positivity)
    linarith
  have hdiv := (le_div_iff₀' hη).mpr hlin
  calc S - cumLoss ℓ T i_star
      ≤ (Real.log (N : ℝ) + η ^ 2 / 2 * (T : ℝ)) / η := hdiv
    _ = Real.log (N : ℝ) / η + (η / 2) * (T : ℝ) := by
          field_simp [ne_of_gt hη]

/-- Optimal learning rate `η = √(2 log N / T)` gives `O(√(T log N))` regret. -/
theorem hedge_regret_optimal_eta {N T : ℕ} (hN : 2 ≤ N) (hT : 1 ≤ T)
    (ℓ : ℕ → Fin N → ℝ)
    (hloss : ∀ t < T, ∀ i : Fin N, 0 ≤ ℓ t i ∧ ℓ t i ≤ 1)
    (i_star : Fin N) :
    let η := Real.sqrt (2 * Real.log (N : ℝ) / (T : ℝ))
    ∑ t ∈ Finset.range T, hedgeRoundLoss η ℓ t - cumLoss ℓ T i_star ≤
      Real.sqrt (2 * (T : ℝ) * Real.log (N : ℝ)) := by
  intro η
  have hlogN : 0 < Real.log (N : ℝ) := Real.log_pos (by exact_mod_cast (by omega : 1 < N))
  have hT_pos : 0 < (T : ℝ) := by exact_mod_cast (by omega : 0 < T)
  have hη_pos : 0 < η := Real.sqrt_pos.mpr (by positivity)
  have hreg := hedge_regret_bound (by omega : 0 < N) hη_pos ℓ T hloss i_star
  have hη_sq : η ^ 2 = 2 * Real.log (N : ℝ) / (T : ℝ) := Real.sq_sqrt (by positivity)
  have heq : Real.log (N : ℝ) / η + (η / 2) * (T : ℝ) =
      Real.sqrt (2 * (T : ℝ) * Real.log (N : ℝ)) := by
    have hmul : (Real.log (N : ℝ) / η + (η / 2) * (T : ℝ)) * η =
        Real.log (N : ℝ) + η ^ 2 / 2 * (T : ℝ) := by
      field_simp [ne_of_gt hη_pos]
    have hrhs : Real.log (N : ℝ) + η ^ 2 / 2 * (T : ℝ) = 2 * Real.log (N : ℝ) := by
      rw [hη_sq]; field_simp [ne_of_gt hT_pos]; ring
    have hprod : Real.sqrt (2 * (T : ℝ) * Real.log (N : ℝ)) * η = 2 * Real.log (N : ℝ) := by
      dsimp [η]
      rw [← Real.sqrt_mul (by positivity)]
      have harg : 2 * (T : ℝ) * Real.log (N : ℝ) * (2 * Real.log (N : ℝ) / (T : ℝ)) =
          (2 * Real.log (N : ℝ)) ^ 2 := by field_simp [ne_of_gt hT_pos]
      rw [harg, Real.sqrt_sq (by positivity)]
    nlinarith [hmul, hrhs, hprod, hη_pos]
  rwa [heq] at hreg

/-- One-step `min_weight` simplex mixing floor & tight loss overhead bound
`⟨w, ℓ⟩ - ⟨v, ℓ⟩ ≤ N μ (1 - ⟨v, ℓ⟩) ≤ N μ`.
(Note: runtime feeds mixed weights back each step; coupled multi-step dynamics
and dynamic `register_stream` remain outside this lemma.) -/
theorem hedge_min_weight_simplex {N : ℕ} (_hN : 0 < N) (μ : ℝ)
    (hμ0 : 0 ≤ μ) (hμ1 : (N : ℝ) * μ ≤ 1)
    (v ℓ : Fin N → ℝ) (hv0 : ∀ i, 0 ≤ v i) (hvsum : ∑ i : Fin N, v i = 1)
    (hℓ0 : ∀ i, 0 ≤ ℓ i) (hℓ1 : ∀ i, ℓ i ≤ 1) :
    let w : Fin N → ℝ := fun i => μ + (1 - (N : ℝ) * μ) * v i
    (∀ i, μ ≤ w i) ∧
      (∑ i : Fin N, w i = 1) ∧
      (∑ i : Fin N, w i * ℓ i - ∑ i : Fin N, v i * ℓ i ≤
        (N : ℝ) * μ * (1 - ∑ i : Fin N, v i * ℓ i)) ∧
      (∑ i : Fin N, w i * ℓ i - ∑ i : Fin N, v i * ℓ i ≤ (N : ℝ) * μ) := by
  intro w
  have hvℓ_nn : 0 ≤ ∑ i : Fin N, v i * ℓ i :=
    Finset.sum_nonneg fun i _ => mul_nonneg (hv0 i) (hℓ0 i)
  have hℓ_sum : ∑ i : Fin N, ℓ i ≤ (N : ℝ) := by
    calc ∑ i : Fin N, ℓ i ≤ ∑ _i : Fin N, (1 : ℝ) := Finset.sum_le_sum fun i _ => hℓ1 i
      _ = (N : ℝ) := by simp [Finset.card_fin]
  have hdiff : ∑ i : Fin N, w i * ℓ i - ∑ i : Fin N, v i * ℓ i =
      μ * (∑ i : Fin N, ℓ i) - (N : ℝ) * μ * (∑ i : Fin N, v i * ℓ i) := by
    rw [← Finset.sum_sub_distrib, Finset.mul_sum, Finset.mul_sum, ← Finset.sum_sub_distrib]
    refine Finset.sum_congr rfl fun i _ => by dsimp [w]; ring
  refine ⟨?_, ?_, ?_, ?_⟩
  · intro i
    dsimp [w]
    nlinarith [hv0 i]
  · calc ∑ i : Fin N, (μ + (1 - (N : ℝ) * μ) * v i)
        = (∑ _i : Fin N, μ) + (1 - (N : ℝ) * μ) * ∑ i : Fin N, v i := by
            rw [Finset.sum_add_distrib, ← Finset.mul_sum]
      _ = (N : ℝ) * μ + (1 - (N : ℝ) * μ) * 1 := by
            simp [Finset.sum_const, nsmul_eq_mul, Finset.card_fin, hvsum]
      _ = 1 := by ring
  · rw [hdiff]; nlinarith
  · rw [hdiff]
    have hNμ : 0 ≤ (N : ℝ) * μ := mul_nonneg (Nat.cast_nonneg N) hμ0
    nlinarith [mul_nonneg hNμ hvℓ_nn]

/-! ### 4. Empirical `method="higher"` Quantile Circuit-Breaker Bounds (`CM-61`) -/

/-- Exact 0-based index selected by `np.quantile(ctrl, 1 - α, method="higher")`. -/
noncomputable def quantileHigherIdx (n : ℕ) (α : ℝ) : ℕ :=
  Nat.ceil ((1 - α) * ((n - 1 : ℕ) : ℝ))

/-- Exact identity `⌈(1 - α)(n - 1)⌉ = (n - 1) - ⌊α(n - 1)⌋` for `1 ≤ n, 0 ≤ α ≤ 1`. -/
theorem quantileHigherIdx_eq_sub_floor {n : ℕ} (hn : 1 ≤ n) {α : ℝ}
    (hα0 : 0 ≤ α) (hα1 : α ≤ 1) :
    quantileHigherIdx n α = (n - 1) - Nat.floor (α * ((n - 1 : ℕ) : ℝ)) ∧
      quantileHigherIdx n α ≤ n - 1 := by
  let m := n - 1
  have hm_nn : (0 : ℝ) ≤ (m : ℝ) := Nat.cast_nonneg m
  have hf_le : Nat.floor (α * (m : ℝ)) ≤ m :=
    Nat.floor_le_of_le (by nlinarith)
  have h1 : Nat.ceil ((1 - α) * (m : ℝ)) ≤ m - Nat.floor (α * (m : ℝ)) := by
    rw [Nat.ceil_le]
    have hf_le_r : (Nat.floor (α * (m : ℝ)) : ℝ) ≤ α * (m : ℝ) :=
      Nat.floor_le (by positivity)
    rw [Nat.cast_sub hf_le]
    linarith
  have h2 : m - Nat.floor (α * (m : ℝ)) ≤ Nat.ceil ((1 - α) * (m : ℝ)) := by
    have hlt : α * (m : ℝ) < (Nat.floor (α * (m : ℝ)) : ℝ) + 1 := Nat.lt_floor_add_one _
    have hceil_ge : (1 - α) * (m : ℝ) ≤ (Nat.ceil ((1 - α) * (m : ℝ)) : ℝ) := Nat.le_ceil _
    have hsub_lt : ((m - Nat.floor (α * (m : ℝ)) : ℕ) : ℝ) <
        (Nat.ceil ((1 - α) * (m : ℝ)) : ℝ) + 1 := by
      rw [Nat.cast_sub hf_le]; linarith
    have hnat_lt : m - Nat.floor (α * (m : ℝ)) < Nat.ceil ((1 - α) * (m : ℝ)) + 1 := by
      exact_mod_cast hsub_lt
    omega
  have heq : quantileHigherIdx n α = m - Nat.floor (α * (m : ℝ)) := le_antisymm h1 h2
  exact ⟨heq, by omega⟩

/-- Exact tie-safe rank characterization of `x > sorted_s k` for `Monotone s`. -/
theorem sorted_gt_iff_ge_count_le {n : ℕ} (s : Fin n → ℝ) (hs : Monotone s)
    (k : Fin n) (x : ℝ) :
    s k < x ↔ (Finset.univ.filter (fun j : Fin n => x ≤ s j)).card ≤ n - 1 - k.val := by
  let U := Finset.univ.filter (fun j : Fin n => x ≤ s j)
  let R := Finset.univ.filter (fun j : Fin n => k.val ≤ j.val)
  have hR_card : R.card = n - k.val := by
    have hbij : R.card = (Finset.Ico k.val n).card := by
      refine Finset.card_bij (fun j _ => j.val) ?_ ?_ ?_
      · intro j hj
        exact Finset.mem_Ico.mpr ⟨(Finset.mem_filter.mp hj).2, j.isLt⟩
      · intro j₁ _ j₂ _ h; exact Fin.ext h
      · intro m hm
        rcases Finset.mem_Ico.mp hm with ⟨hlo, hhi⟩
        exact ⟨⟨m, hhi⟩, Finset.mem_filter.mpr ⟨Finset.mem_univ _, hlo⟩, rfl⟩
    rw [hbij, Nat.card_Ico]
  constructor
  · intro hlt
    have hsub : U ⊆ Finset.univ.filter (fun j : Fin n => k.val < j.val) := by
      intro j hj
      refine Finset.mem_filter.mpr ⟨Finset.mem_univ _, ?_⟩
      by_contra hle
      have : s j ≤ s k := hs (show j ≤ k by exact Fin.le_def.mpr (by omega))
      linarith [(Finset.mem_filter.mp hj).2]
    have hcard_gt : (Finset.univ.filter (fun j : Fin n => k.val < j.val)).card = n - 1 - k.val := by
      have hbij : (Finset.univ.filter (fun j : Fin n => k.val < j.val)).card =
          (Finset.Ico (k.val + 1) n).card := by
        refine Finset.card_bij (fun j _ => j.val) ?_ ?_ ?_
        · intro j hj
          exact Finset.mem_Ico.mpr ⟨by have := (Finset.mem_filter.mp hj).2; omega, j.isLt⟩
        · intro j₁ _ j₂ _ h; exact Fin.ext h
        · intro m hm
          rcases Finset.mem_Ico.mp hm with ⟨hlo, hhi⟩
          exact ⟨⟨m, hhi⟩, Finset.mem_filter.mpr ⟨Finset.mem_univ _, show k.val < m by omega⟩, rfl⟩
      rw [hbij, Nat.card_Ico]; omega
    exact le_trans (Finset.card_le_card hsub) (le_of_eq hcard_gt)
  · intro hcard
    by_contra hge
    have hle : x ≤ s k := le_of_not_gt hge
    have hRsub : R ⊆ U := by
      intro j hj
      refine Finset.mem_filter.mpr ⟨Finset.mem_univ _, ?_⟩
      exact le_trans hle (hs (Fin.le_def.mpr (Finset.mem_filter.mp hj).2))
    have hle_card : R.card ≤ U.card := Finset.card_le_card hRsub
    dsimp only [U] at hle_card
    omega

/-- In-sample `method="higher"` exceedance rate is strictly `≤ α` for arbitrary ties. -/
theorem quantile_higher_insample_fpr_le {n : ℕ} (hn : 1 ≤ n) (s : Fin n → ℝ)
    (hs : Monotone s) {α : ℝ} (hα0 : 0 ≤ α) (hα1 : α ≤ 1) :
    let idx := quantileHigherIdx n α
    let k : Fin n := ⟨idx, by have := (quantileHigherIdx_eq_sub_floor hn hα0 hα1).2; omega⟩
    let rate := ((Finset.univ.filter (fun i : Fin n => s k < s i)).card : ℝ) / (n : ℝ)
    rate ≤ α * ((n - 1 : ℕ) : ℝ) / (n : ℝ) ∧ rate ≤ α := by
  intro idx k rate
  have ⟨heq, _⟩ := quantileHigherIdx_eq_sub_floor hn hα0 hα1
  have hsub : Finset.univ.filter (fun i : Fin n => s k < s i) ⊆
      Finset.univ.filter (fun i : Fin n => k.val < i.val) := by
    intro i hi
    refine Finset.mem_filter.mpr ⟨Finset.mem_univ _, ?_⟩
    by_contra hle
    have := hs (Fin.le_def.mpr (by omega : i.val ≤ k.val))
    linarith [(Finset.mem_filter.mp hi).2]
  have hcard_gt : (Finset.univ.filter (fun i : Fin n => k.val < i.val)).card = n - 1 - idx := by
    have hbij : (Finset.univ.filter (fun i : Fin n => k.val < i.val)).card =
        (Finset.Ico (idx + 1) n).card := by
      refine Finset.card_bij (fun j _ => j.val) ?_ ?_ ?_
      · intro j hj
        exact Finset.mem_Ico.mpr ⟨by have := (Finset.mem_filter.mp hj).2; change idx < j.val at this; omega, j.isLt⟩
      · intro j₁ _ j₂ _ h; exact Fin.ext h
      · intro m hm
        rcases Finset.mem_Ico.mp hm with ⟨hlo, hhi⟩
        exact ⟨⟨m, hhi⟩, Finset.mem_filter.mpr ⟨Finset.mem_univ _, show idx < m by omega⟩, rfl⟩
    rw [hbij, Nat.card_Ico]; omega
  have hcard_le : (Finset.univ.filter (fun i : Fin n => s k < s i)).card ≤
      Nat.floor (α * ((n - 1 : ℕ) : ℝ)) := by
    have := Finset.card_le_card hsub
    have hsub_eq : n - 1 - idx = Nat.floor (α * ((n - 1 : ℕ) : ℝ)) := by
      have hf_le : Nat.floor (α * ((n - 1 : ℕ) : ℝ)) ≤ n - 1 :=
        Nat.floor_le_of_le (by nlinarith [Nat.cast_nonneg (α := ℝ) (n - 1)])
      omega
    omega
  have hn_pos : (0 : ℝ) < (n : ℝ) := by exact_mod_cast (by omega : 0 < n)
  have hr1 : rate ≤ α * ((n - 1 : ℕ) : ℝ) / (n : ℝ) := by
    dsimp [rate]
    refine div_le_div_of_nonneg_right ?_ (le_of_lt hn_pos)
    calc ((Finset.univ.filter (fun i : Fin n => s k < s i)).card : ℝ)
        ≤ (Nat.floor (α * ((n - 1 : ℕ) : ℝ)) : ℝ) := by exact_mod_cast hcard_le
      _ ≤ α * ((n - 1 : ℕ) : ℝ) := Nat.floor_le (by positivity)
  have hr2 : α * ((n - 1 : ℕ) : ℝ) / (n : ℝ) ≤ α := by
    rw [div_le_iff₀ hn_pos]
    have hle : ((n - 1 : ℕ) : ℝ) ≤ (n : ℝ) := by exact_mod_cast (Nat.sub_le n 1)
    nlinarith
  exact ⟨hr1, le_trans hr1 hr2⟩

/-- Rank-count predicate matching `s i > sorted(s \ {i})[quantileHigherIdx n α]`. -/
noncomputable def quantileHigherExceed {n : ℕ} (s : Fin (n + 1) → ℝ) (α : ℝ)
    (i : Fin (n + 1)) : Prop :=
  (Finset.univ.filter (fun j : Fin (n + 1) => j ≠ i ∧ s i ≤ s j)).card ≤
    (n - 1) - quantileHigherIdx n α

/-- Core upper-tail counting lemma (tie-safe): at most `r` indices have `≤ r` points `≥ s i`. -/
private theorem upper_rank_card_le {m : ℕ} (s : Fin m → ℝ) (r : ℕ) :
    (Finset.univ.filter (fun i : Fin m =>
      (Finset.univ.filter (fun j : Fin m => s i ≤ s j)).card ≤ r)).card ≤ r := by
  let A := Finset.univ.filter (fun i : Fin m =>
    (Finset.univ.filter (fun j : Fin m => s i ≤ s j)).card ≤ r)
  by_cases hne : A.Nonempty
  · obtain ⟨i₀, hi₀A, hmin⟩ := Finset.exists_min_image A s hne
    have hsub : A ⊆ Finset.univ.filter (fun j : Fin m => s i₀ ≤ s j) := by
      intro j hj
      exact Finset.mem_filter.mpr ⟨Finset.mem_univ _, hmin j hj⟩
    exact le_trans (Finset.card_le_card hsub) (Finset.mem_filter.mp hi₀A).2
  · change A.card ≤ r
    rw [Finset.not_nonempty_iff_eq_empty.mp hne, Finset.card_empty]
    exact Nat.zero_le r

/-- Out-of-sample exchangeable FPR bound for `method="higher"` (arbitrary ties),
exposing the recurring `O(1/n)` overshoot `(1 - 2α)/(n + 1)` whenever `α(n - 1) ∈ ℤ`. -/
theorem quantile_higher_exchangeable_fpr_bound {n : ℕ} (hn : 1 ≤ n)
    (s : Fin (n + 1) → ℝ) {α : ℝ} (hα0 : 0 ≤ α) (hα1 : α ≤ 1) :
    let _ := (Classical.decPred (quantileHigherExceed s α))
    let rate := ((Finset.univ.filter (quantileHigherExceed s α)).card : ℝ) / ((n + 1 : ℕ) : ℝ)
    rate ≤ ((Nat.floor (α * ((n - 1 : ℕ) : ℝ)) + 1 : ℕ) : ℝ) / ((n + 1 : ℕ) : ℝ) ∧
      rate ≤ α + (1 - 2 * α) / ((n + 1 : ℕ) : ℝ) := by
  classical
  intro _ rate
  have ⟨heq, hidx_le⟩ := quantileHigherIdx_eq_sub_floor hn hα0 hα1
  have hf_le : Nat.floor (α * ((n - 1 : ℕ) : ℝ)) ≤ n - 1 :=
    Nat.floor_le_of_le (by nlinarith [Nat.cast_nonneg (α := ℝ) (n - 1)])
  have hrm : (n - 1) - quantileHigherIdx n α = Nat.floor (α * ((n - 1 : ℕ) : ℝ)) := by omega
  let r := Nat.floor (α * ((n - 1 : ℕ) : ℝ)) + 1
  have hsub : Finset.univ.filter (quantileHigherExceed s α) ⊆
      Finset.univ.filter (fun i : Fin (n + 1) =>
        (Finset.univ.filter (fun j : Fin (n + 1) => s i ≤ s j)).card ≤ r) := by
    intro i hi
    have hhi := (Finset.mem_filter.mp hi).2
    unfold quantileHigherExceed at hhi
    rw [hrm] at hhi
    have hself : (Finset.univ.filter (fun j : Fin (n + 1) => s i ≤ s j)).card =
        (Finset.univ.filter (fun j : Fin (n + 1) => j ≠ i ∧ s i ≤ s j)).card + 1 := by
      have herase : Finset.univ.filter (fun j : Fin (n + 1) => j ≠ i ∧ s i ≤ s j) =
          (Finset.univ.filter (fun j : Fin (n + 1) => s i ≤ s j)).erase i := by
        ext j; simp [and_comm]
      have hmem : i ∈ Finset.univ.filter (fun j : Fin (n + 1) => s i ≤ s j) :=
        Finset.mem_filter.mpr ⟨Finset.mem_univ i, le_refl _⟩
      rw [herase, Finset.card_erase_add_one hmem]
    refine Finset.mem_filter.mpr ⟨Finset.mem_univ i, ?_⟩
    omega
  have hcard : (Finset.univ.filter (quantileHigherExceed s α)).card ≤ r :=
    le_trans (Finset.card_le_card hsub) (upper_rank_card_le s r)
  have hden_pos : (0 : ℝ) < ((n + 1 : ℕ) : ℝ) := by exact_mod_cast (Nat.succ_pos n)
  have hr1 : rate ≤ (r : ℝ) / ((n + 1 : ℕ) : ℝ) :=
    div_le_div_of_nonneg_right (by exact_mod_cast hcard) (le_of_lt hden_pos)
  have hr2 : (r : ℝ) / ((n + 1 : ℕ) : ℝ) ≤ α + (1 - 2 * α) / ((n + 1 : ℕ) : ℝ) := by
    have hfloor : (Nat.floor (α * ((n - 1 : ℕ) : ℝ)) : ℝ) ≤ α * ((n - 1 : ℕ) : ℝ) :=
      Nat.floor_le (by positivity)
    have hcast_r : (r : ℝ) ≤ α * ((n : ℝ) - 1) + 1 := by
      dsimp [r]
      rw [Nat.cast_add, Nat.cast_one]
      have hcm : ((n - 1 : ℕ) : ℝ) = (n : ℝ) - 1 := by rw [Nat.cast_sub hn, Nat.cast_one]
      have hfloor2 : (Nat.floor (α * ((n - 1 : ℕ) : ℝ)) : ℝ) ≤ α * ((n : ℝ) - 1) := by
        calc (Nat.floor (α * ((n - 1 : ℕ) : ℝ)) : ℝ)
            ≤ α * ((n - 1 : ℕ) : ℝ) := hfloor
          _ = α * ((n : ℝ) - 1) := by rw [hcm]
      linarith
    have htarget : α + (1 - 2 * α) / ((n + 1 : ℕ) : ℝ) =
        (α * ((n : ℝ) - 1) + 1) / ((n + 1 : ℕ) : ℝ) := by
      have hn1 : ((n + 1 : ℕ) : ℝ) = (n : ℝ) + 1 := by push_cast; ring
      rw [hn1]; field_simp [show (n : ℝ) + 1 ≠ 0 by positivity]; ring
    rw [htarget]
    exact div_le_div_of_nonneg_right hcast_r (le_of_lt hden_pos)
  exact ⟨hr1, le_trans hr1 hr2⟩

/-- Lift over all uniform permutations `Equiv.Perm (Fin (n + 1))` mirroring
`FirewallDominance.conformal_perm_fpr_eq_index_fpr`. -/
theorem quantile_higher_perm_fpr_eq_index_fpr {n : ℕ} (s : Fin (n + 1) → ℝ) (α : ℝ) :
    let _ := Classical.decPred (quantileHigherExceed s α)
    let _ := Classical.decPred (fun π : Equiv.Perm (Fin (n + 1)) =>
      quantileHigherExceed (s ∘ π) α (Fin.last n))
    ((Finset.univ.filter (fun π : Equiv.Perm (Fin (n + 1)) =>
      quantileHigherExceed (s ∘ π) α (Fin.last n))).card : ℝ) /
      (Fintype.card (Equiv.Perm (Fin (n + 1))) : ℝ) =
    ((Finset.univ.filter (quantileHigherExceed s α)).card : ℝ) / ((n + 1 : ℕ) : ℝ) := by
  classical
  intro _ _
  have hperm_iff : ∀ π : Equiv.Perm (Fin (n + 1)),
      quantileHigherExceed (s ∘ π) α (Fin.last n) ↔
        quantileHigherExceed s α (π (Fin.last n)) := by
    intro π
    unfold quantileHigherExceed
    have hcard_eq :
        (Finset.univ.filter (fun j : Fin (n + 1) =>
          j ≠ Fin.last n ∧ s (π (Fin.last n)) ≤ s (π j))).card =
        (Finset.univ.filter (fun k : Fin (n + 1) =>
          k ≠ π (Fin.last n) ∧ s (π (Fin.last n)) ≤ s k)).card := by
      refine Finset.card_bij (fun j _ => π j) ?_ ?_ ?_
      · intro j hj
        rcases Finset.mem_filter.mp hj with ⟨_, hne, hle⟩
        exact Finset.mem_filter.mpr ⟨Finset.mem_univ _, fun heq => hne (π.injective heq), hle⟩
      · intro j₁ _ j₂ _ h; exact π.injective h
      · intro k hk
        rcases Finset.mem_filter.mp hk with ⟨_, hne, hle⟩
        refine ⟨π.symm k, Finset.mem_filter.mpr ⟨Finset.mem_univ _, ?_, ?_⟩, π.apply_symm_apply k⟩
        · intro heq; exact hne (by simpa using congrArg π heq)
        · simpa using hle
    change (Finset.univ.filter (fun j : Fin (n + 1) =>
        j ≠ Fin.last n ∧ s (π (Fin.last n)) ≤ s (π j))).card ≤ _ ↔ _
    rw [hcard_eq]
  let fiber : Fin (n + 1) → Finset (Equiv.Perm (Fin (n + 1))) :=
    fun i => Finset.univ.filter (fun π : Equiv.Perm (Fin (n + 1)) => π (Fin.last n) = i)
  have hfiber_card : ∀ i : Fin (n + 1), (fiber i).card = n.factorial := by
    intro i
    have hbase : (fiber (Fin.last n)).card = n.factorial := by
      have hbij : (fiber (Fin.last n)).card = Fintype.card (Equiv.Perm (Fin n)) := by
        refine Finset.card_bij
          (fun π _ =>
            Equiv.ofBijective
              (fun j : Fin n =>
                have hne : π j.castSucc ≠ Fin.last n := by
                  intro h
                  have : j.castSucc = Fin.last n := by
                    have hmem := (Finset.mem_filter.mp ‹π ∈ fiber (Fin.last n)›).2
                    exact π.injective (h.trans hmem.symm)
                  exact Fin.castSucc_ne_last j this
                (π j.castSucc).castPred hne)
              (by
                refine (Fintype.bijective_iff_injective_and_card _).mpr ⟨?_, rfl⟩
                intro a b hab
                have := congrArg Fin.castSucc hab
                simp only [Fin.castSucc_castPred] at this
                exact Fin.castSucc_injective n (π.injective this)))
          (fun _ _ => Finset.mem_univ _) ?_ ?_
        · intro π₁ h1 π₂ h2 heq
          ext x
          by_cases hx : x = Fin.last n
          · rw [hx, (Finset.mem_filter.mp h1).2, (Finset.mem_filter.mp h2).2]
          · let j := x.castPred hx
            have hj := congrArg (fun σ : Equiv.Perm (Fin n) => (σ j).castSucc) heq
            exact congrArg Fin.val (by simpa [j, Fin.castSucc_castPred] using hj)
        · intro σ _
          let f : Fin (n + 1) → Fin (n + 1) :=
            Fin.lastCases (Fin.last n) (fun j => (σ j).castSucc)
          have hbij_f : Function.Bijective f := by
            refine (Fintype.bijective_iff_injective_and_card f).mpr ⟨?_, rfl⟩
            intro a b hab
            induction a using Fin.lastCases with
            | last =>
                induction b using Fin.lastCases with
                | last => rfl
                | cast jb =>
                    have : Fin.last n = (σ jb).castSucc := by simpa [f] using hab
                    exact absurd this.symm (Fin.castSucc_ne_last _)
            | cast ja =>
                induction b using Fin.lastCases with
                | last =>
                    have : (σ ja).castSucc = Fin.last n := by simpa [f] using hab
                    exact absurd this (Fin.castSucc_ne_last _)
                | cast jb =>
                    have : (σ ja).castSucc = (σ jb).castSucc := by simpa [f] using hab
                    exact congrArg Fin.castSucc (σ.injective (Fin.castSucc_injective n this))
          refine ⟨Equiv.ofBijective f hbij_f,
            Finset.mem_filter.mpr ⟨Finset.mem_univ _, by simp [f]⟩, ?_⟩
          ext j
          simp [f]
      rw [hbij, Fintype.card_perm, Fintype.card_fin]
    have heq_i : (fiber i).card = (fiber (Fin.last n)).card := by
      let τ : Equiv.Perm (Fin (n + 1)) := Equiv.swap (Fin.last n) i
      refine Finset.card_bij (fun π _ => τ * π) ?_ ?_ ?_
      · intro π hπ
        refine Finset.mem_filter.mpr ⟨Finset.mem_univ _, ?_⟩
        simp [Equiv.Perm.mul_apply, (Finset.mem_filter.mp hπ).2, τ]
      · intro π₁ _ π₂ _ h
        exact mul_left_cancel h
      · intro π hπ
        refine ⟨τ * π, Finset.mem_filter.mpr ⟨Finset.mem_univ _, ?_⟩, ?_⟩
        · simp [Equiv.Perm.mul_apply, (Finset.mem_filter.mp hπ).2, τ]
        · ext x; simp [Equiv.Perm.mul_apply, τ]
    rw [heq_i, hbase]
  let idxSet := Finset.univ.filter (quantileHigherExceed s α)
  have hpart : Finset.univ.filter (fun π : Equiv.Perm (Fin (n + 1)) =>
      quantileHigherExceed (s ∘ π) α (Fin.last n)) = idxSet.biUnion fiber := by
    ext π
    simp [idxSet, fiber, hperm_iff]
  have hdisj : (idxSet : Set (Fin (n + 1))).PairwiseDisjoint fiber := by
    intro i₁ _ i₂ _ hne
    show Disjoint (fiber i₁) (fiber i₂)
    rw [Finset.disjoint_left]
    intro π h1 h2
    exact hne ((Finset.mem_filter.mp h1).2.symm.trans (Finset.mem_filter.mp h2).2)
  have hcard_num : (Finset.univ.filter (fun π : Equiv.Perm (Fin (n + 1)) =>
      quantileHigherExceed (s ∘ π) α (Fin.last n))).card = idxSet.card * n.factorial := by
    rw [hpart, Finset.card_biUnion hdisj]
    simp [hfiber_card]
  have hcard_den : Fintype.card (Equiv.Perm (Fin (n + 1))) = (n + 1) * n.factorial := by
    rw [Fintype.card_perm, Fintype.card_fin, Nat.factorial_succ]
  rw [hcard_num, hcard_den]
  have hfac_ne : (n.factorial : ℝ) ≠ 0 := by exact_mod_cast (Nat.factorial_ne_zero n)
  push_cast
  exact mul_div_mul_right (idxSet.card : ℝ) ((n : ℝ) + 1) hfac_ne

end LaserCortex.ConditionalMemory.OnlineWrite
