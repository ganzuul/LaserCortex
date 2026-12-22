import Mathlib
import LaserCortex.ConditionalMemory.TileDither

/-!
# BridgeDither — Hierarchy invariance groups, 2-coordinate bridge NSR, and gate stability

Lean-first formalization of the block-linear bridge read path in
`pleio/model.py` (`EngramRead.forward` and `engram_gate_apply`) together with
the exact invariance group tower across the memory hierarchy levels:

1. **Level 2a — Unordered linear gather (`S_n × ℝ_{>0}`):**
   `coherence_perm_invariant`, `coherence_pos_scale_invariant`, plus negative
   control `runCount_not_perm_invariant` showing `ΣΔ` breaks `S_K`.
2. **Level 2b — Spectral-band Young-subgroup symmetry (`∏_m S_{|B_m|}`):**
   `coordBandMSE_young_perm_invariant`, plus negative control
   `coordBandMSE_cross_band_swap_worse` showing swapping a high-weight
   coordinate with a low-weight coordinate across unequal bit-width bands
   strictly increases distortion.
3. **Level 1↔2 — Block-linear bridge gauge (`GL(d)^H ⋊ S_H`) &
   conformal-orthogonal subgroup (`(ℝ_{>0} × O(d))^H ⋊ S_H`):**
   `l2Sq_orthog_mulVec`, `frobSq_mul_orthog`, `frobSq_orthog_mul`,
   `bridgeSum_gl_gauge_invariant`, `bridgeSum_head_perm_invariant`,
   `bridgeCoherence_head_perm_invariant`, `bridgeSubspaceGain_head_perm_invariant`,
   `bridge_conformal_orthog_invariance`, `bridge_output_orthog_invariance`.
4. **2-coordinate bridge NSR law & orthogonal basis MSE:**
   `bridgeCoherence_nonneg`, `bridgeCoherence_le_heads`,
   `bridgeSubspaceGain_nonneg`, `bridge_kernel_annihilation`,
   `bridge_single_head_isotropic_mse`, `bridge_basis_diag_mse`,
   `bridge_expected_nsr_eq`, `bridge_expected_nsr_le`.
5. **Deterministic SVD-column Parseval & prefix truncation:**
   `colEnergy_nonneg`, `sum_colEnergy_eq_frobSq`, `orthog_cols_l2Sq_mulVec`,
   `svd_prefix_truncation_exact`.
6. **Per-band continuous water-filling optimality (weighted AM-GM):**
   `band_alloc_mse_lower_bound`, `bandOptBits_budget`,
   `bandOptBits_equalizes_error`, `bandOptBits_achieves_lower_bound`,
   `band_alloc_gain_eq_am_div_gm`, `band_alloc_gain_ge_one`,
   `band_alloc_bits_saved`.
7. **Crest-factor inflation & per-band scale dominance:**
   `bandMaxSq_mono`, `per_band_scale_mse_le_global`,
   `per_band_scale_mse_lt_global`, `crest_factor_l2Sq_bounds`.
8. **Level 0 — Gate interface (`engram_gate_apply`):**
   `exactRmsDot_pos_scale_invariant`, `engram_gate_output_bound`,
   `realSigmoid_mem_Ioo`, `realSigmoid_lipschitz_quarter`,
   `signedSqrt_clamp_slope`.
9. **Overflow-safe RMS gate invariance & coupled `[W_K; W_V]` bound (`CM-55`):**
   `safeRmsDot_denom_invariant`, `safeRmsDot_zero_eps_eq_exactRmsDot`,
   `signedSqrtClamped_same_sign_lipschitz`, `signedSqrtClamped_global_bound`,
   `unit_vec_diff_bound`, `exactRmsDot_key_diff_bound`,
   `engram_kv_coupled_output_bound_same_sign`,
   `engram_kv_coupled_output_bound_global`.
10. **Disjoint-head table-level SVD fusion (`CM-56`):**
    `disjoint_head_table_rotation_exact`,
    `disjoint_head_table_gather_rotation_exact`.
11. **Discrete RTN/SR uniform quantizer & FP16 scale-rounding envelope (`CM-57`):**
    `rtn_pointwise_error_le`, `rtn_clipped_error_le`,
    `sr_bernoulli_unbiased_and_var_le`, `rtn_sq_err_le_sr_var`,
    `symmetric_quant_levels_ratio`, `symmetric_quant_levels_ratio_ge2`,
    `zero_bit_cutoff_dominates`, `fp16_scale_rounding_rtn_envelope`.

All theorems are proved cleanly over exact reals with zero sorries and zero
compiler-trust axioms (standard three axioms only: `propext`,
`Classical.choice`, `Quot.sound`).

## Honest boundaries (Hypothesized / Not formalized)

- `exactRmsDot` models the ideal `eps = 0` RMS-normalized dot product
  (including the `√D` factor matching `pleio/model.py:211-213`);
  `safeRmsDot_denom_invariant` certifies exact-real invariance of the `> 1e15`
  scaling branch for arbitrary `dx, dk > 0` and `eps ≥ 0`, while IEEE-754 fp32
  underflow (`eps / x_denom²`), `0 * inf = NaN`, and non-finite inputs remain
  outside this module (`# UNPROVEN:` in `pleio/model.py:202`).
- `torch.copysign(..., dot)` in `pleio/model.py:214` evaluates `-0.0` to `-√c`
  and `+0.0` to `+√c`, a `2√c` discontinuity at `0`; `signedSqrtClamped_global_bound`
  and `engram_kv_coupled_output_bound_global` hold unconditionally for both
  tie-breakings at `0`.
- `rtn_sq_err_le_sr_var` holds pointwise per coordinate; it does NOT imply RTN
  dominates SR under linear accumulation across tiles/heads, where SR's
  unbiasedness enables `1/γ` variance cancellation while correlated RTN biases
  can add coherently.
- `zero_bit_cutoff_dominates` certifies the exact weighted truncation-vs-quantization
  crossover; the `val <= 1.0` heuristic in `order2_svd_layer2_eval.py:201` is
  empirical once `16/gs` FP16 scale bits are accounted for.
- `fp16_scale_rounding_rtn_envelope` handles normal multiplicative scale error
  `ŝ ∈ [(1-δ)s, (1+δ)s]` including downward clipping overload; subnormal /
  `step16 == 0` fallback remains outside this module.
- `bridge_expected_nsr_eq` assumes coordinate-isotropic, cross-head
  uncorrelated random dither on a fixed query `(W, v)`; deterministic hashing
  and adaptive routing remain outside this module.
- `bridge_basis_diag_mse` quantifies over any orthogonal `Q ∈ O(d)` (e.g.
  SVD right-singular basis `V_hᵀ`); SVD existence itself is not re-proved here.
- `svd_prefix_truncation_exact` is a **deterministic realization** theorem
  (holds for fixed pack-time dither or round-to-nearest, closing the
  randomized-`FinProb` gap in `TileDither.lean`).
- `bandOptBits` solves the continuous unconstrained rate-distortion model
  `∑ n_m w_m 4^(-b_m)` over strictly positive non-nullspace weights `w_m > 0`
  (rank-deficient/nullspace coordinates `σ_c = 0` are peeled off first via
  `bridge_kernel_annihilation`). Discrete codecs clamp `b_m ≥ 0`, round to
  integer bits, pay `16/gs` bpp FP16 scale overhead on active bands, and
  switch `b_m = 0` to deterministic truncation energy via
  `svd_prefix_truncation_exact`; uniform `2^b`-level quantizers scale as
  `(2^b - 1)⁻¹` rather than exact `2⁻ᵇ`.
- `per_band_scale_mse_le_global` compares per-band vs global max-abs scaling
  at equal bit-width (omitting extra scale bytes); `crest_factor_l2Sq_bounds`
  bounds worst-case single-scale inflation up to `d×`.

Register: `engram-lse/docs/CLAIMS.md` (`CM-39`, `CM-41`–`CM-48`; `CM-40` retired).
-/

namespace LaserCortex.ConditionalMemory.BridgeDither

open scoped BigOperators Matrix
open LaserCortex.ConditionalMemory.TileDither

/-! ### 1. Coordinate Euclidean / Frobenius Infrastructure & Bridge Coordinates -/

/-- Squared Euclidean norm on `Fin d → ℝ`. -/
def l2Sq {d : ℕ} (x : Fin d → ℝ) : ℝ :=
  ∑ i : Fin d, (x i) ^ 2

/-- Squared Frobenius norm of a real `D × d` matrix. -/
def frobSq {D d : ℕ} (W : Matrix (Fin D) (Fin d) ℝ) : ℝ :=
  ∑ r : Fin D, ∑ c : Fin d, (W r c) ^ 2

/-- Block-linear bridge output `∑_h W_h v_h`. -/
def bridgeSum {H D d : ℕ} (W : Fin H → Matrix (Fin D) (Fin d) ℝ) (v : Fin H → Fin d → ℝ) :
    Fin D → ℝ :=
  ∑ h : Fin H, (W h).mulVec (v h)

/-- Sum of per-head projected energies `∑_h ‖W_h v_h‖²`. -/
def bridgeProjEnergy {H D d : ℕ} (W : Fin H → Matrix (Fin D) (Fin d) ℝ) (v : Fin H → Fin d → ℝ) :
    ℝ :=
  ∑ h : Fin H, l2Sq ((W h).mulVec (v h))

/-- Cross-head bridge coherence ratio `γ_W(v) = ‖∑_h W_h v_h‖² / ∑_h ‖W_h v_h‖²`. -/
noncomputable def bridgeCoherence {H D d : ℕ} (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) : ℝ :=
  l2Sq (bridgeSum W v) / bridgeProjEnergy W v

/-- Isotropic-noise projected floor `∑_h (‖W_h‖_F² / d) ‖v_h‖²`. -/
noncomputable def bridgeIsoFloor {H D d : ℕ} (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) : ℝ :=
  ∑ h : Fin H, (frobSq (W h) / (d : ℝ)) * l2Sq (v h)

/-- Subspace alignment gain `ᾱ_W(v) = ∑_h ‖W_h v_h‖² / ∑_h (‖W_h‖_F² / d) ‖v_h‖²`. -/
noncomputable def bridgeSubspaceGain {H D d : ℕ} (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) : ℝ :=
  bridgeProjEnergy W v / bridgeIsoFloor W v

theorem l2Sq_nonneg {d : ℕ} (x : Fin d → ℝ) : 0 ≤ l2Sq x :=
  Finset.sum_nonneg fun _ _ => sq_nonneg _

theorem frobSq_nonneg {D d : ℕ} (W : Matrix (Fin D) (Fin d) ℝ) : 0 ≤ frobSq W :=
  Finset.sum_nonneg fun _ _ => Finset.sum_nonneg fun _ _ => sq_nonneg _

theorem bridgeProjEnergy_nonneg {H D d : ℕ} (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) : 0 ≤ bridgeProjEnergy W v :=
  Finset.sum_nonneg fun _ _ => l2Sq_nonneg _

theorem bridgeIsoFloor_nonneg {H D d : ℕ} (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) : 0 ≤ bridgeIsoFloor W v :=
  Finset.sum_nonneg fun _ _ => mul_nonneg (div_nonneg (frobSq_nonneg _) (Nat.cast_nonneg _))
    (l2Sq_nonneg _)

theorem bridgeCoherence_nonneg {H D d : ℕ} (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) : 0 ≤ bridgeCoherence W v :=
  div_nonneg (l2Sq_nonneg _) (bridgeProjEnergy_nonneg _ _)

theorem bridgeSubspaceGain_nonneg {H D d : ℕ} (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) : 0 ≤ bridgeSubspaceGain W v :=
  div_nonneg (bridgeProjEnergy_nonneg _ _) (bridgeIsoFloor_nonneg _ _)

theorem bridgeCoherence_le_heads {H D d : ℕ} (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) : bridgeCoherence W v ≤ (H : ℝ) := by
  unfold bridgeCoherence
  by_cases hE : bridgeProjEnergy W v = 0
  · simp [hE]
  · have hEpos : 0 < bridgeProjEnergy W v :=
      lt_of_le_of_ne (bridgeProjEnergy_nonneg W v) (Ne.symm hE)
    rw [div_le_iff₀ hEpos]
    unfold l2Sq bridgeSum bridgeProjEnergy
    calc ∑ r : Fin D, ((∑ h : Fin H, (W h).mulVec (v h)) r) ^ 2
        = ∑ r : Fin D, (∑ h : Fin H, (W h).mulVec (v h) r) ^ 2 := by
            refine Finset.sum_congr rfl fun r _ => ?_
            simp [Finset.sum_apply]
      _ ≤ ∑ r : Fin D, (H : ℝ) * ∑ h : Fin H, ((W h).mulVec (v h) r) ^ 2 := by
            refine Finset.sum_le_sum fun r _ => ?_
            have hcs := sq_sum_le_card_mul_sum_sq (s := (Finset.univ : Finset (Fin H)))
              (f := fun h => (W h).mulVec (v h) r)
            simpa [Fintype.card_fin] using hcs
      _ = (H : ℝ) * ∑ h : Fin H, ∑ r : Fin D, ((W h).mulVec (v h) r) ^ 2 := by
            rw [← Finset.mul_sum, Finset.sum_comm]

/-! ### 2. Exact Invariance Group Tower Across Hierarchy Levels -/

/-! #### Level 2a: Unordered linear gather (`S_n × ℝ_{>0}`) & `ΣΔ` symmetry breaking -/

theorem coherence_perm_invariant {n : ℕ} {E : Type*}
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (π : Equiv.Perm (Fin n)) (w : Fin n → ℝ) (v : Fin n → E) :
    coherence Finset.univ (w ∘ π) (v ∘ π) = coherence Finset.univ w v := by
  unfold coherence weightedSum weightedEnergy
  have h1 : ∑ i : Fin n, (w ∘ π) i • (v ∘ π) i = ∑ i : Fin n, w i • v i :=
    Equiv.sum_comp π (fun i => w i • v i)
  have h2 : ∑ i : Fin n, ((w ∘ π) i) ^ 2 * ‖(v ∘ π) i‖ ^ 2 =
      ∑ i : Fin n, (w i) ^ 2 * ‖v i‖ ^ 2 :=
    Equiv.sum_comp π (fun i => (w i) ^ 2 * ‖v i‖ ^ 2)
  rw [h1, h2]

theorem coherence_pos_scale_invariant {ι E : Type*} [DecidableEq ι]
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (S : Finset ι) (w : ι → ℝ) (v : ι → E) {c : ℝ} (hc : 0 < c) :
    coherence S w (fun i => c • v i) = coherence S w v := by
  unfold coherence weightedSum weightedEnergy
  have hsum : ∑ i ∈ S, w i • (c • v i) = c • ∑ i ∈ S, w i • v i := by
    rw [Finset.smul_sum]
    refine Finset.sum_congr rfl fun i _ => ?_
    rw [smul_smul, smul_smul, mul_comm]
  have hen : ∑ i ∈ S, (w i) ^ 2 * ‖c • v i‖ ^ 2 = c ^ 2 * ∑ i ∈ S, (w i) ^ 2 * ‖v i‖ ^ 2 := by
    rw [Finset.mul_sum]
    refine Finset.sum_congr rfl fun i _ => ?_
    rw [norm_smul, Real.norm_eq_abs, abs_of_pos hc, mul_pow]
    ring
  rw [hsum, hen, norm_smul, Real.norm_eq_abs, abs_of_pos hc, mul_pow]
  have hc2 : c ^ 2 ≠ 0 := pow_ne_zero 2 (ne_of_gt hc)
  rw [mul_div_mul_left _ _ hc2]

/-- Negative control: `ΣΔ` run-count fragmentation is *not* `S_K`-invariant. -/
theorem runCount_not_perm_invariant :
    let S₁ : Finset ℕ := {0, 1}
    let S₂ : Finset ℕ := S₁.map (Equiv.swap 1 2).toEmbedding
    runCount S₁ = 1 ∧ runCount S₂ = 2 ∧ runCount S₁ ≠ runCount S₂ := by
  decide

/-! #### Level 1↔2: Bridge gauge group (`GL(d)^H ⋊ S_H`) & conformal-orthogonal subgroup -/

theorem l2Sq_eq_dotProduct {d : ℕ} (x : Fin d → ℝ) :
    l2Sq x = dotProduct x x := by
  unfold l2Sq dotProduct
  refine Finset.sum_congr rfl fun i _ => pow_two (x i)

theorem l2Sq_orthog_mulVec {d : ℕ} {Q : Matrix (Fin d) (Fin d) ℝ}
    (hQ : Q ∈ Matrix.orthogonalGroup (Fin d) ℝ) (v : Fin d → ℝ) :
    l2Sq (Q.mulVec v) = l2Sq v := by
  rw [l2Sq_eq_dotProduct, l2Sq_eq_dotProduct]
  have hQtQ : Qᵀ * Q = 1 := (Matrix.mem_orthogonalGroup_iff' (A := Q)).mp hQ
  calc dotProduct (Q.mulVec v) (Q.mulVec v)
      = dotProduct v (Qᵀ.mulVec (Q.mulVec v)) := by
          rw [dotProduct_comm, Matrix.dotProduct_mulVec]
          rw [show (Q.mulVec v) ᵥ* Q = Qᵀ.mulVec (Q.mulVec v) by
            ext i; simp [Matrix.vecMul, Matrix.mulVec, dotProduct, mul_comm]]
          rw [dotProduct_comm]
    _ = dotProduct v ((Qᵀ * Q).mulVec v) := by
          rw [Matrix.mulVec_mulVec]
    _ = dotProduct v v := by
          rw [hQtQ, Matrix.one_mulVec]

theorem frobSq_eq_trace_mul_transpose {D d : ℕ} (W : Matrix (Fin D) (Fin d) ℝ) :
    frobSq W = Matrix.trace (W * Wᵀ) := by
  unfold frobSq Matrix.trace Matrix.diag
  refine Finset.sum_congr rfl fun r _ => ?_
  simp [Matrix.mul_apply, Matrix.transpose_apply, pow_two]

theorem frobSq_eq_trace_transpose_mul {D d : ℕ} (W : Matrix (Fin D) (Fin d) ℝ) :
    frobSq W = Matrix.trace (Wᵀ * W) := by
  rw [frobSq_eq_trace_mul_transpose, Matrix.trace_mul_comm]

theorem frobSq_mul_orthog {D d : ℕ} (W : Matrix (Fin D) (Fin d) ℝ)
    {Q : Matrix (Fin d) (Fin d) ℝ} (hQ : Q ∈ Matrix.orthogonalGroup (Fin d) ℝ) :
    frobSq (W * Q) = frobSq W := by
  rw [frobSq_eq_trace_mul_transpose, frobSq_eq_trace_mul_transpose]
  have hQQt : Q * Qᵀ = 1 := (Matrix.mem_orthogonalGroup_iff (A := Q)).mp hQ
  rw [Matrix.transpose_mul, ← Matrix.mul_assoc, Matrix.mul_assoc W Q Qᵀ, hQQt, Matrix.mul_one]

theorem frobSq_orthog_mul {D d : ℕ} {U : Matrix (Fin D) (Fin D) ℝ}
    (hU : U ∈ Matrix.orthogonalGroup (Fin D) ℝ) (W : Matrix (Fin D) (Fin d) ℝ) :
    frobSq (U * W) = frobSq W := by
  rw [frobSq_eq_trace_transpose_mul, frobSq_eq_trace_transpose_mul]
  have hUtU : Uᵀ * U = 1 := (Matrix.mem_orthogonalGroup_iff' (A := U)).mp hU
  rw [Matrix.transpose_mul, ← Matrix.mul_assoc, Matrix.mul_assoc Wᵀ Uᵀ U, hUtU, Matrix.mul_one]

theorem bridgeSum_gl_gauge_invariant {H D d : ℕ}
    (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ)
    (g : Fin H → Matrix.GeneralLinearGroup (Fin d) ℝ) :
    bridgeSum (fun h => W h * (g h)⁻¹.val) (fun h => (g h).val.mulVec (v h)) =
      bridgeSum W v := by
  unfold bridgeSum
  refine Finset.sum_congr rfl fun h _ => ?_
  rw [Matrix.mulVec_mulVec, Matrix.mul_assoc]
  have hinv : (g h)⁻¹.val * (g h).val = 1 := by
    show ((g h)⁻¹ * g h).val = 1
    rw [inv_mul_cancel]; rfl
  rw [hinv, Matrix.mul_one]

theorem bridgeSum_head_perm_invariant {H D d : ℕ}
    (π : Equiv.Perm (Fin H))
    (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) :
    bridgeSum (W ∘ π) (v ∘ π) = bridgeSum W v :=
  Equiv.sum_comp π (fun h => (W h).mulVec (v h))

theorem bridgeCoherence_head_perm_invariant {H D d : ℕ}
    (π : Equiv.Perm (Fin H))
    (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) :
    bridgeCoherence (W ∘ π) (v ∘ π) = bridgeCoherence W v := by
  unfold bridgeCoherence bridgeProjEnergy
  have h1 : ∑ h : Fin H, l2Sq ((W ∘ π) h *ᵥ (v ∘ π) h) = ∑ h : Fin H, l2Sq ((W h) *ᵥ (v h)) :=
    Equiv.sum_comp π (fun h => l2Sq ((W h).mulVec (v h)))
  rw [bridgeSum_head_perm_invariant, h1]

theorem bridgeSubspaceGain_head_perm_invariant {H D d : ℕ}
    (π : Equiv.Perm (Fin H))
    (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) :
    bridgeSubspaceGain (W ∘ π) (v ∘ π) = bridgeSubspaceGain W v := by
  unfold bridgeSubspaceGain bridgeProjEnergy bridgeIsoFloor
  have h1 : ∑ h : Fin H, l2Sq ((W ∘ π) h *ᵥ (v ∘ π) h) = ∑ h : Fin H, l2Sq ((W h) *ᵥ (v h)) :=
    Equiv.sum_comp π (fun h => l2Sq ((W h).mulVec (v h)))
  have h2 : ∑ h : Fin H, frobSq ((W ∘ π) h) / (d : ℝ) * l2Sq ((v ∘ π) h) =
      ∑ h : Fin H, frobSq (W h) / (d : ℝ) * l2Sq (v h) :=
    Equiv.sum_comp π (fun h => (frobSq (W h) / (d : ℝ)) * l2Sq (v h))
  rw [h1, h2]

theorem frobSq_smul {D d : ℕ} (a : ℝ) (W : Matrix (Fin D) (Fin d) ℝ) :
    frobSq (a • W) = a ^ 2 * frobSq W := by
  unfold frobSq
  rw [Finset.mul_sum]
  refine Finset.sum_congr rfl fun r _ => ?_
  rw [Finset.mul_sum]
  refine Finset.sum_congr rfl fun c _ => ?_
  simp [Matrix.smul_apply, mul_pow]

theorem l2Sq_smul {d : ℕ} (a : ℝ) (v : Fin d → ℝ) :
    l2Sq (a • v) = a ^ 2 * l2Sq v := by
  unfold l2Sq
  rw [Finset.mul_sum]
  refine Finset.sum_congr rfl fun i _ => ?_
  simp [mul_pow]

theorem bridge_conformal_orthog_invariance {H D d : ℕ}
    (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ)
    (c : Fin H → ℝ) (hc : ∀ h, 0 < c h)
    (Q : Fin H → Matrix (Fin d) (Fin d) ℝ)
    (hQ : ∀ h, Q h ∈ Matrix.orthogonalGroup (Fin d) ℝ) :
    let W' : Fin H → Matrix (Fin D) (Fin d) ℝ := fun h => (c h)⁻¹ • (W h * (Q h)ᵀ)
    let v' : Fin H → Fin d → ℝ := fun h => c h • ((Q h).mulVec (v h))
    bridgeSum W' v' = bridgeSum W v ∧
    bridgeCoherence W' v' = bridgeCoherence W v ∧
    bridgeSubspaceGain W' v' = bridgeSubspaceGain W v := by
  intro W' v'
  have hhead : ∀ h : Fin H, (W' h).mulVec (v' h) = (W h).mulVec (v h) := by
    intro h
    simp only [W', v', Matrix.smul_mulVec, Matrix.mulVec_smul, smul_smul]
    rw [mul_inv_cancel₀ (ne_of_gt (hc h)), one_smul]
    rw [Matrix.mulVec_mulVec, Matrix.mul_assoc, (Matrix.mem_orthogonalGroup_iff' (A := Q h)).mp (hQ h),
      Matrix.mul_one]
  have hsum : bridgeSum W' v' = bridgeSum W v := by
    unfold bridgeSum
    exact Finset.sum_congr rfl fun h _ => hhead h
  have hproj : bridgeProjEnergy W' v' = bridgeProjEnergy W v := by
    unfold bridgeProjEnergy
    exact Finset.sum_congr rfl fun h _ => by rw [hhead h]
  have hiso : bridgeIsoFloor W' v' = bridgeIsoFloor W v := by
    unfold bridgeIsoFloor
    refine Finset.sum_congr rfl fun h _ => ?_
    have hQt_mem : (Q h)ᵀ ∈ Matrix.orthogonalGroup (Fin d) ℝ := by
      rw [Matrix.mem_orthogonalGroup_iff, Matrix.transpose_transpose]
      exact (Matrix.mem_orthogonalGroup_iff' (A := Q h)).mp (hQ h)
    simp only [W', v', frobSq_smul, frobSq_mul_orthog (W h) hQt_mem,
      l2Sq_smul, l2Sq_orthog_mulVec (hQ h)]
    have hc_ne : c h ≠ 0 := ne_of_gt (hc h)
    field_simp [hc_ne]
  refine ⟨hsum, ?_, ?_⟩
  · unfold bridgeCoherence; rw [hsum, hproj]
  · unfold bridgeSubspaceGain; rw [hproj, hiso]

theorem bridge_output_orthog_invariance {H D d : ℕ}
    (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ)
    {U : Matrix (Fin D) (Fin D) ℝ} (hU : U ∈ Matrix.orthogonalGroup (Fin D) ℝ) :
    let W' : Fin H → Matrix (Fin D) (Fin d) ℝ := fun h => U * W h
    l2Sq (bridgeSum W' v) = l2Sq (bridgeSum W v) ∧
    bridgeCoherence W' v = bridgeCoherence W v ∧
    bridgeSubspaceGain W' v = bridgeSubspaceGain W v := by
  intro W'
  have hsum : bridgeSum W' v = U.mulVec (bridgeSum W v) := by
    unfold bridgeSum W'
    rw [Matrix.mulVec_sum]
    refine Finset.sum_congr rfl fun h _ => (Matrix.mulVec_mulVec (v h) U (W h)).symm
  have hnorm : l2Sq (bridgeSum W' v) = l2Sq (bridgeSum W v) := by
    rw [hsum, l2Sq_orthog_mulVec hU]
  have hproj : bridgeProjEnergy W' v = bridgeProjEnergy W v := by
    unfold bridgeProjEnergy W'
    refine Finset.sum_congr rfl fun h _ => ?_
    rw [← Matrix.mulVec_mulVec, l2Sq_orthog_mulVec hU]
  have hiso : bridgeIsoFloor W' v = bridgeIsoFloor W v := by
    unfold bridgeIsoFloor W'
    refine Finset.sum_congr rfl fun h _ => by rw [frobSq_orthog_mul hU]
  refine ⟨hnorm, ?_, ?_⟩
  · unfold bridgeCoherence; rw [hnorm, hproj]
  · unfold bridgeSubspaceGain; rw [hproj, hiso]

/-! ### 3. Bridge-Projected NSR Law, Nullspace Exactness & Orthogonal Basis MSE -/

theorem bridge_kernel_annihilation {H D d : ℕ}
    (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v_par v_perp : Fin H → Fin d → ℝ)
    (hker : ∀ h : Fin H, (W h).mulVec (v_perp h) = 0) :
    bridgeSum W (fun h => v_par h + v_perp h) = bridgeSum W v_par := by
  unfold bridgeSum
  refine Finset.sum_congr rfl fun h _ => ?_
  rw [Matrix.mulVec_add, hker h, add_zero]

private theorem expect_l2Sq_mulVec_diag {Ω : Type*} [Fintype Ω] {D d : ℕ}
    (μ : FinProb Ω) (A : Matrix (Fin D) (Fin d) ℝ) (η : Ω → Fin d → ℝ) (σsq : Fin d → ℝ)
    (hcov : ∀ r s : Fin d, r ≠ s → μ.expect (fun ω => η ω r * η ω s) = 0)
    (hvar : ∀ c : Fin d, μ.expect (fun ω => (η ω c) ^ 2) = σsq c) :
    μ.expect (fun ω => l2Sq (A.mulVec (η ω))) =
      ∑ c : Fin d, (∑ a : Fin D, (A a c) ^ 2) * σsq c := by
  unfold l2Sq
  rw [μ.expect_sum]
  have hrow : ∀ a : Fin D,
      μ.expect (fun ω => (A.mulVec (η ω) a) ^ 2) = ∑ c : Fin d, (A a c) ^ 2 * σsq c := by
    intro a
    have hexp : ∀ ω : Ω, (A.mulVec (η ω) a) ^ 2 =
        ∑ r : Fin d, ∑ s : Fin d, (A a r * A a s) * (η ω r * η ω s) := by
      intro ω
      simp only [Matrix.mulVec, dotProduct, pow_two, Finset.sum_mul, Finset.mul_sum]
      refine Finset.sum_congr rfl fun r _ => Finset.sum_congr rfl fun s _ => by ring
    simp_rw [hexp]
    rw [μ.expect_sum]
    refine Finset.sum_congr rfl fun r _ => ?_
    rw [μ.expect_sum, Finset.sum_eq_single r]
    · rw [μ.expect_const_mul]
      have hsq : μ.expect (fun ω => η ω r * η ω r) = σsq r := by
        simpa [pow_two] using hvar r
      rw [hsq]; ring
    · intro s _ hsr
      rw [μ.expect_const_mul, hcov r s (Ne.symm hsr), mul_zero]
    · intro hr; exact absurd (Finset.mem_univ r) hr
  simp_rw [hrow]
  rw [Finset.sum_comm]
  refine Finset.sum_congr rfl fun c _ => (Finset.sum_mul ..).symm

theorem bridge_single_head_isotropic_mse {Ω : Type*} [Fintype Ω] {D d : ℕ}
    (μ : FinProb Ω) (W : Matrix (Fin D) (Fin d) ℝ) (η : Ω → Fin d → ℝ) (σsq : ℝ)
    (hcov : ∀ r s : Fin d, r ≠ s → μ.expect (fun ω => η ω r * η ω s) = 0)
    (hvar : ∀ c : Fin d, μ.expect (fun ω => (η ω c) ^ 2) = σsq) :
    μ.expect (fun ω => l2Sq (W.mulVec (η ω))) = σsq * frobSq W := by
  rw [expect_l2Sq_mulVec_diag μ W η (fun _ => σsq) hcov hvar, ← Finset.sum_mul, frobSq,
    Finset.sum_comm, mul_comm]

theorem bridge_basis_diag_mse {Ω : Type*} [Fintype Ω] {D d : ℕ}
    (μ : FinProb Ω) (W : Matrix (Fin D) (Fin d) ℝ)
    (Q : Matrix (Fin d) (Fin d) ℝ)
    (η_hat : Ω → Fin d → ℝ) (σsq : Fin d → ℝ)
    (hcov : ∀ r s : Fin d, r ≠ s → μ.expect (fun ω => η_hat ω r * η_hat ω s) = 0)
    (hvar : ∀ c : Fin d, μ.expect (fun ω => (η_hat ω c) ^ 2) = σsq c) :
    μ.expect (fun ω => l2Sq (W.mulVec (Qᵀ.mulVec (η_hat ω)))) =
      ∑ c : Fin d, (∑ a : Fin D, ((W * Qᵀ) a c) ^ 2) * σsq c := by
  have heq : (fun ω => l2Sq (W.mulVec (Qᵀ.mulVec (η_hat ω)))) =
      (fun ω => l2Sq ((W * Qᵀ).mulVec (η_hat ω))) := by
    funext ω; rw [Matrix.mulVec_mulVec]
  rw [heq]
  exact expect_l2Sq_mulVec_diag μ (W * Qᵀ) η_hat σsq hcov hvar

private theorem expect_bridgeSum_uncorr {Ω : Type*} [Fintype Ω] {H D d : ℕ}
    (μ : FinProb Ω) (W : Fin H → Matrix (Fin D) (Fin d) ℝ) (η : Fin H → Ω → Fin d → ℝ)
    (h_cross : ∀ h₁ h₂ : Fin H, h₁ ≠ h₂ →
      μ.expect (fun ω => dotProduct ((W h₁).mulVec (η h₁ ω)) ((W h₂).mulVec (η h₂ ω))) = 0) :
    μ.expect (fun ω => l2Sq (bridgeSum W (fun h => η h ω))) =
      ∑ h : Fin H, μ.expect (fun ω => l2Sq ((W h).mulVec (η h ω))) := by
  have hexp : ∀ ω : Ω, l2Sq (bridgeSum W (fun h => η h ω)) =
      ∑ h₁ : Fin H, ∑ h₂ : Fin H, dotProduct ((W h₁).mulVec (η h₁ ω)) ((W h₂).mulVec (η h₂ ω)) := by
    intro ω
    rw [l2Sq_eq_dotProduct]
    unfold bridgeSum
    rw [sum_dotProduct]
    refine Finset.sum_congr rfl fun h₁ _ => dotProduct_sum _ _ _
  simp_rw [hexp]
  rw [μ.expect_sum]
  refine Finset.sum_congr rfl fun h₁ _ => ?_
  rw [μ.expect_sum, Finset.sum_eq_single h₁]
  · simp_rw [← l2Sq_eq_dotProduct]
  · intro h₂ _ h₂₁
    exact h_cross h₁ h₂ (Ne.symm h₂₁)
  · intro h; exact absurd (Finset.mem_univ h₁) h

/-- **Exact 2-coordinate bridge cancellation law:**
`NSR_kv = ν² / (γ_W(v) · ᾱ_W(v))` under cross-head uncorrelated,
coordinate-isotropic dither with per-coordinate variance `(ν² / d) ‖v_h‖²`. -/
theorem bridge_expected_nsr_eq {Ω : Type*} [Fintype Ω] {H D d : ℕ}
    (μ : FinProb Ω) (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) (η : Fin H → Ω → Fin d → ℝ) (ν : ℝ)
    (hy : 0 < l2Sq (bridgeSum W v))
    (hproj : 0 < bridgeProjEnergy W v)
    (hiso : 0 < bridgeIsoFloor W v)
    (h_cross : ∀ h₁ h₂ : Fin H, h₁ ≠ h₂ →
      μ.expect (fun ω => dotProduct ((W h₁).mulVec (η h₁ ω)) ((W h₂).mulVec (η h₂ ω))) = 0)
    (h_cov : ∀ h : Fin H, ∀ r s : Fin d, r ≠ s → μ.expect (fun ω => η h ω r * η h ω s) = 0)
    (h_var : ∀ h : Fin H, ∀ r : Fin d, μ.expect (fun ω => (η h ω r) ^ 2) =
      (ν ^ 2 / (d : ℝ)) * l2Sq (v h)) :
    μ.expect (fun ω => l2Sq (bridgeSum W (fun h => η h ω))) / l2Sq (bridgeSum W v) =
      ν ^ 2 / (bridgeCoherence W v * bridgeSubspaceGain W v) := by
  have hnum : μ.expect (fun ω => l2Sq (bridgeSum W (fun h => η h ω))) =
      ν ^ 2 * bridgeIsoFloor W v := by
    rw [expect_bridgeSum_uncorr μ W η h_cross]
    unfold bridgeIsoFloor
    rw [Finset.mul_sum]
    refine Finset.sum_congr rfl fun h _ => ?_
    rw [bridge_single_head_isotropic_mse μ (W h) (η h) ((ν ^ 2 / (d : ℝ)) * l2Sq (v h))
      (h_cov h) (h_var h)]
    ring
  rw [hnum]
  unfold bridgeCoherence bridgeSubspaceGain
  field_simp [ne_of_gt hy, ne_of_gt hproj, ne_of_gt hiso]

/-- Inequality version of the 2-coordinate bridge cancellation law. -/
theorem bridge_expected_nsr_le {Ω : Type*} [Fintype Ω] {H D d : ℕ}
    (μ : FinProb Ω) (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (v : Fin H → Fin d → ℝ) (η : Fin H → Ω → Fin d → ℝ) (ν : ℝ)
    (hy : 0 < l2Sq (bridgeSum W v))
    (hproj : 0 < bridgeProjEnergy W v)
    (hiso : 0 < bridgeIsoFloor W v)
    (h_cross : ∀ h₁ h₂ : Fin H, h₁ ≠ h₂ →
      μ.expect (fun ω => dotProduct ((W h₁).mulVec (η h₁ ω)) ((W h₂).mulVec (η h₂ ω))) = 0)
    (h_cov : ∀ h : Fin H, ∀ r s : Fin d, r ≠ s → μ.expect (fun ω => η h ω r * η h ω s) = 0)
    (h_var : ∀ h : Fin H, ∀ r : Fin d, μ.expect (fun ω => (η h ω r) ^ 2) ≤
      (ν ^ 2 / (d : ℝ)) * l2Sq (v h)) :
    μ.expect (fun ω => l2Sq (bridgeSum W (fun h => η h ω))) / l2Sq (bridgeSum W v) ≤
      ν ^ 2 / (bridgeCoherence W v * bridgeSubspaceGain W v) := by
  have hnum : μ.expect (fun ω => l2Sq (bridgeSum W (fun h => η h ω))) ≤
      ν ^ 2 * bridgeIsoFloor W v := by
    rw [expect_bridgeSum_uncorr μ W η h_cross]
    unfold bridgeIsoFloor
    rw [Finset.mul_sum]
    refine Finset.sum_le_sum fun h _ => ?_
    rw [expect_l2Sq_mulVec_diag μ (W h) (η h) (fun r => μ.expect (fun ω => (η h ω r) ^ 2))
      (h_cov h) (fun _ => rfl)]
    calc ∑ c : Fin d, (∑ a : Fin D, (W h a c) ^ 2) * μ.expect (fun ω => (η h ω c) ^ 2)
        ≤ ∑ c : Fin d, (∑ a : Fin D, (W h a c) ^ 2) * ((ν ^ 2 / (d : ℝ)) * l2Sq (v h)) := by
            refine Finset.sum_le_sum fun c _ => ?_
            exact mul_le_mul_of_nonneg_left (h_var h c) (Finset.sum_nonneg fun _ _ => sq_nonneg _)
      _ = frobSq (W h) * ((ν ^ 2 / (d : ℝ)) * l2Sq (v h)) := by
            rw [← Finset.sum_mul, frobSq, Finset.sum_comm]
      _ = ν ^ 2 * (frobSq (W h) / (d : ℝ) * l2Sq (v h)) := by ring
  calc μ.expect (fun ω => l2Sq (bridgeSum W (fun h => η h ω))) / l2Sq (bridgeSum W v)
      ≤ (ν ^ 2 * bridgeIsoFloor W v) / l2Sq (bridgeSum W v) :=
        div_le_div_of_nonneg_right hnum (le_of_lt hy)
    _ = ν ^ 2 / (bridgeCoherence W v * bridgeSubspaceGain W v) := by
        unfold bridgeCoherence bridgeSubspaceGain
        field_simp [ne_of_gt hy, ne_of_gt hproj, ne_of_gt hiso]

/-! ### 5. Deterministic SVD-Column Parseval & Prefix Truncation (`CM-45`) -/

/-- Squared Euclidean energy of column `c` of a real `D × d` matrix. -/
def colEnergy {D d : ℕ} (A : Matrix (Fin D) (Fin d) ℝ) (c : Fin d) : ℝ :=
  ∑ a : Fin D, (A a c) ^ 2

theorem colEnergy_nonneg {D d : ℕ} (A : Matrix (Fin D) (Fin d) ℝ) (c : Fin d) :
    0 ≤ colEnergy A c :=
  Finset.sum_nonneg fun _ _ => sq_nonneg _

theorem sum_colEnergy_eq_frobSq {D d : ℕ} (A : Matrix (Fin D) (Fin d) ℝ) :
    ∑ c : Fin d, colEnergy A c = frobSq A := by
  unfold colEnergy frobSq
  exact Finset.sum_comm

/-- **Deterministic orthogonal-column Parseval identity:** if the columns of `A`
(for example `A = W_h * V_hᵀ = U_h * Σ_h`) are pairwise orthogonal, then
`‖A e‖₂² = ∑_c ‖A_{:,c}‖₂² e_c²` holds **deterministically** for every error vector `e`
(covering fixed pack-time dither and round-to-nearest realizations). -/
theorem orthog_cols_l2Sq_mulVec {D d : ℕ} (A : Matrix (Fin D) (Fin d) ℝ) (e : Fin d → ℝ)
    (hOrth : ∀ r s : Fin d, r ≠ s → ∑ a : Fin D, A a r * A a s = 0) :
    l2Sq (A.mulVec e) = ∑ c : Fin d, colEnergy A c * (e c) ^ 2 := by
  unfold l2Sq colEnergy
  have hexp : ∀ a : Fin D, (A.mulVec e a) ^ 2 =
      ∑ r : Fin d, ∑ s : Fin d, (A a r * A a s) * (e r * e s) := by
    intro a
    simp only [Matrix.mulVec, dotProduct, pow_two, Finset.sum_mul, Finset.mul_sum]
    refine Finset.sum_congr rfl fun r _ => Finset.sum_congr rfl fun s _ => by ring
  simp_rw [hexp]
  rw [Finset.sum_comm]
  refine Finset.sum_congr rfl fun r _ => ?_
  rw [Finset.sum_comm, Finset.sum_eq_single r]
  · rw [← Finset.sum_mul]
    congr 1
    · refine Finset.sum_congr rfl fun a _ => by ring
    · ring
  · intro s _ hsr
    rw [← Finset.sum_mul, hOrth r s (Ne.symm hsr), zero_mul]
  · intro hr; exact absurd (Finset.mem_univ r) hr

/-- **Exact deterministic prefix-truncation error:** retaining coordinates `P` with
error `e_prefix` and zeroing `Pᶜ` splits projected squared error exactly into prefix
quantization error plus tail signal energy. -/
theorem svd_prefix_truncation_exact {D d : ℕ}
    (W : Matrix (Fin D) (Fin d) ℝ) (Q : Matrix (Fin d) (Fin d) ℝ)
    (v_hat e_prefix : Fin d → ℝ) (P : Finset (Fin d))
    (hOrth : ∀ r s : Fin d, r ≠ s → ∑ a : Fin D, (W * Qᵀ) a r * (W * Qᵀ) a s = 0) :
    let v_tilde : Fin d → ℝ := fun c => if c ∈ P then v_hat c + e_prefix c else 0
    l2Sq (W.mulVec (Qᵀ.mulVec (v_tilde - v_hat))) =
      ∑ c ∈ P, colEnergy (W * Qᵀ) c * (e_prefix c) ^ 2 +
      ∑ c ∈ Pᶜ, colEnergy (W * Qᵀ) c * (v_hat c) ^ 2 := by
  intro v_tilde
  rw [Matrix.mulVec_mulVec, orthog_cols_l2Sq_mulVec (W * Qᵀ) (v_tilde - v_hat) hOrth]
  rw [← Finset.sum_add_sum_compl P (fun c => colEnergy (W * Qᵀ) c * ((v_tilde - v_hat) c) ^ 2)]
  congr 1
  · refine Finset.sum_congr rfl fun c hc => ?_
    simp [Pi.sub_apply, v_tilde, hc]
  · refine Finset.sum_congr rfl fun c hc => ?_
    have hnot : c ∉ P := Finset.mem_compl.mp hc
    simp [Pi.sub_apply, v_tilde, hnot]

/-! ### 6. Per-Band Continuous Water-Filling Optimality (Weighted AM-GM, `CM-46`) -/

private theorem four_rpow_eq_exp (x : ℝ) : (4 : ℝ) ^ x = Real.exp (Real.log 4 * x) :=
  Real.rpow_def_of_pos (by norm_num : (0 : ℝ) < 4) x

/-- Continuous per-band distortion model `∑_m n_m w_m 4^(-b_m)`. -/
noncomputable def bandAllocMSE {M : ℕ} (n w b : Fin M → ℝ) : ℝ :=
  ∑ m : Fin M, n m * w m * (4 : ℝ) ^ (-b m)

/-- Width-weighted geometric mean of band distortion factors `w_m`. -/
noncomputable def bandGeomMean {M : ℕ} (n w : Fin M → ℝ) : ℝ :=
  ∏ m : Fin M, (w m) ^ (n m / ∑ k : Fin M, n k)

/-- Width-weighted arithmetic mean of band distortion factors `w_m`. -/
noncomputable def bandArithMean {M : ℕ} (n w : Fin M → ℝ) : ℝ :=
  (∑ m : Fin M, n m * w m) / (∑ k : Fin M, n k)

/-- Closed-form continuous water-filling bit allocation `b*_m = b̄ + log(w_m / G) / log 4`. -/
noncomputable def bandOptBits {M : ℕ} (n w : Fin M → ℝ) (b_bar : ℝ) (m : Fin M) : ℝ :=
  b_bar + Real.log (w m / bandGeomMean n w) / Real.log 4

private theorem bandGeomMean_pos {M : ℕ} (n w : Fin M → ℝ) (hw : ∀ m, 0 < w m) :
    0 < bandGeomMean n w :=
  Finset.prod_pos fun m _ => Real.rpow_pos_of_pos (hw m) _

/-- **Rate-distortion lower bound (weighted AM-GM):** for any bit allocation with
weighted average `b̄`, distortion is at least `N · G · 4^(-b̄)`. -/
theorem band_alloc_mse_lower_bound {M : ℕ} (n w b : Fin M → ℝ) (b_bar : ℝ)
    (hn : ∀ m, 0 < n m) (hN : 0 < ∑ m : Fin M, n m) (hw : ∀ m, 0 < w m)
    (hbudget : (∑ m : Fin M, n m * b m) / (∑ m : Fin M, n m) = b_bar) :
    (∑ m : Fin M, n m) * bandGeomMean n w * (4 : ℝ) ^ (-b_bar) ≤ bandAllocMSE n w b := by
  set N : ℝ := ∑ m : Fin M, n m with hN_def
  have hwt_nn : ∀ m ∈ (Finset.univ : Finset (Fin M)), 0 ≤ n m / N :=
    fun m _ => div_nonneg (le_of_lt (hn m)) (le_of_lt hN)
  have hwt_sum : ∑ m : Fin M, n m / N = 1 := by
    rw [← Finset.sum_div, ← hN_def, div_self (ne_of_gt hN)]
  have hz_nn : ∀ m ∈ (Finset.univ : Finset (Fin M)), 0 ≤ w m * (4 : ℝ) ^ (-b m) :=
    fun m _ => mul_nonneg (le_of_lt (hw m)) (le_of_lt (Real.rpow_pos_of_pos (by norm_num) _))
  have hamgm := Real.geom_mean_le_arith_mean_weighted Finset.univ
    (fun m => n m / N) (fun m => w m * (4 : ℝ) ^ (-b m)) hwt_nn hwt_sum hz_nn
  have hlhs : ∏ m : Fin M, (w m * (4 : ℝ) ^ (-b m)) ^ (n m / N) =
      bandGeomMean n w * (4 : ℝ) ^ (-b_bar) := by
    calc ∏ m : Fin M, (w m * (4 : ℝ) ^ (-b m)) ^ (n m / N)
        = ∏ m : Fin M, ((w m) ^ (n m / N) * ((4 : ℝ) ^ (-b m)) ^ (n m / N)) := by
            refine Finset.prod_congr rfl fun m _ => ?_
            exact Real.mul_rpow (le_of_lt (hw m)) (le_of_lt (Real.rpow_pos_of_pos (by norm_num) _))
      _ = (∏ m : Fin M, (w m) ^ (n m / N)) * (∏ m : Fin M, ((4 : ℝ) ^ (-b m)) ^ (n m / N)) :=
            Finset.prod_mul_distrib
      _ = bandGeomMean n w * (∏ m : Fin M, Real.exp (Real.log 4 * (-(n m * b m / N)))) := by
            unfold bandGeomMean
            congr 1
            refine Finset.prod_congr rfl fun m _ => ?_
            rw [← Real.rpow_mul (by norm_num : (0 : ℝ) ≤ 4), four_rpow_eq_exp]
            congr 1; ring
      _ = bandGeomMean n w * Real.exp (∑ m : Fin M, Real.log 4 * (-(n m * b m / N))) := by
            rw [← Real.exp_sum]
      _ = bandGeomMean n w * (4 : ℝ) ^ (-b_bar) := by
            rw [four_rpow_eq_exp]
            congr 2
            rw [← Finset.mul_sum, Finset.sum_neg_distrib, ← Finset.sum_div, hbudget]
  have hrhs : ∑ m : Fin M, n m / N * (w m * (4 : ℝ) ^ (-b m)) = bandAllocMSE n w b / N := by
    unfold bandAllocMSE
    rw [Finset.sum_div]
    refine Finset.sum_congr rfl fun m _ => by ring
  rw [hlhs, hrhs, le_div_iff₀ hN] at hamgm
  linarith

theorem bandOptBits_budget {M : ℕ} (n w : Fin M → ℝ) (b_bar : ℝ)
    (_hn : ∀ m, 0 < n m) (hN : 0 < ∑ m : Fin M, n m) (hw : ∀ m, 0 < w m) :
    (∑ m : Fin M, n m * bandOptBits n w b_bar m) / (∑ m : Fin M, n m) = b_bar := by
  set N : ℝ := ∑ m : Fin M, n m with hN_def
  have hG_pos : 0 < bandGeomMean n w := bandGeomMean_pos n w hw
  have hlogG : Real.log (bandGeomMean n w) = (∑ m : Fin M, n m * Real.log (w m)) / N := by
    unfold bandGeomMean
    rw [Real.log_prod (fun m _ => ne_of_gt (Real.rpow_pos_of_pos (hw m) _)), Finset.sum_div]
    refine Finset.sum_congr rfl fun m _ => ?_
    rw [Real.log_rpow (hw m)]
    ring
  have hzero : ∑ m : Fin M, n m * Real.log (w m / bandGeomMean n w) = 0 := by
    have hsplit : ∀ m : Fin M, n m * Real.log (w m / bandGeomMean n w) =
        n m * Real.log (w m) - n m * Real.log (bandGeomMean n w) := fun m => by
      rw [Real.log_div (ne_of_gt (hw m)) (ne_of_gt hG_pos)]; ring
    simp_rw [hsplit]
    rw [Finset.sum_sub_distrib, ← Finset.sum_mul, ← hN_def, hlogG,
      mul_div_cancel₀ _ (ne_of_gt hN), sub_self]
  unfold bandOptBits
  have hsum : ∑ m : Fin M, n m * (b_bar + Real.log (w m / bandGeomMean n w) / Real.log 4) =
      N * b_bar + (∑ m : Fin M, n m * Real.log (w m / bandGeomMean n w)) / Real.log 4 := by
    simp_rw [mul_add, ← mul_div_assoc]
    rw [Finset.sum_add_distrib, ← Finset.sum_mul, ← Finset.sum_div]
  rw [hsum, hzero, zero_div, add_zero, mul_div_cancel_left₀ _ (ne_of_gt hN)]

theorem bandOptBits_equalizes_error {M : ℕ} (n w : Fin M → ℝ) (b_bar : ℝ)
    (hw : ∀ m, 0 < w m) (m : Fin M) :
    w m * (4 : ℝ) ^ (-bandOptBits n w b_bar m) = bandGeomMean n w * (4 : ℝ) ^ (-b_bar) := by
  have hlog4 : Real.log 4 ≠ 0 := ne_of_gt (Real.log_pos (by norm_num : (1 : ℝ) < 4))
  have hG_pos : 0 < bandGeomMean n w := bandGeomMean_pos n w hw
  have hdiv_pos : 0 < w m / bandGeomMean n w := div_pos (hw m) hG_pos
  unfold bandOptBits
  rw [four_rpow_eq_exp, four_rpow_eq_exp]
  have hexp : Real.log 4 * -(b_bar + Real.log (w m / bandGeomMean n w) / Real.log 4) =
      Real.log 4 * -b_bar + (-Real.log (w m / bandGeomMean n w)) := by
    field_simp [hlog4]; ring
  rw [hexp, Real.exp_add, Real.exp_neg, Real.exp_log hdiv_pos]
  field_simp [ne_of_gt (hw m), ne_of_gt hG_pos]

theorem bandOptBits_achieves_lower_bound {M : ℕ} (n w : Fin M → ℝ) (b_bar : ℝ)
    (hw : ∀ m, 0 < w m) :
    bandAllocMSE n w (bandOptBits n w b_bar) =
      (∑ m : Fin M, n m) * bandGeomMean n w * (4 : ℝ) ^ (-b_bar) := by
  unfold bandAllocMSE
  calc ∑ m : Fin M, n m * w m * (4 : ℝ) ^ (-bandOptBits n w b_bar m)
      = ∑ m : Fin M, n m * (w m * (4 : ℝ) ^ (-bandOptBits n w b_bar m)) :=
          Finset.sum_congr rfl fun _ _ => by ring
    _ = ∑ m : Fin M, n m * (bandGeomMean n w * (4 : ℝ) ^ (-b_bar)) :=
          Finset.sum_congr rfl fun m _ => by rw [bandOptBits_equalizes_error n w b_bar hw m]
    _ = (∑ m : Fin M, n m) * (bandGeomMean n w * (4 : ℝ) ^ (-b_bar)) := by rw [← Finset.sum_mul]
    _ = (∑ m : Fin M, n m) * bandGeomMean n w * (4 : ℝ) ^ (-b_bar) := by ring

theorem band_alloc_gain_eq_am_div_gm {M : ℕ} (n w : Fin M → ℝ) (b_bar : ℝ)
    (hN : 0 < ∑ m : Fin M, n m) (hw : ∀ m, 0 < w m) :
    bandAllocMSE n w (fun _ => b_bar) / bandAllocMSE n w (bandOptBits n w b_bar) =
      bandArithMean n w / bandGeomMean n w := by
  rw [bandOptBits_achieves_lower_bound n w b_bar hw]
  unfold bandAllocMSE bandArithMean
  have hsum : ∑ m : Fin M, n m * w m * (4 : ℝ) ^ (-b_bar) =
      (∑ m : Fin M, n m * w m) * (4 : ℝ) ^ (-b_bar) := by
    rw [Finset.sum_mul]
  rw [hsum]
  have h4 : (4 : ℝ) ^ (-b_bar) ≠ 0 := ne_of_gt (Real.rpow_pos_of_pos (by norm_num) _)
  have hG : bandGeomMean n w ≠ 0 := ne_of_gt (bandGeomMean_pos n w hw)
  field_simp [ne_of_gt hN, h4, hG]

theorem band_alloc_gain_ge_one {M : ℕ} (n w : Fin M → ℝ)
    (hn : ∀ m, 0 < n m) (hN : 0 < ∑ m : Fin M, n m) (hw : ∀ m, 0 < w m) :
    1 ≤ bandArithMean n w / bandGeomMean n w := by
  have hlb := band_alloc_mse_lower_bound n w (fun _ => 0) 0 hn hN hw (by simp)
  have hG_pos : 0 < bandGeomMean n w := bandGeomMean_pos n w hw
  have hopt_pos : 0 < bandAllocMSE n w (bandOptBits n w 0) := by
    rw [bandOptBits_achieves_lower_bound n w 0 hw]
    exact mul_pos (mul_pos hN hG_pos) (Real.rpow_pos_of_pos (by norm_num) _)
  have hratio : 1 ≤ bandAllocMSE n w (fun _ => 0) / bandAllocMSE n w (bandOptBits n w 0) := by
    rw [le_div_iff₀ hopt_pos, one_mul, bandOptBits_achieves_lower_bound n w 0 hw]
    exact hlb
  rwa [band_alloc_gain_eq_am_div_gm n w 0 hN hw] at hratio

theorem band_alloc_bits_saved {M : ℕ} (n w : Fin M → ℝ) (b_bar : ℝ)
    (hn : ∀ m, 0 < n m) (hN : 0 < ∑ m : Fin M, n m) (hw : ∀ m, 0 < w m) :
    bandAllocMSE n w (fun _ => b_bar + Real.log (bandArithMean n w / bandGeomMean n w) / Real.log 4) =
      bandAllocMSE n w (bandOptBits n w b_bar) := by
  have hlog4 : Real.log 4 ≠ 0 := ne_of_gt (Real.log_pos (by norm_num : (1 : ℝ) < 4))
  have hG_pos : 0 < bandGeomMean n w := bandGeomMean_pos n w hw
  have hA_pos : 0 < bandArithMean n w := by
    unfold bandArithMean
    exact div_pos (Finset.sum_pos (fun m _ => mul_pos (hn m) (hw m)) (by
      by_contra h
      have hempty : (Finset.univ : Finset (Fin M)) = ∅ := Finset.not_nonempty_iff_eq_empty.mp h
      simp [hempty] at hN)) hN
  have hratio_pos : 0 < bandArithMean n w / bandGeomMean n w := div_pos hA_pos hG_pos
  rw [bandOptBits_achieves_lower_bound n w b_bar hw]
  unfold bandAllocMSE
  rw [← Finset.sum_mul, four_rpow_eq_exp, four_rpow_eq_exp]
  have hexp : Real.log 4 * -(b_bar + Real.log (bandArithMean n w / bandGeomMean n w) / Real.log 4) =
      Real.log 4 * -b_bar + (-Real.log (bandArithMean n w / bandGeomMean n w)) := by
    field_simp [hlog4]; ring
  rw [hexp, Real.exp_add, Real.exp_neg, Real.exp_log hratio_pos]
  unfold bandArithMean
  field_simp [ne_of_gt hN, ne_of_gt hG_pos, ne_of_gt (show 0 < ∑ m : Fin M, n m * w m by
    have := mul_pos hA_pos hN; unfold bandArithMean at this
    rwa [div_mul_cancel₀ _ (ne_of_gt hN)] at this)]

/-! ### 7. Level-2b Spectral-Band Young-Subgroup Symmetry (`CM-47`) -/

/-- Coordinate-level distortion under a band assignment `band : Fin d → Fin M`. -/
noncomputable def coordBandMSE {d M : ℕ} (band : Fin d → Fin M)
    (w : Fin d → ℝ) (b : Fin M → ℝ) : ℝ :=
  ∑ c : Fin d, w c * (4 : ℝ) ^ (-b (band c))

/-- **Young-subgroup symmetry (`∏_m S_{|B_m|}`):** permuting coordinates within
each band leaves `coordBandMSE` identically invariant. -/
theorem coordBandMSE_young_perm_invariant {d M : ℕ} (band : Fin d → Fin M)
    (w : Fin d → ℝ) (b : Fin M → ℝ) (π : Equiv.Perm (Fin d))
    (hband : ∀ c : Fin d, band (π c) = band c) :
    coordBandMSE band (w ∘ π) b = coordBandMSE band w b := by
  unfold coordBandMSE
  calc ∑ c : Fin d, (w ∘ π) c * (4 : ℝ) ^ (-b (band c))
      = ∑ c : Fin d, w (π c) * (4 : ℝ) ^ (-b (band (π c))) := by
          refine Finset.sum_congr rfl fun c _ => ?_
          simp [hband c]
    _ = ∑ c : Fin d, w c * (4 : ℝ) ^ (-b (band c)) :=
          Equiv.sum_comp π (fun c => w c * (4 : ℝ) ^ (-b (band c)))

/-- **Cross-band swap negative control:** swapping a higher-weight coordinate into
a lower-bitwidth band strictly increases `coordBandMSE`. -/
theorem coordBandMSE_cross_band_swap_worse {d M : ℕ} (band : Fin d → Fin M)
    (w : Fin d → ℝ) (b : Fin M → ℝ) {c₁ c₂ : Fin d}
    (hw : w c₂ < w c₁) (hb : b (band c₂) < b (band c₁)) :
    coordBandMSE band w b < coordBandMSE band (w ∘ Equiv.swap c₁ c₂) b := by
  have hne : c₁ ≠ c₂ := fun h => by subst h; exact lt_irrefl _ hw
  unfold coordBandMSE
  have hdiff :
      ∑ c : Fin d, (w ∘ Equiv.swap c₁ c₂) c * (4 : ℝ) ^ (-b (band c)) -
      ∑ c : Fin d, w c * (4 : ℝ) ^ (-b (band c)) =
      (w c₁ - w c₂) * ((4 : ℝ) ^ (-b (band c₂)) - (4 : ℝ) ^ (-b (band c₁))) := by
    rw [← Finset.sum_sub_distrib]
    have hrest : ∀ c : Fin d, c ∉ ({c₁, c₂} : Finset (Fin d)) →
        (w ∘ Equiv.swap c₁ c₂) c * (4 : ℝ) ^ (-b (band c)) -
        w c * (4 : ℝ) ^ (-b (band c)) = 0 := by
      intro c hc
      simp only [Finset.mem_insert, Finset.mem_singleton, not_or] at hc
      simp [Equiv.swap_apply_of_ne_of_ne hc.1 hc.2]
    rw [← Finset.sum_subset (Finset.subset_univ ({c₁, c₂} : Finset (Fin d)))
      (fun c _ hc => hrest c hc), Finset.sum_pair hne]
    simp [Equiv.swap_apply_left, Equiv.swap_apply_right]
    ring
  have hrpow : (4 : ℝ) ^ (-b (band c₁)) < (4 : ℝ) ^ (-b (band c₂)) :=
    Real.rpow_lt_rpow_of_exponent_lt (by norm_num : (1 : ℝ) < 4) (neg_lt_neg hb)
  have hpos : 0 < (w c₁ - w c₂) * ((4 : ℝ) ^ (-b (band c₂)) - (4 : ℝ) ^ (-b (band c₁))) :=
    mul_pos (sub_pos.mpr hw) (sub_pos.mpr hrpow)
  linarith

/-! ### 8. Crest-Factor Inflation & Per-Band Scale Dominance (`CM-48`) -/

/-- Maximum squared coordinate magnitude inside a nonempty band `s`. -/
def bandMaxSq {d : ℕ} (s : Finset (Fin d)) (hs : s.Nonempty) (x : Fin d → ℝ) : ℝ :=
  s.sup' hs (fun c => (x c) ^ 2)

theorem bandMaxSq_mono {d : ℕ} {s t : Finset (Fin d)} (hs : s.Nonempty)
    (hst : s ⊆ t) (x : Fin d → ℝ) :
    bandMaxSq s hs x ≤ bandMaxSq t (hs.mono hst) x :=
  Finset.sup'_mono (fun c => (x c) ^ 2) hst hs

/-- At equal bit-width, per-band max-abs scaling never exceeds global max-abs scaling. -/
theorem per_band_scale_mse_le_global {d M : ℕ} (B : Fin M → Finset (Fin d))
    (hB : ∀ m, (B m).Nonempty) (hU : (Finset.univ : Finset (Fin d)).Nonempty)
    (Λ : Fin M → ℝ) (hΛ : ∀ m, 0 ≤ Λ m) (x : Fin d → ℝ) :
    ∑ m : Fin M, Λ m * bandMaxSq (B m) (hB m) x ≤
      (∑ m : Fin M, Λ m) * bandMaxSq Finset.univ hU x := by
  rw [Finset.sum_mul]
  refine Finset.sum_le_sum fun m _ => ?_
  exact mul_le_mul_of_nonneg_left (bandMaxSq_mono (hB m) (Finset.subset_univ _) x) (hΛ m)

/-- Strict dominance when at least one positive-weight band has strictly smaller max-sq. -/
theorem per_band_scale_mse_lt_global {d M : ℕ} (B : Fin M → Finset (Fin d))
    (hB : ∀ m, (B m).Nonempty) (hU : (Finset.univ : Finset (Fin d)).Nonempty)
    (Λ : Fin M → ℝ) (hΛ : ∀ m, 0 ≤ Λ m) (x : Fin d → ℝ)
    (hstrict : ∃ m : Fin M, 0 < Λ m ∧ bandMaxSq (B m) (hB m) x < bandMaxSq Finset.univ hU x) :
    ∑ m : Fin M, Λ m * bandMaxSq (B m) (hB m) x <
      (∑ m : Fin M, Λ m) * bandMaxSq Finset.univ hU x := by
  rw [Finset.sum_mul]
  rcases hstrict with ⟨m0, hm0_pos, hm0_lt⟩
  exact Finset.sum_lt_sum
    (fun m _ => mul_le_mul_of_nonneg_left (bandMaxSq_mono (hB m) (Finset.subset_univ _) x) (hΛ m))
    ⟨m0, Finset.mem_univ m0, mul_lt_mul_of_pos_left hm0_lt hm0_pos⟩

/-- Worst-case crest-factor bounds: `max_c x_c² ≤ ‖x‖₂² ≤ d · max_c x_c²` (so an orthogonal
basis rotation preserving `‖x‖₂²` can still inflate `max_c x_c²` by up to `d×`). -/
theorem crest_factor_l2Sq_bounds {d : ℕ} (hU : (Finset.univ : Finset (Fin d)).Nonempty)
    (x : Fin d → ℝ) :
    bandMaxSq Finset.univ hU x ≤ l2Sq x ∧ l2Sq x ≤ (d : ℝ) * bandMaxSq Finset.univ hU x := by
  unfold bandMaxSq l2Sq
  constructor
  · exact Finset.sup'_le hU _ fun c hc =>
      Finset.single_le_sum (f := fun i : Fin d => (x i) ^ 2) (fun i _ => sq_nonneg _) hc
  · calc ∑ i : Fin d, (x i) ^ 2
        ≤ ∑ _i : Fin d, Finset.sup' Finset.univ hU (fun c => (x c) ^ 2) :=
            Finset.sum_le_sum fun i hi => Finset.le_sup' (fun c => (x c) ^ 2) hi
      _ = (d : ℝ) * Finset.sup' Finset.univ hU (fun c => (x c) ^ 2) := by
            simp [Finset.sum_const, nsmul_eq_mul, Fintype.card_fin]

/-! ### 9. Level 0 — Gate Interface (`engram_gate_apply` Projective Key & Value 1-Lipschitz) -/

/-- Ideal (`eps = 0`) RMS-normalized weighted dot product matching `pleio/model.py:211-213`:
`√D · (∑_i x_i w_i k_i) / (‖x‖₂ ‖k‖₂)`. -/
noncomputable def exactRmsDot {D : ℕ} (x w k : Fin D → ℝ) : ℝ :=
  Real.sqrt (D : ℝ) * ((∑ i : Fin D, x i * w i * k i) / (Real.sqrt (l2Sq x) * Real.sqrt (l2Sq k)))

/-- Positive scalar scaling invariance in both stream `x` and key `k`. -/
theorem exactRmsDot_pos_scale_invariant {D : ℕ} (x w k : Fin D → ℝ)
    {cx ck : ℝ} (hcx : 0 < cx) (hck : 0 < ck) :
    exactRmsDot (cx • x) w (ck • k) = exactRmsDot x w k := by
  unfold exactRmsDot
  congr 1
  have hnum : ∑ i : Fin D, (cx • x) i * w i * (ck • k) i =
      (cx * ck) * ∑ i : Fin D, x i * w i * k i := by
    rw [Finset.mul_sum]
    refine Finset.sum_congr rfl fun i _ => ?_
    simp; ring
  have hsx : Real.sqrt (l2Sq (cx • x)) = cx * Real.sqrt (l2Sq x) := by
    rw [l2Sq_smul, Real.sqrt_mul (sq_nonneg cx), Real.sqrt_sq (le_of_lt hcx)]
  have hsk : Real.sqrt (l2Sq (ck • k)) = ck * Real.sqrt (l2Sq k) := by
    rw [l2Sq_smul, Real.sqrt_mul (sq_nonneg ck), Real.sqrt_sq (le_of_lt hck)]
  rw [hnum, hsx, hsk]
  have hne : cx * ck ≠ 0 := mul_ne_zero (ne_of_gt hcx) (ne_of_gt hck)
  rw [show cx * Real.sqrt (l2Sq x) * (ck * Real.sqrt (l2Sq k)) =
      (cx * ck) * (Real.sqrt (l2Sq x) * Real.sqrt (l2Sq k)) by ring]
  rw [mul_div_mul_left _ _ hne]

/-- Value 1-Lipschitzness + gate sensitivity bound for `x + g • v`. -/
theorem engram_gate_output_bound {E : Type*} [NormedAddCommGroup E] [NormedSpace ℝ E]
    (x v v_tilde : E) (g g_tilde : ℝ) (hg0 : 0 ≤ g_tilde) (hg1 : g_tilde ≤ 1) :
    ‖(x + g_tilde • v_tilde) - (x + g • v)‖ ≤ ‖v_tilde - v‖ + |g_tilde - g| * ‖v‖ := by
  have hrew : (x + g_tilde • v_tilde) - (x + g • v) =
      g_tilde • (v_tilde - v) + (g_tilde - g) • v := by
    rw [smul_sub, sub_smul]; abel
  rw [hrew]
  calc ‖g_tilde • (v_tilde - v) + (g_tilde - g) • v‖
      ≤ ‖g_tilde • (v_tilde - v)‖ + ‖(g_tilde - g) • v‖ := norm_add_le _ _
    _ = g_tilde * ‖v_tilde - v‖ + |g_tilde - g| * ‖v‖ := by
        rw [norm_smul, norm_smul, Real.norm_eq_abs, Real.norm_eq_abs, abs_of_nonneg hg0]
    _ ≤ ‖v_tilde - v‖ + |g_tilde - g| * ‖v‖ := by
        nlinarith [norm_nonneg (v_tilde - v)]

/-- Standard logistic sigmoid on `ℝ`. -/
noncomputable def realSigmoid (z : ℝ) : ℝ :=
  (1 + Real.exp (-z))⁻¹

theorem realSigmoid_mem_Ioo (z : ℝ) : 0 < realSigmoid z ∧ realSigmoid z < 1 := by
  unfold realSigmoid
  have hexp : 0 < Real.exp (-z) := Real.exp_pos (-z)
  have hden : 0 < 1 + Real.exp (-z) := by linarith
  constructor
  · exact inv_pos.mpr hden
  · rw [inv_lt_one_iff₀]
    right; linarith

private theorem hasDerivAt_realSigmoid (z : ℝ) :
    HasDerivAt realSigmoid (realSigmoid z * (1 - realSigmoid z)) z := by
  unfold realSigmoid
  have hexp : 0 < Real.exp (-z) := Real.exp_pos (-z)
  have hden : (1 + Real.exp (-z)) ≠ 0 := by linarith
  have h1 : HasDerivAt (fun s : ℝ => -s) (-1) z := (hasDerivAt_id z).neg
  have h2 : HasDerivAt (fun s : ℝ => 1 + Real.exp (-s)) (-Real.exp (-z)) z := by
    have := (hasDerivAt_const z (1 : ℝ)).add h1.exp
    have heq : 0 + Real.exp (-z) * -1 = -Real.exp (-z) := by ring
    exact heq ▸ this
  have h3 := h2.inv hden
  have heq : -(-Real.exp (-z)) / (1 + Real.exp (-z)) ^ 2 =
      (1 + Real.exp (-z))⁻¹ * (1 - (1 + Real.exp (-z))⁻¹) := by
    field_simp [hden]; ring
  exact heq ▸ h3

/-- `realSigmoid` is globally `(1/4)`-Lipschitz. -/
theorem realSigmoid_lipschitz_quarter (a b : ℝ) :
    |realSigmoid a - realSigmoid b| ≤ |a - b| / 4 := by
  have hbound : ∀ x : ℝ, ‖realSigmoid x * (1 - realSigmoid x)‖ ≤ (1 / 4 : ℝ) := by
    intro x
    have ⟨h0, h1⟩ := realSigmoid_mem_Ioo x
    rw [Real.norm_eq_abs, abs_of_nonneg (mul_nonneg (le_of_lt h0) (by linarith))]
    nlinarith [sq_nonneg (realSigmoid x - 1 / 2)]
  have hmv := Convex.norm_image_sub_le_of_norm_hasDerivWithin_le
    (f := realSigmoid) (f' := fun x => realSigmoid x * (1 - realSigmoid x))
    (s := Set.univ) (x := b) (y := a) (C := 1 / 4)
    (fun x _ => (hasDerivAt_realSigmoid x).hasDerivWithinAt)
    (fun x _ => hbound x)
    convex_univ (Set.mem_univ b) (Set.mem_univ a)
  rw [Real.norm_eq_abs, Real.norm_eq_abs] at hmv
  linarith

/-- Derivative magnitude of `signed_sqrt` at the `clamp_value = 1e-6` floor in `pleio/model.py`. -/
theorem signedSqrt_clamp_slope :
    1 / (2 * Real.sqrt ((1 : ℝ) / 1000000)) = 500 := by
  have hsq : Real.sqrt ((1 : ℝ) / 1000000) = 1 / 1000 := by
    rw [show (1 : ℝ) / 1000000 = (1 / 1000 : ℝ) ^ 2 by norm_num, Real.sqrt_sq (by norm_num)]
  rw [hsq]
  norm_num

/-! ### 10. Overflow-Safe RMS Gate Invariance & Coupled `[W_K; W_V]` Bound (`CM-55`) -/

/-- Exact-real model of the overflow-safe RMS-normalized dot product in
`pleio/model.py:205-213` with arbitrary positive denominators `dx, dk > 0`. -/
noncomputable def safeRmsDot {D : ℕ} (x w k : Fin D → ℝ) (eps dx dk : ℝ) : ℝ :=
  let ux : Fin D → ℝ := fun i => x i / dx
  let uk : Fin D → ℝ := fun i => k i / dk
  let rx := Real.sqrt (l2Sq ux / (D : ℝ) + eps / dx ^ 2)
  let rk := Real.sqrt (l2Sq uk / (D : ℝ) + eps / dk ^ 2)
  (∑ i : Fin D, ux i * w i * uk i) / (rx * rk * Real.sqrt (D : ℝ))

/-- Exact-real invariance of the `> 1e15` denominator rescaling branch in
`pleio/model.py:205-213` for all `eps ≥ 0` and `dx, dk > 0`. -/
theorem safeRmsDot_denom_invariant {D : ℕ} (x w k : Fin D → ℝ)
    {eps dx dk : ℝ} (heps : 0 ≤ eps) (hdx : 0 < dx) (hdk : 0 < dk) :
    safeRmsDot x w k eps dx dk = safeRmsDot x w k eps 1 1 := by
  unfold safeRmsDot
  have hlx : l2Sq (fun i => x i / dx) = l2Sq x / dx ^ 2 := by
    unfold l2Sq
    rw [Finset.sum_div]
    refine Finset.sum_congr rfl fun i _ => ?_
    ring
  have hlk : l2Sq (fun i => k i / dk) = l2Sq k / dk ^ 2 := by
    unfold l2Sq
    rw [Finset.sum_div]
    refine Finset.sum_congr rfl fun i _ => ?_
    ring
  have hrx : Real.sqrt (l2Sq (fun i => x i / dx) / (D : ℝ) + eps / dx ^ 2) =
      Real.sqrt (l2Sq x / (D : ℝ) + eps) / dx := by
    rw [hlx, show l2Sq x / dx ^ 2 / (D : ℝ) + eps / dx ^ 2 =
        (l2Sq x / (D : ℝ) + eps) / dx ^ 2 by ring,
      Real.sqrt_div (add_nonneg (div_nonneg (l2Sq_nonneg x) (Nat.cast_nonneg D)) heps),
      Real.sqrt_sq (le_of_lt hdx)]
  have hrk : Real.sqrt (l2Sq (fun i => k i / dk) / (D : ℝ) + eps / dk ^ 2) =
      Real.sqrt (l2Sq k / (D : ℝ) + eps) / dk := by
    rw [hlk, show l2Sq k / dk ^ 2 / (D : ℝ) + eps / dk ^ 2 =
        (l2Sq k / (D : ℝ) + eps) / dk ^ 2 by ring,
      Real.sqrt_div (add_nonneg (div_nonneg (l2Sq_nonneg k) (Nat.cast_nonneg D)) heps),
      Real.sqrt_sq (le_of_lt hdk)]
  have hnum : ∑ i : Fin D, (x i / dx) * w i * (k i / dk) =
      (∑ i : Fin D, x i * w i * k i) / (dx * dk) := by
    rw [Finset.sum_div]
    refine Finset.sum_congr rfl fun i _ => ?_
    ring
  simp only [div_one, one_pow]
  rw [hrx, hrk, hnum]
  have hdx_ne : dx ≠ 0 := ne_of_gt hdx
  have hdk_ne : dk ≠ 0 := ne_of_gt hdk
  rw [show Real.sqrt (l2Sq x / (D : ℝ) + eps) / dx *
      (Real.sqrt (l2Sq k / (D : ℝ) + eps) / dk) * Real.sqrt (D : ℝ) =
      (Real.sqrt (l2Sq x / (D : ℝ) + eps) * Real.sqrt (l2Sq k / (D : ℝ) + eps) *
        Real.sqrt (D : ℝ)) / (dx * dk) by ring]
  exact div_div_div_cancel_right₀ (mul_ne_zero hdx_ne hdk_ne) _ _

/-- At `eps = 0` and `D > 0`, `safeRmsDot` reduces identically to `exactRmsDot`. -/
theorem safeRmsDot_zero_eps_eq_exactRmsDot {D : ℕ} (hD : 0 < D) (x w k : Fin D → ℝ)
    {dx dk : ℝ} (hdx : 0 < dx) (hdk : 0 < dk) :
    safeRmsDot x w k 0 dx dk = exactRmsDot x w k := by
  rw [safeRmsDot_denom_invariant x w k le_rfl hdx hdk]
  unfold safeRmsDot exactRmsDot
  have hDpos : (0 : ℝ) < (D : ℝ) := Nat.cast_pos.mpr hD
  have hsD_ne : Real.sqrt (D : ℝ) ≠ 0 := ne_of_gt (Real.sqrt_pos.mpr hDpos)
  simp only [div_one, zero_div, add_zero]
  rw [Real.sqrt_div (l2Sq_nonneg x), Real.sqrt_div (l2Sq_nonneg k)]
  have hden : Real.sqrt (l2Sq x) / Real.sqrt (D : ℝ) *
      (Real.sqrt (l2Sq k) / Real.sqrt (D : ℝ)) * Real.sqrt (D : ℝ) =
      Real.sqrt (l2Sq x) * Real.sqrt (l2Sq k) / Real.sqrt (D : ℝ) := by
    field_simp [hsD_ne]
  rw [hden, div_div_eq_mul_div, mul_comm, mul_div_assoc]

/-- Clamped signed square-root nonlinearity matching `pleio/model.py:214`. -/
noncomputable def signedSqrtClamped (c z : ℝ) : ℝ :=
  if 0 ≤ z then Real.sqrt (max c z) else -Real.sqrt (max c (-z))

private theorem sqrt_sub_abs_le_of_ge {c u v : ℝ} (hc : 0 < c) (hu : c ≤ u) (hv : c ≤ v) :
    |Real.sqrt u - Real.sqrt v| ≤ |u - v| / (2 * Real.sqrt c) := by
  have hsu : Real.sqrt c ≤ Real.sqrt u := Real.sqrt_le_sqrt hu
  have hsv : Real.sqrt c ≤ Real.sqrt v := Real.sqrt_le_sqrt hv
  have hsc_pos : 0 < Real.sqrt c := Real.sqrt_pos.mpr hc
  have hsum_pos : 0 < Real.sqrt u + Real.sqrt v := by linarith
  have hmul : (Real.sqrt u - Real.sqrt v) * (Real.sqrt u + Real.sqrt v) = u - v := by
    nlinarith [Real.sq_sqrt (le_trans (le_of_lt hc) hu),
      Real.sq_sqrt (le_trans (le_of_lt hc) hv)]
  have habs : |Real.sqrt u - Real.sqrt v| * (Real.sqrt u + Real.sqrt v) = |u - v| := by
    rw [← abs_of_pos hsum_pos, ← abs_mul, hmul]
  rw [le_div_iff₀ (by positivity)]
  calc |Real.sqrt u - Real.sqrt v| * (2 * Real.sqrt c)
      ≤ |Real.sqrt u - Real.sqrt v| * (Real.sqrt u + Real.sqrt v) :=
          mul_le_mul_of_nonneg_left (by linarith) (abs_nonneg _)
    _ = |u - v| := habs

private theorem max_sub_abs_le (c a b : ℝ) : |max c a - max c b| ≤ |a - b| := by
  rcases le_total c a with ha | ha <;> rcases le_total c b with hb | hb
  · rw [max_eq_right ha, max_eq_right hb]
  · rw [max_eq_right ha, max_eq_left hb, abs_of_nonneg (by linarith), abs_of_nonneg (by linarith)]
    linarith
  · rw [max_eq_left ha, max_eq_right hb, abs_of_nonpos (by linarith), abs_of_nonpos (by linarith)]
    linarith
  · rw [max_eq_left ha, max_eq_left hb, sub_self, abs_zero]
    exact abs_nonneg _

/-- Same-branch `(1 / (2√c))`-Lipschitz bound for `signedSqrtClamped`. Note the
explicit branch hypothesis `(0 ≤ a ∧ 0 ≤ b) ∨ (a < 0 ∧ b < 0)` (the weaker
`0 ≤ a * b` fails at `a = 0, b < 0` due to the sign jump at `0`). -/
theorem signedSqrtClamped_same_sign_lipschitz {c a b : ℝ} (hc : 0 < c)
    (hbranch : (0 ≤ a ∧ 0 ≤ b) ∨ (a < 0 ∧ b < 0)) :
    |signedSqrtClamped c a - signedSqrtClamped c b| ≤ |a - b| / (2 * Real.sqrt c) := by
  unfold signedSqrtClamped
  rcases hbranch with ⟨ha, hb⟩ | ⟨ha, hb⟩
  · simp only [ha, hb, ↓reduceIte]
    exact le_trans (sqrt_sub_abs_le_of_ge hc (le_max_left _ _) (le_max_left _ _))
      (div_le_div_of_nonneg_right (max_sub_abs_le c a b) (by positivity))
  · have hna : ¬ 0 ≤ a := not_le_of_gt ha
    have hnb : ¬ 0 ≤ b := not_le_of_gt hb
    simp only [hna, hnb, ↓reduceIte]
    rw [show -Real.sqrt (max c (-a)) - -Real.sqrt (max c (-b)) =
        -(Real.sqrt (max c (-a)) - Real.sqrt (max c (-b))) by ring, abs_neg]
    calc |Real.sqrt (max c (-a)) - Real.sqrt (max c (-b))|
        ≤ |max c (-a) - max c (-b)| / (2 * Real.sqrt c) :=
            sqrt_sub_abs_le_of_ge hc (le_max_left _ _) (le_max_left _ _)
      _ ≤ |(-a) - (-b)| / (2 * Real.sqrt c) :=
            div_le_div_of_nonneg_right (max_sub_abs_le c (-a) (-b)) (by positivity)
      _ = |a - b| / (2 * Real.sqrt c) := by
            rw [show (-a) - (-b) = -(a - b) by ring, abs_neg]

/-- Global across-zero bound for `signedSqrtClamped` valid for all `a, b ∈ ℝ`:
exposes the exact `2√c` discontinuity at `z = 0` (sharp as `a → 0⁺, b → 0⁻`). -/
theorem signedSqrtClamped_global_bound {c a b : ℝ} (hc : 0 < c) :
    |signedSqrtClamped c a - signedSqrtClamped c b| ≤
      |a - b| / (2 * Real.sqrt c) + 2 * Real.sqrt c := by
  by_cases ha : 0 ≤ a <;> by_cases hb : 0 ≤ b
  · have := signedSqrtClamped_same_sign_lipschitz hc (Or.inl ⟨ha, hb⟩)
    linarith [Real.sqrt_nonneg c]
  · have hblt : b < 0 := lt_of_not_ge hb
    unfold signedSqrtClamped
    simp only [ha, hb, ↓reduceIte]
    have h1 := sqrt_sub_abs_le_of_ge hc (le_max_left c a) (le_refl c)
    have h2 := sqrt_sub_abs_le_of_ge hc (le_max_left c (-b)) (le_refl c)
    have hm1 : |max c a - c| ≤ a := by
      have := max_sub_abs_le c a 0
      rw [max_eq_left (le_of_lt hc), sub_zero, abs_of_nonneg ha] at this
      exact this
    have hm2 : |max c (-b) - c| ≤ -b := by
      have := max_sub_abs_le c (-b) 0
      rw [max_eq_left (le_of_lt hc), sub_zero, abs_of_nonneg (show 0 ≤ -b by linarith)] at this
      exact this
    have ha_nn : 0 ≤ Real.sqrt (max c a) - Real.sqrt c :=
      sub_nonneg.mpr (Real.sqrt_le_sqrt (le_max_left c a))
    have hb_nn : 0 ≤ Real.sqrt (max c (-b)) - Real.sqrt c :=
      sub_nonneg.mpr (Real.sqrt_le_sqrt (le_max_left c (-b)))
    have hs1 : Real.sqrt (max c a) - Real.sqrt c ≤ a / (2 * Real.sqrt c) := by
      rw [abs_of_nonneg ha_nn] at h1
      exact le_trans h1 (div_le_div_of_nonneg_right hm1 (by positivity))
    have hs2 : Real.sqrt (max c (-b)) - Real.sqrt c ≤ (-b) / (2 * Real.sqrt c) := by
      rw [abs_of_nonneg hb_nn] at h2
      exact le_trans h2 (div_le_div_of_nonneg_right hm2 (by positivity))
    have hab : |a - b| = a - b := abs_of_nonneg (by linarith)
    rw [show Real.sqrt (max c a) - -Real.sqrt (max c (-b)) =
        Real.sqrt (max c a) + Real.sqrt (max c (-b)) by ring,
      abs_of_nonneg (by linarith [Real.sqrt_nonneg (max c a), Real.sqrt_nonneg (max c (-b))]),
      hab, show (a - b) / (2 * Real.sqrt c) = a / (2 * Real.sqrt c) + (-b) / (2 * Real.sqrt c) by ring]
    linarith
  · have halt : a < 0 := lt_of_not_ge ha
    unfold signedSqrtClamped
    simp only [ha, hb, ↓reduceIte]
    have h1 := sqrt_sub_abs_le_of_ge hc (le_max_left c (-a)) (le_refl c)
    have h2 := sqrt_sub_abs_le_of_ge hc (le_max_left c b) (le_refl c)
    have hm1 : |max c (-a) - c| ≤ -a := by
      have := max_sub_abs_le c (-a) 0
      rw [max_eq_left (le_of_lt hc), sub_zero, abs_of_nonneg (show 0 ≤ -a by linarith)] at this
      exact this
    have hm2 : |max c b - c| ≤ b := by
      have := max_sub_abs_le c b 0
      rw [max_eq_left (le_of_lt hc), sub_zero, abs_of_nonneg hb] at this
      exact this
    have ha_nn : 0 ≤ Real.sqrt (max c (-a)) - Real.sqrt c :=
      sub_nonneg.mpr (Real.sqrt_le_sqrt (le_max_left c (-a)))
    have hb_nn : 0 ≤ Real.sqrt (max c b) - Real.sqrt c :=
      sub_nonneg.mpr (Real.sqrt_le_sqrt (le_max_left c b))
    have hs1 : Real.sqrt (max c (-a)) - Real.sqrt c ≤ (-a) / (2 * Real.sqrt c) := by
      rw [abs_of_nonneg ha_nn] at h1
      exact le_trans h1 (div_le_div_of_nonneg_right hm1 (by positivity))
    have hs2 : Real.sqrt (max c b) - Real.sqrt c ≤ b / (2 * Real.sqrt c) := by
      rw [abs_of_nonneg hb_nn] at h2
      exact le_trans h2 (div_le_div_of_nonneg_right hm2 (by positivity))
    have hab : |a - b| = b - a := by
      rw [abs_of_nonpos (by linarith)]; ring
    rw [show -Real.sqrt (max c (-a)) - Real.sqrt (max c b) =
        -(Real.sqrt (max c (-a)) + Real.sqrt (max c b)) by ring, abs_neg,
      abs_of_nonneg (by linarith [Real.sqrt_nonneg (max c (-a)), Real.sqrt_nonneg (max c b)]),
      hab, show (b - a) / (2 * Real.sqrt c) = (-a) / (2 * Real.sqrt c) + b / (2 * Real.sqrt c) by ring]
    linarith
  · have := signedSqrtClamped_same_sign_lipschitz hc (Or.inr ⟨lt_of_not_ge ha, lt_of_not_ge hb⟩)
    linarith [Real.sqrt_nonneg c]

/-- Unit-sphere normalization stability: `‖a/‖a‖ - b/‖b‖‖ ≤ 2 ‖a - b‖ / ‖b‖`. -/
theorem unit_vec_diff_bound {E : Type*} [NormedAddCommGroup E] [NormedSpace ℝ E]
    {a b : E} (ha : a ≠ 0) (hb : b ≠ 0) :
    ‖(‖a‖⁻¹ • a) - (‖b‖⁻¹ • b)‖ ≤ 2 * ‖a - b‖ / ‖b‖ := by
  have hna : 0 < ‖a‖ := norm_pos_iff.mpr ha
  have hnb : 0 < ‖b‖ := norm_pos_iff.mpr hb
  have hrew : (‖a‖⁻¹ • a) - (‖b‖⁻¹ • b) =
      ‖b‖⁻¹ • (a - b) + ((‖b‖ - ‖a‖) / ‖b‖) • (‖a‖⁻¹ • a) := by
    rw [smul_sub, smul_smul]
    have hcoeff : (‖b‖ - ‖a‖) / ‖b‖ * ‖a‖⁻¹ = ‖a‖⁻¹ - ‖b‖⁻¹ := by
      field_simp [ne_of_gt hna, ne_of_gt hnb]
    rw [hcoeff, sub_smul]
    abel
  rw [hrew]
  calc ‖‖b‖⁻¹ • (a - b) + ((‖b‖ - ‖a‖) / ‖b‖) • (‖a‖⁻¹ • a)‖
      ≤ ‖‖b‖⁻¹ • (a - b)‖ + ‖((‖b‖ - ‖a‖) / ‖b‖) • (‖a‖⁻¹ • a)‖ := norm_add_le _ _
    _ = ‖a - b‖ / ‖b‖ + |‖b‖ - ‖a‖| / ‖b‖ := by
          rw [norm_smul, norm_smul, norm_smul, Real.norm_eq_abs, Real.norm_eq_abs,
            Real.norm_eq_abs, abs_of_pos (inv_pos.mpr hnb), abs_of_pos (inv_pos.mpr hna),
            inv_mul_cancel₀ (ne_of_gt hna), mul_one, inv_mul_eq_div, abs_div, abs_of_pos hnb]
    _ ≤ ‖a - b‖ / ‖b‖ + ‖a - b‖ / ‖b‖ := by
          have htri : |‖b‖ - ‖a‖| ≤ ‖a - b‖ := by
            rw [abs_sub_comm]; exact abs_norm_sub_norm_le a b
          exact add_le_add_right (div_le_div_of_nonneg_right htri (le_of_lt hnb)) _
    _ = 2 * ‖a - b‖ / ‖b‖ := by ring

private theorem l2Sq_unit_diff_le {D : ℕ} {a b : Fin D → ℝ}
    (ha : 0 < l2Sq a) (hb : 0 < l2Sq b) :
    Real.sqrt (l2Sq (fun i => a i / Real.sqrt (l2Sq a) - b i / Real.sqrt (l2Sq b))) ≤
      2 * Real.sqrt (l2Sq (fun i => a i - b i)) / Real.sqrt (l2Sq b) := by
  let ea : EuclideanSpace ℝ (Fin D) := WithLp.toLp 2 a
  let eb : EuclideanSpace ℝ (Fin D) := WithLp.toLp 2 b
  have hna_eq : ‖ea‖ = Real.sqrt (l2Sq a) := by
    rw [EuclideanSpace.norm_eq]; unfold l2Sq; congr 1
    refine Finset.sum_congr rfl fun i _ => ?_
    simp [ea, Real.norm_eq_abs, sq_abs]
  have hnb_eq : ‖eb‖ = Real.sqrt (l2Sq b) := by
    rw [EuclideanSpace.norm_eq]; unfold l2Sq; congr 1
    refine Finset.sum_congr rfl fun i _ => ?_
    simp [eb, Real.norm_eq_abs, sq_abs]
  have hdiff_eq : ‖ea - eb‖ = Real.sqrt (l2Sq (fun i => a i - b i)) := by
    rw [EuclideanSpace.norm_eq]; unfold l2Sq; congr 1
    refine Finset.sum_congr rfl fun i _ => ?_
    simp [ea, eb, Real.norm_eq_abs, sq_abs]
  have hlhs_eq : ‖(‖ea‖⁻¹ • ea) - (‖eb‖⁻¹ • eb)‖ =
      Real.sqrt (l2Sq (fun i => a i / Real.sqrt (l2Sq a) - b i / Real.sqrt (l2Sq b))) := by
    rw [EuclideanSpace.norm_eq]; unfold l2Sq; congr 1
    refine Finset.sum_congr rfl fun i _ => ?_
    simp [ea, eb, hna_eq, hnb_eq, Real.norm_eq_abs, sq_abs, inv_mul_eq_div, div_eq_mul_inv, l2Sq]
  have hna_pos : 0 < ‖ea‖ := by rw [hna_eq]; exact Real.sqrt_pos.mpr ha
  have hnb_pos : 0 < ‖eb‖ := by rw [hnb_eq]; exact Real.sqrt_pos.mpr hb
  have hu := unit_vec_diff_bound (norm_pos_iff.mp hna_pos) (norm_pos_iff.mp hnb_pos)
  rwa [hlhs_eq, hdiff_eq, hnb_eq] at hu

/-- Key-perturbation Lipschitz bound for `exactRmsDot`, exposing the exact
`√D · Wmax · 2 ‖k̃ - k‖ / ‖k‖` sensitivity factor. -/
theorem exactRmsDot_key_diff_bound {D : ℕ} (x w k k_tilde : Fin D → ℝ)
    (Wmax : ℝ) (hW : ∀ i, |w i| ≤ Wmax) (hW0 : 0 ≤ Wmax)
    (hx : 0 < l2Sq x) (hk : 0 < l2Sq k) (hkt : 0 < l2Sq k_tilde) :
    |exactRmsDot x w k_tilde - exactRmsDot x w k| ≤
      Real.sqrt (D : ℝ) * Wmax *
        (2 * Real.sqrt (l2Sq (fun i => k_tilde i - k i)) / Real.sqrt (l2Sq k)) := by
  let ux : Fin D → ℝ := fun i => x i / Real.sqrt (l2Sq x)
  let δ : Fin D → ℝ := fun i => k_tilde i / Real.sqrt (l2Sq k_tilde) - k i / Real.sqrt (l2Sq k)
  have hrew : exactRmsDot x w k_tilde - exactRmsDot x w k =
      Real.sqrt (D : ℝ) * ∑ i : Fin D, (ux i * w i) * δ i := by
    unfold exactRmsDot
    rw [← mul_sub]
    congr 1
    rw [show (∑ i : Fin D, x i * w i * k_tilde i) / (Real.sqrt (l2Sq x) * Real.sqrt (l2Sq k_tilde)) -
          (∑ i : Fin D, x i * w i * k i) / (Real.sqrt (l2Sq x) * Real.sqrt (l2Sq k)) =
          ∑ i : Fin D, (x i * w i * k_tilde i / (Real.sqrt (l2Sq x) * Real.sqrt (l2Sq k_tilde)) -
            x i * w i * k i / (Real.sqrt (l2Sq x) * Real.sqrt (l2Sq k))) by
      rw [Finset.sum_sub_distrib, Finset.sum_div, Finset.sum_div]]
    refine Finset.sum_congr rfl fun i _ => ?_
    simp only [ux, δ]; ring
  rw [hrew, abs_mul, abs_of_nonneg (Real.sqrt_nonneg _)]
  have hcs_sq : (∑ i : Fin D, (ux i * w i) * δ i) ^ 2 ≤
      l2Sq (fun i => ux i * w i) * l2Sq δ :=
    Finset.sum_mul_sq_le_sq_mul_sq Finset.univ (fun i => ux i * w i) δ
  have hcs : |∑ i : Fin D, (ux i * w i) * δ i| ≤
      Real.sqrt (l2Sq (fun i => ux i * w i)) * Real.sqrt (l2Sq δ) := by
    rw [← Real.sqrt_mul (l2Sq_nonneg _), ← Real.sqrt_sq_eq_abs]
    exact Real.sqrt_le_sqrt hcs_sq
  have hux_norm : l2Sq ux = 1 := by
    unfold l2Sq ux
    have hsum : ∑ i : Fin D, (x i / Real.sqrt (l2Sq x)) ^ 2 = l2Sq x / (Real.sqrt (l2Sq x)) ^ 2 := by
      unfold l2Sq; rw [Finset.sum_div]
      refine Finset.sum_congr rfl fun i _ => by ring
    rw [hsum, Real.sq_sqrt (le_of_lt hx), div_self (ne_of_gt hx)]
  have hwux_le : l2Sq (fun i => ux i * w i) ≤ Wmax ^ 2 := by
    calc l2Sq (fun i => ux i * w i)
        = ∑ i : Fin D, (ux i) ^ 2 * (w i) ^ 2 := by
            unfold l2Sq; refine Finset.sum_congr rfl fun i _ => by ring
      _ ≤ ∑ i : Fin D, (ux i) ^ 2 * Wmax ^ 2 :=
            Finset.sum_le_sum fun i _ => mul_le_mul_of_nonneg_left
              (by have := hW i; nlinarith [abs_le.mp this]) (sq_nonneg _)
      _ = l2Sq ux * Wmax ^ 2 := by rw [← Finset.sum_mul]; rfl
      _ = Wmax ^ 2 := by rw [hux_norm, one_mul]
  have hwux_sqrt : Real.sqrt (l2Sq (fun i => ux i * w i)) ≤ Wmax := by
    calc Real.sqrt (l2Sq (fun i => ux i * w i))
        ≤ Real.sqrt (Wmax ^ 2) := Real.sqrt_le_sqrt hwux_le
      _ = Wmax := Real.sqrt_sq hW0
  have hδ_le := l2Sq_unit_diff_le hkt hk
  rw [mul_assoc]
  refine mul_le_mul_of_nonneg_left ?_ (Real.sqrt_nonneg _)
  calc |∑ i : Fin D, (ux i * w i) * δ i|
      ≤ Real.sqrt (l2Sq (fun i => ux i * w i)) * Real.sqrt (l2Sq δ) := hcs
    _ ≤ Wmax * (2 * Real.sqrt (l2Sq (fun i => k_tilde i - k i)) / Real.sqrt (l2Sq k)) :=
          mul_le_mul hwux_sqrt hδ_le (Real.sqrt_nonneg _) hW0

/-- Coupled `[W_K; W_V]` gate output bound in the same-branch regime (no sign flip
across `0`), combining `engram_gate_output_bound`, `realSigmoid_lipschitz_quarter`,
`signedSqrtClamped_same_sign_lipschitz`, and `exactRmsDot_key_diff_bound`. -/
theorem engram_kv_coupled_output_bound_same_sign {D : ℕ}
    {E : Type*} [NormedAddCommGroup E] [NormedSpace ℝ E]
    (x_m w k_m k_m_tilde : Fin D → ℝ) (x_out v v_tilde : E)
    (c Wmax : ℝ) (hc : 0 < c) (hW : ∀ i, |w i| ≤ Wmax) (hW0 : 0 ≤ Wmax)
    (hx : 0 < l2Sq x_m) (hk : 0 < l2Sq k_m) (hkt : 0 < l2Sq k_m_tilde)
    (hbranch : (0 ≤ exactRmsDot x_m w k_m_tilde ∧ 0 ≤ exactRmsDot x_m w k_m) ∨
      (exactRmsDot x_m w k_m_tilde < 0 ∧ exactRmsDot x_m w k_m < 0)) :
    let g := realSigmoid (signedSqrtClamped c (exactRmsDot x_m w k_m))
    let g_tilde := realSigmoid (signedSqrtClamped c (exactRmsDot x_m w k_m_tilde))
    ‖(x_out + g_tilde • v_tilde) - (x_out + g • v)‖ ≤
      ‖v_tilde - v‖ +
        (Real.sqrt (D : ℝ) * Wmax / (4 * Real.sqrt c)) *
          (Real.sqrt (l2Sq (fun i => k_m_tilde i - k_m i)) / Real.sqrt (l2Sq k_m)) * ‖v‖ := by
  intro g g_tilde
  have ⟨hg0, hg1⟩ := realSigmoid_mem_Ioo (signedSqrtClamped c (exactRmsDot x_m w k_m_tilde))
  have h1 := engram_gate_output_bound x_out v v_tilde g g_tilde (le_of_lt hg0) (le_of_lt hg1)
  have h2 := realSigmoid_lipschitz_quarter
    (signedSqrtClamped c (exactRmsDot x_m w k_m_tilde))
    (signedSqrtClamped c (exactRmsDot x_m w k_m))
  have h3 := signedSqrtClamped_same_sign_lipschitz hc hbranch
  have h4 := exactRmsDot_key_diff_bound x_m w k_m k_m_tilde Wmax hW hW0 hx hk hkt
  have hgdiff : |g_tilde - g| ≤
      (Real.sqrt (D : ℝ) * Wmax / (4 * Real.sqrt c)) *
        (Real.sqrt (l2Sq (fun i => k_m_tilde i - k_m i)) / Real.sqrt (l2Sq k_m)) := by
    have hsc_pos : 0 < Real.sqrt c := Real.sqrt_pos.mpr hc
    calc |g_tilde - g|
        ≤ |signedSqrtClamped c (exactRmsDot x_m w k_m_tilde) -
            signedSqrtClamped c (exactRmsDot x_m w k_m)| / 4 := h2
      _ ≤ (|exactRmsDot x_m w k_m_tilde - exactRmsDot x_m w k_m| / (2 * Real.sqrt c)) / 4 :=
            div_le_div_of_nonneg_right h3 (by norm_num)
      _ ≤ (Real.sqrt (D : ℝ) * Wmax *
            (2 * Real.sqrt (l2Sq (fun i => k_m_tilde i - k_m i)) / Real.sqrt (l2Sq k_m)) /
            (2 * Real.sqrt c)) / 4 :=
            div_le_div_of_nonneg_right (div_le_div_of_nonneg_right h4 (by positivity)) (by norm_num)
      _ = (Real.sqrt (D : ℝ) * Wmax / (4 * Real.sqrt c)) *
            (Real.sqrt (l2Sq (fun i => k_m_tilde i - k_m i)) / Real.sqrt (l2Sq k_m)) := by
            field_simp [ne_of_gt hsc_pos]
  exact le_trans h1 (add_le_add_right (mul_le_mul_of_nonneg_right hgdiff (norm_nonneg v)) _)

/-- Global coupled `[W_K; W_V]` gate output bound valid unconditionally (including
sign flips across `0`), exposing the `+ (√c / 2) ‖v‖` jump term. -/
theorem engram_kv_coupled_output_bound_global {D : ℕ}
    {E : Type*} [NormedAddCommGroup E] [NormedSpace ℝ E]
    (x_m w k_m k_m_tilde : Fin D → ℝ) (x_out v v_tilde : E)
    (c Wmax : ℝ) (hc : 0 < c) (hW : ∀ i, |w i| ≤ Wmax) (hW0 : 0 ≤ Wmax)
    (hx : 0 < l2Sq x_m) (hk : 0 < l2Sq k_m) (hkt : 0 < l2Sq k_m_tilde) :
    let g := realSigmoid (signedSqrtClamped c (exactRmsDot x_m w k_m))
    let g_tilde := realSigmoid (signedSqrtClamped c (exactRmsDot x_m w k_m_tilde))
    ‖(x_out + g_tilde • v_tilde) - (x_out + g • v)‖ ≤
      ‖v_tilde - v‖ +
        ((Real.sqrt (D : ℝ) * Wmax / (4 * Real.sqrt c)) *
          (Real.sqrt (l2Sq (fun i => k_m_tilde i - k_m i)) / Real.sqrt (l2Sq k_m)) +
          Real.sqrt c / 2) * ‖v‖ := by
  intro g g_tilde
  have ⟨hg0, hg1⟩ := realSigmoid_mem_Ioo (signedSqrtClamped c (exactRmsDot x_m w k_m_tilde))
  have h1 := engram_gate_output_bound x_out v v_tilde g g_tilde (le_of_lt hg0) (le_of_lt hg1)
  have h2 := realSigmoid_lipschitz_quarter
    (signedSqrtClamped c (exactRmsDot x_m w k_m_tilde))
    (signedSqrtClamped c (exactRmsDot x_m w k_m))
  have h3 := signedSqrtClamped_global_bound (a := exactRmsDot x_m w k_m_tilde)
    (b := exactRmsDot x_m w k_m) hc
  have h4 := exactRmsDot_key_diff_bound x_m w k_m k_m_tilde Wmax hW hW0 hx hk hkt
  have hgdiff : |g_tilde - g| ≤
      (Real.sqrt (D : ℝ) * Wmax / (4 * Real.sqrt c)) *
        (Real.sqrt (l2Sq (fun i => k_m_tilde i - k_m i)) / Real.sqrt (l2Sq k_m)) +
        Real.sqrt c / 2 := by
    have hsc_pos : 0 < Real.sqrt c := Real.sqrt_pos.mpr hc
    calc |g_tilde - g|
        ≤ |signedSqrtClamped c (exactRmsDot x_m w k_m_tilde) -
            signedSqrtClamped c (exactRmsDot x_m w k_m)| / 4 := h2
      _ ≤ (|exactRmsDot x_m w k_m_tilde - exactRmsDot x_m w k_m| / (2 * Real.sqrt c) +
            2 * Real.sqrt c) / 4 :=
            div_le_div_of_nonneg_right h3 (by norm_num)
      _ ≤ (Real.sqrt (D : ℝ) * Wmax *
            (2 * Real.sqrt (l2Sq (fun i => k_m_tilde i - k_m i)) / Real.sqrt (l2Sq k_m)) /
            (2 * Real.sqrt c) + 2 * Real.sqrt c) / 4 :=
            div_le_div_of_nonneg_right
              (add_le_add_left (div_le_div_of_nonneg_right h4 (by positivity)) _) (by norm_num)
      _ = (Real.sqrt (D : ℝ) * Wmax / (4 * Real.sqrt c)) *
            (Real.sqrt (l2Sq (fun i => k_m_tilde i - k_m i)) / Real.sqrt (l2Sq k_m)) +
            Real.sqrt c / 2 := by
            field_simp [ne_of_gt hsc_pos]; ring
  exact le_trans h1 (add_le_add_right (mul_le_mul_of_nonneg_right hgdiff (norm_nonneg v)) _)

/-! ### 11. Disjoint-Head Table-Level SVD Fusion (`CM-56`) -/

/-- Pre-rotating disjoint per-head table slices by orthogonal `Q h ∈ O(d)` and
fusing `W' h = W h (Q h)ᵀ` leaves `bridgeSum` identically unchanged for every
head-consistent lookup `rowOf` and preserves every table row's L2 norm. -/
theorem disjoint_head_table_rotation_exact {Row : Type*} {H D d : ℕ}
    (sliceOf : Row → Fin H)
    (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (Q : Fin H → Matrix (Fin d) (Fin d) ℝ)
    (hQ : ∀ h : Fin H, Q h ∈ Matrix.orthogonalGroup (Fin d) ℝ)
    (T : Row → Fin d → ℝ)
    (rowOf : Fin H → Row)
    (hcons : ∀ h : Fin H, sliceOf (rowOf h) = h) :
    let T' : Row → Fin d → ℝ := fun r => (Q (sliceOf r)).mulVec (T r)
    let W' : Fin H → Matrix (Fin D) (Fin d) ℝ := fun h => W h * (Q h)ᵀ
    bridgeSum W' (fun h => T' (rowOf h)) = bridgeSum W (fun h => T (rowOf h)) ∧
      ∀ r : Row, l2Sq (T' r) = l2Sq (T r) := by
  intro T' W'
  constructor
  · unfold bridgeSum
    refine Finset.sum_congr rfl fun h _ => ?_
    simp only [W', T', hcons h]
    rw [Matrix.mulVec_mulVec, Matrix.mul_assoc,
      (Matrix.mem_orthogonalGroup_iff' (A := Q h)).mp (hQ h), Matrix.mul_one]
  · intro r
    exact l2Sq_orthog_mulVec (hQ (sliceOf r)) (T r)

/-- Linearity lift of `disjoint_head_table_rotation_exact` for multi-row per-head
gathers `∑ r ∈ S h, a h r • T r` with head-consistent sets `S h`. -/
theorem disjoint_head_table_gather_rotation_exact {Row : Type*} {H D d : ℕ}
    (sliceOf : Row → Fin H)
    (W : Fin H → Matrix (Fin D) (Fin d) ℝ)
    (Q : Fin H → Matrix (Fin d) (Fin d) ℝ)
    (hQ : ∀ h : Fin H, Q h ∈ Matrix.orthogonalGroup (Fin d) ℝ)
    (T : Row → Fin d → ℝ)
    (S : Fin H → Finset Row)
    (a : Fin H → Row → ℝ)
    (hcons : ∀ h : Fin H, ∀ r ∈ S h, sliceOf r = h) :
    let T' : Row → Fin d → ℝ := fun r => (Q (sliceOf r)).mulVec (T r)
    let W' : Fin H → Matrix (Fin D) (Fin d) ℝ := fun h => W h * (Q h)ᵀ
    bridgeSum W' (fun h => ∑ r ∈ S h, a h r • T' r) =
      bridgeSum W (fun h => ∑ r ∈ S h, a h r • T r) := by
  intro T' W'
  unfold bridgeSum
  refine Finset.sum_congr rfl fun h _ => ?_
  rw [Matrix.mulVec_sum, Matrix.mulVec_sum]
  refine Finset.sum_congr rfl fun r hr => ?_
  simp only [Matrix.mulVec_smul, W', T', hcons h r hr]
  rw [Matrix.mulVec_mulVec, Matrix.mul_assoc,
    (Matrix.mem_orthogonalGroup_iff' (A := Q h)).mp (hQ h), Matrix.mul_one]

/-! ### 12. Discrete RTN/SR Uniform Quantizer & FP16 Scale-Rounding Envelope (`CM-57`) -/

/-- Unclipped round-to-nearest pointwise error bound `|round(x/s) * s - x| ≤ s / 2`. -/
theorem rtn_pointwise_error_le {x s : ℝ} (hs : 0 < s) :
    |((round (x / s) : ℤ) : ℝ) * s - x| ≤ s / 2 := by
  have hrew : ((round (x / s) : ℤ) : ℝ) * s - x = -((x / s - (round (x / s) : ℝ)) * s) := by
    field_simp [ne_of_gt hs]; ring
  rw [hrew, abs_neg, abs_mul, abs_of_pos hs]
  have hr := abs_sub_round (x / s)
  linarith [mul_le_mul_of_nonneg_right hr (le_of_lt hs)]

/-- Clipped symmetric `2^b`-level RTN error bound inside the no-overload interval
`|x| ≤ half * s` (no clipping occurs). -/
theorem rtn_clipped_error_le {x s half : ℝ} (hs : 0 < s) (hx : |x| ≤ half * s) :
    let x_clip := max (-(half * s)) (min (half * s) x)
    |((round (x_clip / s) : ℤ) : ℝ) * s - x| ≤ s / 2 := by
  intro x_clip
  have hlo : -(half * s) ≤ x := (abs_le.mp hx).1
  have hhi : x ≤ half * s := (abs_le.mp hx).2
  have hclip : x_clip = x := by
    simp only [x_clip, min_eq_right hhi, max_eq_right hlo]
  rw [hclip]
  exact rtn_pointwise_error_le hs

/-- Stochastic-rounding Bernoulli unbiasedness and maximum variance `s² / 4`. -/
theorem sr_bernoulli_unbiased_and_var_le {u : ℝ} (_hu0 : 0 ≤ u) (_hu1 : u ≤ 1) (fl s : ℝ) :
    ((1 - u) * fl + u * (fl + 1)) * s = (fl + u) * s ∧
      s ^ 2 * (u * (1 - u)) ≤ s ^ 2 / 4 := by
  constructor
  · ring
  · have hvar : u * (1 - u) ≤ 1 / 4 := by nlinarith [sq_nonneg (u - 1 / 2)]
    nlinarith [sq_nonneg s]

/-- Pointwise per-coordinate inequality `(min u (1 - u))² ≤ u(1 - u)` on `[0, 1]`.
Note: does NOT imply RTN dominates SR under linear accumulation across tiles/heads,
where SR's unbiasedness enables `1/γ` variance cancellation. -/
theorem rtn_sq_err_le_sr_var {u : ℝ} (hu0 : 0 ≤ u) (hu1 : u ≤ 1) :
    (min u (1 - u)) ^ 2 ≤ u * (1 - u) := by
  rcases le_total u (1 - u) with h | h
  · rw [min_eq_left h]; nlinarith
  · rw [min_eq_right h]; nlinarith

/-- Symmetric `2^b`-level quantizer step inflation factor vs continuous `2⁻ᵇ` for `b ≥ 1`. -/
theorem symmetric_quant_levels_ratio {b : ℕ} (hb : 1 ≤ b) :
    (1 : ℝ) / ((2 ^ b - 1 : ℕ) : ℝ) ≤ 2 / (2 : ℝ) ^ b ∧
      ((2 : ℝ) ^ b / ((2 ^ b - 1 : ℕ) : ℝ)) ^ 2 ≤ 4 := by
  have h2b_ge2 : (2 : ℕ) ≤ 2 ^ b := by
    calc 2 = 2 ^ 1 := by norm_num
      _ ≤ 2 ^ b := Nat.pow_le_pow_right (by norm_num) hb
  have hcast : ((2 ^ b - 1 : ℕ) : ℝ) = (2 : ℝ) ^ b - 1 := by
    rw [Nat.cast_sub (by omega : 1 ≤ 2 ^ b), Nat.cast_pow, Nat.cast_ofNat, Nat.cast_one]
  have h2b_r : (2 : ℝ) ≤ (2 : ℝ) ^ b := by exact_mod_cast h2b_ge2
  have hden_pos : 0 < (2 : ℝ) ^ b - 1 := by linarith
  have hratio : (2 : ℝ) ^ b / ((2 : ℝ) ^ b - 1) ≤ 2 := by
    rw [div_le_iff₀ hden_pos]; linarith
  rw [hcast]
  constructor
  · rw [div_le_div_iff₀ hden_pos (by linarith)]; linarith
  · nlinarith [div_nonneg (show 0 ≤ (2 : ℝ) ^ b by linarith) (le_of_lt hden_pos)]

/-- Tighter symmetric `2^b`-level inflation factor `≤ 16/9` for `b ≥ 2`. -/
theorem symmetric_quant_levels_ratio_ge2 {b : ℕ} (hb : 2 ≤ b) :
    ((2 : ℝ) ^ b / ((2 ^ b - 1 : ℕ) : ℝ)) ^ 2 ≤ 16 / 9 := by
  have h2b_ge4 : (4 : ℕ) ≤ 2 ^ b := by
    calc 4 = 2 ^ 2 := by norm_num
      _ ≤ 2 ^ b := Nat.pow_le_pow_right (by norm_num) hb
  have hcast : ((2 ^ b - 1 : ℕ) : ℝ) = (2 : ℝ) ^ b - 1 := by
    rw [Nat.cast_sub (by omega : 1 ≤ 2 ^ b), Nat.cast_pow, Nat.cast_ofNat, Nat.cast_one]
  have h2b_r : (4 : ℝ) ≤ (2 : ℝ) ^ b := by exact_mod_cast h2b_ge4
  have hden_pos : 0 < (2 : ℝ) ^ b - 1 := by linarith
  have hratio : (2 : ℝ) ^ b / ((2 : ℝ) ^ b - 1) ≤ 4 / 3 := by
    rw [div_le_iff₀ hden_pos]; linarith
  rw [hcast]
  nlinarith [div_nonneg (show 0 ≤ (2 : ℝ) ^ b by linarith) (le_of_lt hden_pos)]

/-- Exact weighted truncation-vs-quantization crossover matching `svd_prefix_truncation_exact`. -/
theorem zero_bit_cutoff_dominates {d : ℕ} (B : Finset (Fin d)) (σSq x q : Fin d → ℝ)
    (hcut : ∑ c ∈ B, σSq c * (x c) ^ 2 < ∑ c ∈ B, σSq c * (q c - x c) ^ 2) :
    ∑ c ∈ B, σSq c * (0 - x c) ^ 2 < ∑ c ∈ B, σSq c * (q c - x c) ^ 2 := by
  have heq : ∑ c ∈ B, σSq c * (0 - x c) ^ 2 = ∑ c ∈ B, σSq c * (x c) ^ 2 := by
    refine Finset.sum_congr rfl fun c _ => by ring
  rwa [heq]

/-- Combined RTN + multiplicative scale-rounding (`ŝ ∈ [(1-δ)s, (1+δ)s]`) error
envelope, explicitly capturing downward clipping overload `half · δ · s` when `ŝ < s`. -/
theorem fp16_scale_rounding_rtn_envelope {x M s s_hat δ half : ℝ}
    (hs : 0 < s) (hhalf : 0 ≤ half) (hrel : M = half * s) (hx : |x| ≤ M)
    (hδ0 : 0 ≤ δ) (hδ1 : δ < 1)
    (hlo : (1 - δ) * s ≤ s_hat) (hhi : s_hat ≤ (1 + δ) * s) :
    let x_clip := max (-(half * s_hat)) (min (half * s_hat) x)
    |((round (x_clip / s_hat) : ℤ) : ℝ) * s_hat - x| ≤
      (1 + δ) * s / 2 + half * δ * s := by
  intro x_clip
  have hshat_pos : 0 < s_hat := lt_of_lt_of_le (mul_pos (by linarith) hs) hlo
  have h1 : |((round (x_clip / s_hat) : ℤ) : ℝ) * s_hat - x_clip| ≤ s_hat / 2 :=
    rtn_pointwise_error_le hshat_pos
  have h2 : |x_clip - x| ≤ half * δ * s := by
    have hx_lo : -(half * s) ≤ x := by linarith [(abs_le.mp hx).1, hrel]
    have hx_hi : x ≤ half * s := by linarith [(abs_le.mp hx).2, hrel]
    have hdiff_s : half * (s - s_hat) ≤ half * δ * s := by
      have : s - s_hat ≤ δ * s := by linarith
      nlinarith
    have hbound : 0 ≤ half * δ * s := by positivity
    by_cases hgt : half * s_hat < x
    · have hxc : x_clip = half * s_hat := by
        simp only [x_clip, min_eq_left (le_of_lt hgt),
          max_eq_right (show -(half * s_hat) ≤ half * s_hat by nlinarith)]
      rw [hxc, abs_of_nonpos (by linarith)]; linarith
    · by_cases hlt : x < -(half * s_hat)
      · have hxc : x_clip = -(half * s_hat) := by
          simp only [x_clip, min_eq_right (show x ≤ half * s_hat by linarith),
            max_eq_left (le_of_lt hlt)]
        rw [hxc, abs_of_nonneg (by linarith)]; linarith
      · have hxc : x_clip = x := by
          simp only [x_clip, min_eq_right (le_of_not_gt hgt),
            max_eq_right (le_of_not_gt hlt)]
        rw [hxc, sub_self, abs_zero]; exact hbound
  have htri : |((round (x_clip / s_hat) : ℤ) : ℝ) * s_hat - x| ≤
      |((round (x_clip / s_hat) : ℤ) : ℝ) * s_hat - x_clip| + |x_clip - x| := by
    rw [show ((round (x_clip / s_hat) : ℤ) : ℝ) * s_hat - x =
        (((round (x_clip / s_hat) : ℤ) : ℝ) * s_hat - x_clip) + (x_clip - x) by ring]
    exact abs_add_le _ _
  linarith

end LaserCortex.ConditionalMemory.BridgeDither
