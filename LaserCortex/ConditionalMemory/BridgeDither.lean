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
2. **Level 2b — Dyadic Haar subband symmetry (`Aut(T_J)`):**
   `haar_dc_pair_swap_invariant`, `haar_detail_energy_pair_swap_invariant`, plus
   negative control `haar_detail_not_perm_invariant` showing non-dyadic swaps
   break Haar detail energy.
3. **Level 1↔2 — Block-linear bridge gauge (`GL(d)^H ⋊ S_H`) &
   conformal-orthogonal subgroup (`(ℝ_{>0} × O(d))^H ⋊ S_H`):**
   `l2Sq_orthog_mulVec`, `frobSq_mul_orthog`, `frobSq_orthog_mul`,
   `bridgeSum_gl_gauge_invariant`, `bridgeSum_head_perm_invariant`,
   `bridgeCoherence_head_perm_invariant`, `bridgeSubspaceGain_head_perm_invariant`,
   `bridge_conformal_orthog_invariance`, `bridge_output_orthog_invariance`.
4. **2-coordinate bridge NSR law & orthogonal/Haar basis MSE:**
   `bridgeCoherence_nonneg`, `bridgeCoherence_le_heads`,
   `bridgeSubspaceGain_nonneg`, `bridge_kernel_annihilation`,
   `bridge_single_head_isotropic_mse`, `bridge_basis_diag_mse`,
   `bridge_expected_nsr_eq`, `bridge_expected_nsr_le`.
5. **Level 0 — Gate interface (`engram_gate_apply`):**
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
- `bridge_basis_diag_mse` quantifies over any orthogonal `Q ∈ O(d)` (covering
  both 1D Haar `H_d` and SVD right-singular basis `V_hᵀ`); SVD existence itself
  is not re-proved here.

Register: `engram-lse/docs/CLAIMS.md` (`CM-39`…`CM-44`).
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

/-! #### Level 2b: Dyadic Haar subband symmetry (`Aut(T_J)`) vs non-dyadic breaking -/

/-- Sibling swap inside every adjacent dyadic pair `(2k, 2k+1)`. -/
def pairSwap {E : Type*} (x : ℕ → E) (i : ℕ) : E :=
  if i % 2 = 0 then x (i + 1) else x (i - 1)

private theorem pairSwap_pair_add {E : Type*} [AddCommMonoid E] (x : ℕ → E) (k : ℕ) :
    pairSwap x (2 * k) + pairSwap x (2 * k + 1) = x (2 * k) + x (2 * k + 1) := by
  have heven : (2 * k) % 2 = 0 := by omega
  have hodd : (2 * k + 1) % 2 ≠ 0 := by omega
  simp [pairSwap, heven, add_comm]

private theorem pairSwap_pair_sub {E : Type*} [AddCommGroup E] (x : ℕ → E) (k : ℕ) :
    pairSwap x (2 * k) - pairSwap x (2 * k + 1) = -(x (2 * k) - x (2 * k + 1)) := by
  have heven : (2 * k) % 2 = 0 := by omega
  simp [pairSwap, heven]

private theorem sum_range_two_mul_pair {E : Type*} [AddCommMonoid E] (m : ℕ) (f : ℕ → E) :
    ∑ i ∈ Finset.range (2 * m), f i = ∑ k ∈ Finset.range m, (f (2 * k) + f (2 * k + 1)) := by
  induction m with
  | zero => simp
  | succ m ih =>
      rw [show 2 * (m + 1) = 2 * m + 1 + 1 by ring, Finset.sum_range_succ, Finset.sum_range_succ,
        ih, Finset.sum_range_succ, add_assoc]

private theorem sum_Ico_pairSwap_eq {E : Type*} [AddCommMonoid E] (a m : ℕ) (x : ℕ → E) :
    ∑ i ∈ Finset.Ico (2 * a) (2 * (a + m)), pairSwap x i =
      ∑ i ∈ Finset.Ico (2 * a) (2 * (a + m)), x i := by
  have hset : Finset.Ico (2 * a) (2 * (a + m)) =
      (Finset.range (2 * m)).image (fun t => 2 * a + t) := by
    ext t
    simp only [Finset.mem_Ico, Finset.mem_image, Finset.mem_range]
    constructor
    · intro h; exact ⟨t - 2 * a, by omega, by omega⟩
    · rintro ⟨s, hs, rfl⟩; omega
  rw [hset, Finset.sum_image (fun _ _ _ _ h => by omega),
    Finset.sum_image (fun _ _ _ _ h => by omega),
    sum_range_two_mul_pair, sum_range_two_mul_pair]
  refine Finset.sum_congr rfl fun k _ => ?_
  have h1 : 2 * a + 2 * k = 2 * (a + k) := by ring
  have h2 : 2 * a + (2 * k + 1) = 2 * (a + k) + 1 := by ring
  rw [h1, h2]
  exact pairSwap_pair_add x (a + k)

theorem haar_dc_pair_swap_invariant {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (J : ℕ) (x : ℕ → E) :
    haarDC (J + 1) (pairSwap x) = haarDC (J + 1) x := by
  unfold haarDC
  congr 1
  rw [show 2 ^ (J + 1) = 2 * 2 ^ J by ring, sum_range_two_mul_pair, sum_range_two_mul_pair]
  refine Finset.sum_congr rfl fun k _ => pairSwap_pair_add x k

theorem haar_detail_energy_pair_swap_invariant {E : Type*}
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (J j : ℕ) (hj : j < J + 1) (x : ℕ → E) :
    ∑ k ∈ Finset.range (2 ^ j), ‖haarDetail (J + 1) j k (pairSwap x)‖ ^ 2 =
      ∑ k ∈ Finset.range (2 ^ j), ‖haarDetail (J + 1) j k x‖ ^ 2 := by
  refine Finset.sum_congr rfl fun k _ => ?_
  by_cases hlt : j < J
  · have hlen1 : 2 ^ (J + 1 - j) = 2 * 2 ^ (J - j) := by
      rw [show J + 1 - j = (J - j) + 1 by omega, pow_succ]; ring
    have hhalf : 2 ^ (J - j) = 2 * 2 ^ (J - 1 - j) := by
      rw [show J - j = (J - 1 - j) + 1 by omega, pow_succ]; ring
    have hdet : haarDetail (J + 1) j k (pairSwap x) = haarDetail (J + 1) j k x := by
      unfold haarDetail
      congr 1
      rw [hlen1, show J + 1 - 1 = J from Nat.add_sub_cancel J 1]
      congr 1
      · rw [show k * (2 * 2 ^ (J - j)) = 2 * (k * 2 ^ (J - j)) by ring,
          show 2 * (k * 2 ^ (J - j)) + 2 ^ (J - j) =
            2 * (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) by rw [hhalf]; ring]
        exact sum_Ico_pairSwap_eq (k * 2 ^ (J - j)) (2 ^ (J - 1 - j)) x
      · rw [show k * (2 * 2 ^ (J - j)) + 2 ^ (J - j) =
            2 * (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) by rw [hhalf]; ring,
          show k * (2 * 2 ^ (J - j)) + 2 * 2 ^ (J - j) =
            2 * (k * 2 ^ (J - j) + 2 ^ (J - 1 - j) + 2 ^ (J - 1 - j)) by rw [hhalf]; ring]
        exact sum_Ico_pairSwap_eq (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) (2 ^ (J - 1 - j)) x
    rw [hdet]
  · have hjeq : j = J := by omega
    rw [hjeq]
    have hdet : haarDetail (J + 1) J k (pairSwap x) = -haarDetail (J + 1) J k x := by
      unfold haarDetail
      have h1 : J + 1 - J = 1 := by omega
      have h2 : J + 1 - 1 - J = 0 := by omega
      rw [h1, h2]
      simp only [pow_one, pow_zero, mul_comm k 2, Nat.Ico_succ_singleton, Finset.sum_singleton]
      rw [pairSwap_pair_sub x k, smul_neg]
    rw [hdet, norm_neg]

/-- Negative control: a non-dyadic permutation (swapping indices `1` and `2` in `Fin 4`)
destroys Haar detail energy at scale `j = 0`. -/
theorem haar_detail_not_perm_invariant :
    let x : ℕ → ℝ := fun i => if i = 0 ∨ i = 1 then 1 else 0
    let x' : ℕ → ℝ := fun i => if i = 0 ∨ i = 2 then 1 else 0
    ‖haarDetail 2 0 0 x‖ ^ 2 = 1 ∧
    ‖haarDetail 2 0 0 x'‖ ^ 2 = 0 ∧
    ‖haarDetail 2 0 0 x‖ ^ 2 ≠ ‖haarDetail 2 0 0 x'‖ ^ 2 := by
  intro x x'
  have h1 : ‖haarDetail 2 0 0 x‖ ^ 2 = 1 := by
    unfold haarDetail
    have ha : Finset.Ico 0 2 = {0, 1} := by decide
    have hb : Finset.Ico 2 4 = {2, 3} := by decide
    simp only [Nat.sub_zero, zero_mul, zero_add, Nat.reducePow, Nat.reduceSub, ha, hb,
      Finset.sum_pair (by decide : (0 : ℕ) ≠ 1), Finset.sum_pair (by decide : (2 : ℕ) ≠ 3)]
    simp [x]
    norm_num
  have h2 : ‖haarDetail 2 0 0 x'‖ ^ 2 = 0 := by
    unfold haarDetail
    have ha : Finset.Ico 0 2 = {0, 1} := by decide
    have hb : Finset.Ico 2 4 = {2, 3} := by decide
    simp only [Nat.sub_zero, zero_mul, zero_add, Nat.reducePow, Nat.reduceSub, ha, hb,
      Finset.sum_pair (by decide : (0 : ℕ) ≠ 1), Finset.sum_pair (by decide : (2 : ℕ) ≠ 3)]
    simp [x']
  exact ⟨h1, h2, by linarith⟩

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

/-! ### 4. Level 0 — Gate Interface (`engram_gate_apply` Projective Key & Value 1-Lipschitz) -/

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
