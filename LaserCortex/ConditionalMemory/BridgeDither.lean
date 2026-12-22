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

All theorems are proved cleanly over exact reals with zero sorries and zero
compiler-trust axioms (standard three axioms only: `propext`,
`Classical.choice`, `Quot.sound`).

## Honest boundaries (Hypothesized / Not formalized)

- `exactRmsDot` models the ideal `eps = 0` RMS-normalized dot product
  (including the `√D` factor matching `pleio/model.py:211-213`); the runtime
  overflow-safe scaling branch (`> 1e15`) and `eps = 1e-20` remain outside
  this module.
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

end LaserCortex.ConditionalMemory.BridgeDither
