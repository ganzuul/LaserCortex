import Mathlib

/-!
# TileDither — Composable dithered tiles & Haar subband skyline (Lean certificates)

Lean-first design contract for Tier-2 composable dithered tiles and the 1D
orthonormal Haar subband skyline separating `ΣΔ` error-diffusion, uncorrelated
dithering, high-precision retention, and pruned/absent BCSR tiles.

## Certified here (`sorry`-free, zero `native_decide`, standard 3 axioms; CLAIMS CM-32…CM-37)

1. **Coherence ratio (Def 3.1):** `coherence_nonneg`, `coherence_pos`,
   `coherence_le_card`, `coherence_orthogonal`, `coherence_aligned_equal`.
   Note: equality `γ(S) = |S|` requires equal *weighted* vectors `w i • v i = u`,
   not merely colinear directions.
2. **Finite probability model, expected NSR decay, Chebyshev & negative control
   (Thm 1(1), 1(2a), 1(2b)):** `expected_nsr_le`, `chebyshev_nsr_tail`, and the
   algebraic `Equiv.Perm` counterexample `uncorrelated_fails_hoeffding` at
   `n = 64` proving uncorrelatedness alone does *not* imply exponential tails
   (`1/64 > 2 * exp(-8)`).
3. **Pinelis Hilbert-space Hoeffding & minimum bit-width law (Thm 1(2c), 1(3)):**
   `pinelis_cosh_mgf_bound`, `pinelis_hilbert_hoeffding_raw`,
   `pinelis_tile_dither_hoeffding`, `tile_dither_hoeffding_8`,
   `min_bitwidth_sufficient`, `doubling_coherence_saves_half_bit`.
4. **Premature nonlinearity bias:** `quadratic_premature_nonlinearity_bias` and
   `strong_convex_premature_nonlinearity_bias` (requiring `0 ≤ w i`).
5. **Deterministic `ΣΔ` error-diffusion tiles (Thm 2):** zero-indexed
   `sigmaDelta_full_block_sum`, `sigmaDelta_full_block_bound`,
   `sigmaDelta_relative_decay`, `sigmaDelta_subset_identity`,
   `sigmaDelta_fragmentation_bound`, `sigmaDelta_fragmentation_bound_zero_mem`,
   `sigmaDelta_abel_weighted_bound`, and negative control
   `sigmaDelta_alternating_weights_blowup`.
6. **Haar subband skyline:** `coherence_eq_haar_dc`, `haar_parseval`,
   `sigmaDelta_haar_dc`, `sigmaDelta_haar_detail`,
   `sigmaDelta_haar_detail_expected_interior`,
   `sigmaDelta_haar_detail_expected_boundary`,
   `white_dither_haar_detail_expected`,
   `haar_skyline_crossover_interior`, `haar_skyline_crossover_boundary`.

## Honest boundaries (Hypothesized / Not formalized)

- **Per-query vs simultaneous:** Theorem 1 proves `∀ S, P(bad(S)) ≤ δ` for a
  fixed subset `S` and fixed weights `w`, *not* simultaneous table-wide validity
  `P(∀ S, ¬bad(S)) ≥ 1 - δ` (a union bound over subsets adds `k log N` and can
  erase the coherence gain).
- **Randomized quantizer vs deterministic hashing:** `FinProb Ω` models random
  dither draws. Deterministic pack-time `hash(tile_id)` dithering fixes a single
  realization reused across all queries and is *not* covered.
- **Non-adaptive routing:** Adaptive `(S(q), w(q))` trained or conditioned on
  quantized tiles breaks zero-mean independence `E[w_i η_i] = 0`.
- **Non-convex activations:** The Jensen bias lower bound assumes `0 ≤ w i` and
  `m`-strong convexity; non-convex activations (`SiLU`, `GELU`, `tanh`) are
  excluded.
- **`ΣΔ` no-overload hypothesis:** Finite-bit quantizers satisfy `‖e i‖ ≤ B`
  only when free of overload/clipping.
- **Haar axis ordering & equal variance:** Haar skyline crossover at `L_j = 8`
  assumes an ordered axis and equal per-step quantizer variance `σsq` across
  uncorrelated feedback states.

Register: `engram-lse/docs/CLAIMS.md`.
-/

namespace LaserCortex.ConditionalMemory.TileDither

open scoped BigOperators

/-! ### 1. Coherence Ratio (Def 3.1) -/

section Coherence

variable {ι E : Type*} [DecidableEq ι] [NormedAddCommGroup E] [InnerProductSpace ℝ E]

/-- Weighted linear composition of a tile subset. -/
def weightedSum (S : Finset ι) (w : ι → ℝ) (v : ι → E) : E :=
  ∑ i ∈ S, w i • v i

/-- Sum of squared norms of the weighted tiles. -/
def weightedEnergy (S : Finset ι) (w : ι → ℝ) (v : ι → E) : ℝ :=
  ∑ i ∈ S, (w i) ^ 2 * ‖v i‖ ^ 2

/-- Tile composition coherence ratio `γ(S) = ‖∑ w_i v_i‖² / ∑ w_i² ‖v_i‖²`. -/
noncomputable def coherence (S : Finset ι) (w : ι → ℝ) (v : ι → E) : ℝ :=
  ‖weightedSum S w v‖ ^ 2 / weightedEnergy S w v

theorem weightedEnergy_nonneg (S : Finset ι) (w : ι → ℝ) (v : ι → E) :
    0 ≤ weightedEnergy S w v := by
  exact Finset.sum_nonneg fun i _ => mul_nonneg (sq_nonneg _) (sq_nonneg _)

theorem weightedEnergy_pos_of_weightedSum_ne_zero (S : Finset ι) (w : ι → ℝ) (v : ι → E)
    (hy : weightedSum S w v ≠ 0) : 0 < weightedEnergy S w v := by
  have hne : ∃ i ∈ S, w i • v i ≠ 0 := by
    by_contra h
    push_neg at h
    apply hy
    simp [weightedSum, Finset.sum_eq_zero h]
  rcases hne with ⟨i, hi, hwi⟩
  have hterm : 0 < (w i) ^ 2 * ‖v i‖ ^ 2 := by
    have hnorm : 0 < ‖w i • v i‖ := norm_pos_iff.mpr hwi
    have hsq : 0 < ‖w i • v i‖ ^ 2 := sq_pos_of_pos hnorm
    rwa [norm_smul, mul_pow, Real.norm_eq_abs, sq_abs] at hsq
  exact lt_of_lt_of_le hterm
    (Finset.single_le_sum (f := fun j => (w j) ^ 2 * ‖v j‖ ^ 2)
      (fun j _ => mul_nonneg (sq_nonneg _) (sq_nonneg _)) hi)

theorem coherence_nonneg (S : Finset ι) (w : ι → ℝ) (v : ι → E) :
    0 ≤ coherence S w v :=
  div_nonneg (sq_nonneg _) (weightedEnergy_nonneg S w v)

theorem coherence_pos (S : Finset ι) (w : ι → ℝ) (v : ι → E)
    (hy : weightedSum S w v ≠ 0) : 0 < coherence S w v :=
  div_pos (sq_pos_of_pos (norm_pos_iff.mpr hy))
    (weightedEnergy_pos_of_weightedSum_ne_zero S w v hy)

theorem coherence_le_card (S : Finset ι) (w : ι → ℝ) (v : ι → E) :
    coherence S w v ≤ (S.card : ℝ) := by
  unfold coherence
  by_cases hE : weightedEnergy S w v = 0
  · simp [hE]
  · have hEpos : 0 < weightedEnergy S w v :=
      lt_of_le_of_ne (weightedEnergy_nonneg S w v) (Ne.symm hE)
    rw [div_le_iff₀ hEpos]
    have h1 : ‖weightedSum S w v‖ ≤ ∑ i ∈ S, ‖w i • v i‖ :=
      norm_sum_le S (fun i => w i • v i)
    have h2 : ‖weightedSum S w v‖ ^ 2 ≤ (∑ i ∈ S, ‖w i • v i‖) ^ 2 :=
      pow_le_pow_left₀ (norm_nonneg _) h1 2
    have h3 : (∑ i ∈ S, ‖w i • v i‖) ^ 2 ≤ (S.card : ℝ) * ∑ i ∈ S, ‖w i • v i‖ ^ 2 :=
      sq_sum_le_card_mul_sum_sq
    have h4 : ∑ i ∈ S, ‖w i • v i‖ ^ 2 = weightedEnergy S w v := by
      unfold weightedEnergy
      refine Finset.sum_congr rfl fun i _ => ?_
      rw [norm_smul, mul_pow, Real.norm_eq_abs, sq_abs]
    rw [h4] at h3
    exact le_trans h2 h3

private theorem norm_sq_sum_eq_sum_inner (S : Finset ι) (x : ι → E) :
    ‖∑ i ∈ S, x i‖ ^ 2 = ∑ i ∈ S, ∑ j ∈ S, @inner ℝ E _ (x i) (x j) := by
  rw [← @real_inner_self_eq_norm_sq E _ _ (∑ i ∈ S, x i), sum_inner]
  refine Finset.sum_congr rfl fun i _ => ?_
  rw [inner_sum]

theorem coherence_orthogonal (S : Finset ι) (w : ι → ℝ) (v : ι → E)
    (hE : 0 < weightedEnergy S w v)
    (horth : ∀ i ∈ S, ∀ j ∈ S, i ≠ j → @inner ℝ E _ (v i) (v j) = 0) :
    coherence S w v = 1 := by
  unfold coherence
  rw [div_eq_one_iff_eq (ne_of_gt hE)]
  unfold weightedSum
  rw [norm_sq_sum_eq_sum_inner]
  unfold weightedEnergy
  refine Finset.sum_congr rfl fun i hi => ?_
  rw [Finset.sum_eq_single i]
  · rw [inner_smul_left, inner_smul_right, real_inner_self_eq_norm_sq]
    simp [pow_two, mul_assoc]
  · intro j hj hji
    rw [inner_smul_left, inner_smul_right, horth i hi j hj (Ne.symm hji)]
    simp
  · intro hi'
    exact absurd hi hi'

theorem coherence_aligned_equal (S : Finset ι) (w : ι → ℝ) (v : ι → E) (u : E)
    (hS : S.Nonempty) (hu : u ≠ 0) (heq : ∀ i ∈ S, w i • v i = u) :
    coherence S w v = (S.card : ℝ) := by
  unfold coherence
  have hsum : weightedSum S w v = (S.card : ℝ) • u := by
    unfold weightedSum
    rw [Finset.sum_congr rfl heq, Finset.sum_const, Nat.cast_smul_eq_nsmul]
  have hEn : weightedEnergy S w v = (S.card : ℝ) * ‖u‖ ^ 2 := by
    unfold weightedEnergy
    have hterm : ∀ i ∈ S, (w i) ^ 2 * ‖v i‖ ^ 2 = ‖u‖ ^ 2 := by
      intro i hi
      have : ‖w i • v i‖ ^ 2 = ‖u‖ ^ 2 := by rw [heq i hi]
      rwa [norm_smul, mul_pow, Real.norm_eq_abs, sq_abs] at this
    rw [Finset.sum_congr rfl hterm, Finset.sum_const, nsmul_eq_mul]
  rw [hsum, hEn, norm_smul, mul_pow, Real.norm_eq_abs, sq_abs]
  have hcard : (S.card : ℝ) ≠ 0 := Nat.cast_ne_zero.mpr (Finset.card_pos.mpr hS).ne'
  have hun : ‖u‖ ^ 2 ≠ 0 := pow_ne_zero 2 (norm_ne_zero_iff.mpr hu)
  field_simp [hcard, hun]

end Coherence

/-! ### 2. Finite Probability Model, Expected NSR Decay, Chebyshev & Negative Control -/

section FinProb

/-- A discrete probability distribution on a finite sample space `Ω`. -/
structure FinProb (Ω : Type*) [Fintype Ω] where
  p : Ω → ℝ
  nonneg : ∀ ω, 0 ≤ p ω
  sum_eq_one : ∑ ω : Ω, p ω = 1

def FinProb.expect {Ω : Type*} [Fintype Ω] (μ : FinProb Ω) (f : Ω → ℝ) : ℝ :=
  ∑ ω : Ω, μ.p ω * f ω

def FinProb.expectVec {Ω E : Type*} [Fintype Ω] [AddCommMonoid E] [Module ℝ E]
    (μ : FinProb Ω) (f : Ω → E) : E :=
  ∑ ω : Ω, μ.p ω • f ω

def FinProb.prob {Ω : Type*} [Fintype Ω] (μ : FinProb Ω) (P : Ω → Prop) [DecidablePred P] : ℝ :=
  ∑ ω ∈ Finset.univ.filter P, μ.p ω

theorem FinProb.expect_nonneg {Ω : Type*} [Fintype Ω] (μ : FinProb Ω) (f : Ω → ℝ)
    (hf : ∀ ω, 0 ≤ f ω) : 0 ≤ μ.expect f :=
  Finset.sum_nonneg fun ω _ => mul_nonneg (μ.nonneg ω) (hf ω)

theorem FinProb.expect_add {Ω : Type*} [Fintype Ω] (μ : FinProb Ω) (f g : Ω → ℝ) :
    μ.expect (fun ω => f ω + g ω) = μ.expect f + μ.expect g := by
  unfold FinProb.expect
  simp [mul_add, Finset.sum_add_distrib]

theorem FinProb.expect_sub {Ω : Type*} [Fintype Ω] (μ : FinProb Ω) (f g : Ω → ℝ) :
    μ.expect (fun ω => f ω - g ω) = μ.expect f - μ.expect g := by
  unfold FinProb.expect
  simp [mul_sub, Finset.sum_sub_distrib]

theorem FinProb.expect_const {Ω : Type*} [Fintype Ω] (μ : FinProb Ω) (c : ℝ) :
    μ.expect (fun _ => c) = c := by
  unfold FinProb.expect
  rw [← Finset.sum_mul, μ.sum_eq_one, one_mul]

theorem FinProb.expect_const_mul {Ω : Type*} [Fintype Ω] (μ : FinProb Ω) (c : ℝ) (f : Ω → ℝ) :
    μ.expect (fun ω => c * f ω) = c * μ.expect f := by
  unfold FinProb.expect
  rw [Finset.mul_sum]
  refine Finset.sum_congr rfl fun ω _ => by ring

theorem FinProb.expect_sum {Ω ι : Type*} [Fintype Ω] (μ : FinProb Ω) (S : Finset ι)
    (f : ι → Ω → ℝ) :
    μ.expect (fun ω => ∑ i ∈ S, f i ω) = ∑ i ∈ S, μ.expect (f i) := by
  unfold FinProb.expect
  simp_rw [Finset.mul_sum]
  exact Finset.sum_comm

theorem FinProb.expect_mono {Ω : Type*} [Fintype Ω] (μ : FinProb Ω) (f g : Ω → ℝ)
    (h : ∀ ω, f ω ≤ g ω) : μ.expect f ≤ μ.expect g :=
  Finset.sum_le_sum fun ω _ => mul_le_mul_of_nonneg_left (h ω) (μ.nonneg ω)

theorem FinProb.expect_inner_eq_zero_of_expectVec_eq_zero
    {Ω E : Type*} [Fintype Ω] [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μ : FinProb Ω) (a : E) (f : Ω → E) (hf : μ.expectVec f = 0) :
    μ.expect (fun ω => @inner ℝ E _ a (f ω)) = 0 := by
  unfold FinProb.expect
  have h : @inner ℝ E _ a (μ.expectVec f) = 0 := by rw [hf, inner_zero_right]
  unfold FinProb.expectVec at h
  rw [inner_sum] at h
  refine Eq.trans ?_ h
  refine Finset.sum_congr rfl fun ω _ => ?_
  rw [inner_smul_right]

theorem FinProb.markov {Ω : Type*} [Fintype Ω] (μ : FinProb Ω) (f : Ω → ℝ)
    {t : ℝ} (ht : 0 < t) (hf : ∀ ω, 0 ≤ f ω) [DecidablePred (fun ω => t ≤ f ω)] :
    μ.prob (fun ω => t ≤ f ω) ≤ μ.expect f / t := by
  rw [le_div_iff₀ ht]
  unfold FinProb.prob FinProb.expect
  rw [Finset.sum_mul]
  calc ∑ ω ∈ Finset.univ.filter (fun ω => t ≤ f ω), μ.p ω * t
      ≤ ∑ ω ∈ Finset.univ.filter (fun ω => t ≤ f ω), μ.p ω * f ω := by
        refine Finset.sum_le_sum fun ω hω => ?_
        exact mul_le_mul_of_nonneg_left (Finset.mem_filter.mp hω).2 (μ.nonneg ω)
    _ ≤ ∑ ω : Ω, μ.p ω * f ω := by
        exact Finset.sum_le_univ_sum_of_nonneg fun ω => mul_nonneg (μ.nonneg ω) (hf ω)

/-- Expected noise-to-signal ratio decay under zero pairwise covariance (Thm 1(1)). -/
theorem expected_nsr_le {Ω ι E : Type*} [Fintype Ω] [DecidableEq ι]
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μ : FinProb Ω) (S : Finset ι) (w : ι → ℝ) (v : ι → E) (η : ι → Ω → E)
    (ν : ℝ)
    (h_uncorr : ∀ i ∈ S, ∀ j ∈ S, i ≠ j →
      μ.expect (fun ω => @inner ℝ E _ (η i ω) (η j ω)) = 0)
    (h_rms : ∀ i ∈ S, μ.expect (fun ω => ‖η i ω‖ ^ 2) ≤ ν ^ 2 * ‖v i‖ ^ 2)
    (hy : weightedSum S w v ≠ 0) :
    μ.expect (fun ω => ‖∑ i ∈ S, w i • η i ω‖ ^ 2) / ‖weightedSum S w v‖ ^ 2
      ≤ ν ^ 2 / coherence S w v := by
  have hEpos : 0 < weightedEnergy S w v := weightedEnergy_pos_of_weightedSum_ne_zero S w v hy
  have hypos : 0 < ‖weightedSum S w v‖ ^ 2 := sq_pos_of_pos (norm_pos_iff.mpr hy)
  have hnum : μ.expect (fun ω => ‖∑ i ∈ S, w i • η i ω‖ ^ 2) ≤ ν ^ 2 * weightedEnergy S w v := by
    have hexp : μ.expect (fun ω => ‖∑ i ∈ S, w i • η i ω‖ ^ 2)
        = ∑ i ∈ S, ∑ j ∈ S, μ.expect (fun ω => @inner ℝ E _ (w i • η i ω) (w j • η j ω)) := by
      simp_rw [norm_sq_sum_eq_sum_inner]
      rw [μ.expect_sum]
      refine Finset.sum_congr rfl fun i _ => μ.expect_sum _ _
    rw [hexp]
    have hdiag : ∑ i ∈ S, ∑ j ∈ S, μ.expect (fun ω => @inner ℝ E _ (w i • η i ω) (w j • η j ω))
        = ∑ i ∈ S, (w i) ^ 2 * μ.expect (fun ω => ‖η i ω‖ ^ 2) := by
      refine Finset.sum_congr rfl fun i hi => ?_
      rw [Finset.sum_eq_single i]
      · simp_rw [inner_smul_left, inner_smul_right, real_inner_self_eq_norm_sq]
        rw [← μ.expect_const_mul ((w i) ^ 2)]
        refine congrArg (μ.expect) ?_
        funext ω
        simp [pow_two, mul_assoc]
      · intro j hj hji
        simp_rw [inner_smul_left, inner_smul_right]
        have : (fun ω => w i * (w j * @inner ℝ E _ (η i ω) (η j ω)))
            = (fun ω => (w i * w j) * @inner ℝ E _ (η i ω) (η j ω)) := by
          funext ω; ring
        rw [show (fun ω => (starRingEnd ℝ) (w i) * (w j * @inner ℝ E _ (η i ω) (η j ω)))
            = (fun ω => (w i * w j) * @inner ℝ E _ (η i ω) (η j ω)) by funext ω; simp; ring]
        rw [μ.expect_const_mul, h_uncorr i hi j hj (Ne.symm hji), mul_zero]
      · intro hi'; exact absurd hi hi'
    rw [hdiag, weightedEnergy, Finset.mul_sum]
    refine Finset.sum_le_sum fun i hi => ?_
    have := mul_le_mul_of_nonneg_left (h_rms i hi) (sq_nonneg (w i))
    linarith
  unfold coherence
  calc μ.expect (fun ω => ‖∑ i ∈ S, w i • η i ω‖ ^ 2) / ‖weightedSum S w v‖ ^ 2
      ≤ (ν ^ 2 * weightedEnergy S w v) / ‖weightedSum S w v‖ ^ 2 :=
        div_le_div_of_nonneg_right hnum (le_of_lt hypos)
    _ = ν ^ 2 / (‖weightedSum S w v‖ ^ 2 / weightedEnergy S w v) := by
        field_simp [ne_of_gt hypos, ne_of_gt hEpos]

/-- Chebyshev polynomial tail bound under zero pairwise covariance (Thm 1(2a)). -/
theorem chebyshev_nsr_tail {Ω ι E : Type*} [Fintype Ω] [DecidableEq ι]
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μ : FinProb Ω) (S : Finset ι) (w : ι → ℝ) (v : ι → E) (η : ι → Ω → E)
    (ν ε : ℝ) (hε : 0 < ε)
    (h_uncorr : ∀ i ∈ S, ∀ j ∈ S, i ≠ j →
      μ.expect (fun ω => @inner ℝ E _ (η i ω) (η j ω)) = 0)
    (h_rms : ∀ i ∈ S, μ.expect (fun ω => ‖η i ω‖ ^ 2) ≤ ν ^ 2 * ‖v i‖ ^ 2)
    (hy : weightedSum S w v ≠ 0)
    [DecidablePred (fun ω => ε ≤ ‖∑ i ∈ S, w i • η i ω‖ / ‖weightedSum S w v‖)] :
    μ.prob (fun ω => ε ≤ ‖∑ i ∈ S, w i • η i ω‖ / ‖weightedSum S w v‖)
      ≤ ν ^ 2 / (ε ^ 2 * coherence S w v) := by
  have hypos : 0 < ‖weightedSum S w v‖ := norm_pos_iff.mpr hy
  have hsub : ∀ ω, (ε ≤ ‖∑ i ∈ S, w i • η i ω‖ / ‖weightedSum S w v‖) ↔
      ((ε * ‖weightedSum S w v‖) ^ 2 ≤ ‖∑ i ∈ S, w i • η i ω‖ ^ 2) := by
    intro ω
    rw [le_div_iff₀ hypos]
    constructor
    · intro h; exact pow_le_pow_left₀ (mul_nonneg (le_of_lt hε) (le_of_lt hypos)) h 2
    · intro h
      have h1 : 0 ≤ ε * ‖weightedSum S w v‖ := mul_nonneg (le_of_lt hε) (le_of_lt hypos)
      nlinarith [norm_nonneg (∑ i ∈ S, w i • η i ω)]
  have hprob_eq : μ.prob (fun ω => ε ≤ ‖∑ i ∈ S, w i • η i ω‖ / ‖weightedSum S w v‖)
      = μ.prob (fun ω => (ε * ‖weightedSum S w v‖) ^ 2 ≤ ‖∑ i ∈ S, w i • η i ω‖ ^ 2) := by
    unfold FinProb.prob
    congr 1
    ext ω
    simp [hsub ω]
  rw [hprob_eq]
  have hm := μ.markov (fun ω => ‖∑ i ∈ S, w i • η i ω‖ ^ 2)
    (sq_pos_of_pos (mul_pos hε hypos)) (fun _ => sq_nonneg _)
  have hnsr := expected_nsr_le μ S w v η ν h_uncorr h_rms hy
  calc μ.prob (fun ω => (ε * ‖weightedSum S w v‖) ^ 2 ≤ ‖∑ i ∈ S, w i • η i ω‖ ^ 2)
      ≤ μ.expect (fun ω => ‖∑ i ∈ S, w i • η i ω‖ ^ 2) / (ε * ‖weightedSum S w v‖) ^ 2 := hm
    _ = (μ.expect (fun ω => ‖∑ i ∈ S, w i • η i ω‖ ^ 2) / ‖weightedSum S w v‖ ^ 2) / ε ^ 2 := by
        rw [mul_pow]; ring
    _ ≤ (ν ^ 2 / coherence S w v) / ε ^ 2 :=
        div_le_div_of_nonneg_right hnsr (sq_nonneg ε)
    _ = ν ^ 2 / (ε ^ 2 * coherence S w v) := by
        rw [div_div, mul_comm]

/-! #### Negative control: uncorrelatedness alone fails exponential tails (Thm 1(2b)) -/

/-- Balanced subsets of `Fin (2 * m)` of cardinality `m`. -/
abbrev Bal (m : ℕ) := { s : Finset (Fin (2 * m)) // s.card = m }

/-- Sample space: `inl true` (all `+1`), `inl false` (all `-1`), or a balanced `±1` vector. -/
abbrev UncorrSpace (m : ℕ) := Bool ⊕ Bal m

@[reducible]
def balNonempty (m : ℕ) : Nonempty (Bal m) :=
  ⟨⟨Finset.univ.filter (fun i : Fin (2 * m) => i.1 < m), by
    have : (Finset.univ.filter (fun i : Fin (2 * m) => i.1 < m)).card =
        (Finset.range m).card := by
      refine Finset.card_bij (fun i _ => i.1) ?_ ?_ ?_
      · intro i hi; exact Finset.mem_range.mpr (Finset.mem_filter.mp hi).2
      · intro i₁ _ i₂ _ h; exact Fin.ext h
      · intro k hk
        have hkm : k < m := Finset.mem_range.mp hk
        exact ⟨⟨k, by omega⟩, Finset.mem_filter.mpr ⟨Finset.mem_univ _, hkm⟩, rfl⟩
    simpa using this⟩⟩

theorem bal_card_pos (m : ℕ) : 0 < Fintype.card (Bal m) :=
  Fintype.card_pos_iff.mpr (balNonempty m)

def balSign {m : ℕ} (s : Bal m) (i : Fin (2 * m)) : ℝ :=
  if i ∈ s.1 then 1 else -1

def uncorrRV {m : ℕ} (i : Fin (2 * m)) : UncorrSpace m → ℝ
  | Sum.inl true => 1
  | Sum.inl false => -1
  | Sum.inr s => balSign s i

noncomputable def uncorrProb (m : ℕ) (hm : 1 ≤ m) : FinProb (UncorrSpace m) where
  p
    | Sum.inl _ => 1 / (2 * (2 * m : ℝ))
    | Sum.inr _ => (1 - 1 / (2 * m : ℝ)) / (Fintype.card (Bal m) : ℝ)
  nonneg ω := by
    cases ω with
    | inl b => positivity
    | inr s =>
        have hn : (1 : ℝ) ≤ 2 * (m : ℝ) := by exact_mod_cast (by omega : 1 ≤ 2 * m)
        have hnum : 0 ≤ 1 - 1 / (2 * (m : ℝ)) := by
          have : 1 / (2 * (m : ℝ)) ≤ 1 := by
            rw [div_le_one (by linarith)]
            exact hn
          linarith
        exact div_nonneg hnum (Nat.cast_nonneg _)
  sum_eq_one := by
    rw [Fintype.sum_sum_type]
    have hcard_ne : (Fintype.card (Bal m) : ℝ) ≠ 0 :=
      Nat.cast_ne_zero.mpr (bal_card_pos m).ne'
    have hn_ne : (2 * (m : ℝ)) ≠ 0 := by
      have : (2 : ℝ) ≤ 2 * (m : ℝ) := by exact_mod_cast (by omega : 2 ≤ 2 * m)
      linarith
    simp only [Finset.sum_const, Finset.card_univ, nsmul_eq_mul, Fintype.card_bool]
    field_simp [hcard_ne, hn_ne]
    ring

private def balCompl {m : ℕ} (s : Bal m) : Bal m :=
  ⟨s.1ᶜ, by
    have h := Finset.card_compl s.1
    rw [s.2, Fintype.card_fin] at h
    omega⟩

private theorem balCompl_invol {m : ℕ} (s : Bal m) : balCompl (balCompl s) = s := by
  ext x
  simp [balCompl]

private theorem sum_balSign_eq_zero (m : ℕ) (i : Fin (2 * m)) :
    ∑ s : Bal m, balSign s i = 0 := by
  let e : Bal m ≃ Bal m := ⟨balCompl, balCompl, balCompl_invol, balCompl_invol⟩
  have h1 : ∑ s : Bal m, balSign (e s) i = ∑ s : Bal m, balSign s i :=
    Equiv.sum_comp e (fun s => balSign s i)
  have h2 : ∀ s : Bal m, balSign (e s) i = -balSign s i := by
    intro s
    simp [e, balCompl, balSign]
    by_cases hi : i ∈ s.1 <;> simp [hi]
  have h3 : -∑ s : Bal m, balSign s i = ∑ s : Bal m, balSign s i := by
    simpa [h2, Finset.sum_neg_distrib] using h1
  linarith

private def balPerm {m : ℕ} (σ : Equiv.Perm (Fin (2 * m))) (s : Bal m) : Bal m :=
  ⟨s.1.map σ.toEmbedding, by simp [s.2]⟩

private def balPerm_equiv {m : ℕ} (σ : Equiv.Perm (Fin (2 * m))) : Bal m ≃ Bal m where
  toFun := balPerm σ
  invFun := balPerm σ.symm
  left_inv s := by
    ext x
    simp [balPerm]
  right_inv s := by
    ext x
    simp [balPerm]

private theorem balSign_balPerm {m : ℕ} (σ : Equiv.Perm (Fin (2 * m))) (s : Bal m)
    (i : Fin (2 * m)) : balSign (balPerm σ s) (σ i) = balSign s i := by
  simp [balSign, balPerm]

private theorem sum_balSign_mul_const (m : ℕ) (i j i' j' : Fin (2 * m))
    (hij : i ≠ j) (hij' : i' ≠ j') :
    ∑ s : Bal m, balSign s i * balSign s j = ∑ s : Bal m, balSign s i' * balSign s j' := by
  have hswap : ∃ σ : Equiv.Perm (Fin (2 * m)), σ i = i' ∧ σ j = j' := by
    by_cases h1 : i = i'
    · refine ⟨Equiv.swap j j', ?_, Equiv.swap_apply_left j j'⟩
      rw [h1]
      exact Equiv.swap_apply_of_ne_of_ne (h1 ▸ hij) hij'
    · let τ₁ := Equiv.swap i i'
      have hτ₁i : τ₁ i = i' := Equiv.swap_apply_left i i'
      have hτ₁j_ne : τ₁ j ≠ i' := by
        intro h
        have : j = i := τ₁.injective (by rw [h, hτ₁i])
        exact hij this.symm
      let τ₂ := Equiv.swap (τ₁ j) j'
      refine ⟨τ₂ * τ₁, ?_, ?_⟩
      · simp [Equiv.Perm.mul_apply, hτ₁i, τ₂]
        exact Equiv.swap_apply_of_ne_of_ne (Ne.symm hτ₁j_ne) hij'
      · simp [Equiv.Perm.mul_apply, τ₂]
  rcases hswap with ⟨σ, hσi, hσj⟩
  calc ∑ s : Bal m, balSign s i * balSign s j
      = ∑ s : Bal m, balSign (balPerm σ s) i' * balSign (balPerm σ s) j' := by
        refine Finset.sum_congr rfl fun s _ => ?_
        rw [← hσi, ← hσj, balSign_balPerm, balSign_balPerm]
    _ = ∑ s : Bal m, balSign s i' * balSign s j' :=
        Equiv.sum_comp (balPerm_equiv σ) (fun s => balSign s i' * balSign s j')

private theorem sum_balSign_eq_zero_row {m : ℕ} (s : Bal m) :
    ∑ i : Fin (2 * m), balSign s i = 0 := by
  have hsplit : ∑ i : Fin (2 * m), balSign s i =
      ∑ i ∈ s.1, (1 : ℝ) + ∑ i ∈ s.1ᶜ, (-1 : ℝ) := by
    have hdisj : Disjoint s.1 s.1ᶜ := disjoint_compl_right
    calc ∑ i : Fin (2 * m), balSign s i
        = ∑ i ∈ s.1 ∪ s.1ᶜ, balSign s i := by rw [Finset.union_compl]
      _ = ∑ i ∈ s.1, balSign s i + ∑ i ∈ s.1ᶜ, balSign s i := Finset.sum_union hdisj
      _ = ∑ i ∈ s.1, (1 : ℝ) + ∑ i ∈ s.1ᶜ, (-1 : ℝ) := by
          congr 1
          · refine Finset.sum_congr rfl fun i hi => by simp [balSign, hi]
          · refine Finset.sum_congr rfl fun i hi => by
              simp [balSign, Finset.mem_compl.mp hi]
  rw [hsplit]
  simp [Finset.sum_const, nsmul_eq_mul, s.2, Finset.card_compl, Fintype.card_fin]
  have : 2 * m - m = m := by omega
  rw [this]
  ring

private theorem sum_balSign_mul_eq (m : ℕ) (hm : 1 ≤ m) (i j : Fin (2 * m)) (hij : i ≠ j) :
    ∑ s : Bal m, balSign s i * balSign s j
      = -(Fintype.card (Bal m) : ℝ) / (2 * (m : ℝ) - 1) := by
  set C := ∑ s : Bal m, balSign s i * balSign s j
  have htot : ∑ s : Bal m, (∑ a : Fin (2 * m), balSign s a) ^ 2 = 0 := by
    simp [sum_balSign_eq_zero_row]
  have hexp : ∀ s : Bal m, (∑ a : Fin (2 * m), balSign s a) ^ 2 =
      (2 * (m : ℝ)) + ∑ a : Fin (2 * m), ∑ b ∈ Finset.univ.erase a, balSign s a * balSign s b := by
    intro s
    rw [pow_two, Finset.sum_mul]
    simp_rw [Finset.mul_sum]
    have h1 : ∀ a : Fin (2 * m),
        ∑ b : Fin (2 * m), balSign s a * balSign s b =
        1 + ∑ b ∈ Finset.univ.erase a, balSign s a * balSign s b := by
      intro a
      rw [← Finset.add_sum_erase _ _ (Finset.mem_univ a)]
      have hsq : balSign s a * balSign s a = 1 := by
        unfold balSign; by_cases ha : a ∈ s.1 <;> simp [ha]
      rw [hsq]
    simp_rw [h1, Finset.sum_add_distrib]
    simp [Finset.sum_const, Fintype.card_fin, nsmul_eq_mul]
  simp_rw [hexp] at htot
  rw [Finset.sum_add_distrib, Finset.sum_comm] at htot
  have hoff : ∑ a : Fin (2 * m), ∑ s : Bal m,
        ∑ b ∈ Finset.univ.erase a, balSign s a * balSign s b
      = (2 * (m : ℝ)) * (2 * (m : ℝ) - 1) * C := by
    have ha : ∀ a : Fin (2 * m),
        ∑ s : Bal m, ∑ b ∈ Finset.univ.erase a, balSign s a * balSign s b
          = (2 * (m : ℝ) - 1) * C := by
      intro a
      rw [Finset.sum_comm]
      have hb : ∀ b ∈ Finset.univ.erase a,
          ∑ s : Bal m, balSign s a * balSign s b = C := fun b hb =>
        sum_balSign_mul_const m a b i j (Ne.symm (Finset.mem_erase.mp hb).1) hij
      rw [Finset.sum_congr rfl hb, Finset.sum_const, Finset.card_erase_of_mem (Finset.mem_univ a),
        Finset.card_univ, Fintype.card_fin, nsmul_eq_mul]
      have : ((2 * m - 1 : ℕ) : ℝ) = 2 * (m : ℝ) - 1 := by
        rw [Nat.cast_sub (by omega : 1 ≤ 2 * m)]; push_cast; ring
      rw [this]
    simp_rw [ha, Finset.sum_const, Finset.card_univ, Fintype.card_fin, nsmul_eq_mul]
    push_cast; ring
  rw [hoff, Finset.sum_const, Finset.card_univ, nsmul_eq_mul] at htot
  have hn_pos : (0 : ℝ) < 2 * (m : ℝ) := by exact_mod_cast (by omega : 0 < 2 * m)
  have hnm1_pos : (0 : ℝ) < 2 * (m : ℝ) - 1 := by
    have : (2 : ℝ) ≤ 2 * (m : ℝ) := by exact_mod_cast (by omega : 2 ≤ 2 * m)
    linarith
  have hlin : (2 * (m : ℝ) - 1) * C = -(Fintype.card (Bal m) : ℝ) := by
    nlinarith
  rw [eq_div_iff (ne_of_gt hnm1_pos)]
  linarith

theorem uncorrProb_expect_eq_zero (m : ℕ) (hm : 1 ≤ m) (i : Fin (2 * m)) :
    (uncorrProb m hm).expect (uncorrRV i) = 0 := by
  unfold FinProb.expect
  rw [Fintype.sum_sum_type]
  simp only [uncorrProb, uncorrRV, Fintype.sum_bool, ← Finset.mul_sum, sum_balSign_eq_zero]
  ring

theorem uncorrProb_cov_eq_zero (m : ℕ) (hm : 1 ≤ m) (i j : Fin (2 * m)) (hij : i ≠ j) :
    (uncorrProb m hm).expect (fun ω => uncorrRV i ω * uncorrRV j ω) = 0 := by
  unfold FinProb.expect
  rw [Fintype.sum_sum_type]
  simp only [uncorrProb, uncorrRV, Fintype.sum_bool, ← Finset.mul_sum]
  rw [sum_balSign_mul_eq m hm i j hij]
  have hcard_ne : (Fintype.card (Bal m) : ℝ) ≠ 0 :=
    Nat.cast_ne_zero.mpr (bal_card_pos m).ne'
  have hnm1_ne : (2 * (m : ℝ) - 1) ≠ 0 := by
    have : (2 : ℝ) ≤ 2 * (m : ℝ) := by exact_mod_cast (by omega : 2 ≤ 2 * m)
    linarith
  have hn_ne : (2 * (m : ℝ)) ≠ 0 := by
    have : (2 : ℝ) ≤ 2 * (m : ℝ) := by exact_mod_cast (by omega : 2 ≤ 2 * m)
    linarith
  field_simp [hcard_ne, hnm1_ne, hn_ne]
  ring

theorem uncorrRV_abs_eq_one {m : ℕ} (i : Fin (2 * m)) (ω : UncorrSpace m) :
    |uncorrRV i ω| = 1 := by
  cases ω with
  | inl b => cases b <;> simp [uncorrRV]
  | inr s => unfold uncorrRV balSign; by_cases hi : i ∈ s.1 <;> simp [hi]

/-- **Negative control (Thm 1(2b)):** Zero mean, zero pairwise covariance, and
unit bounded norm do *not* imply Hilbert-space Hoeffding exponential tails.
At `n = 64` (`m = 32`), `ε = 1`, `β = 1`, `γ(S) = 64`, the tail probability is
at least `1/64`, strictly exceeding `2 * exp(-8)`. -/
theorem uncorrelated_fails_hoeffding :
    ∃ (μ : FinProb (UncorrSpace 32)) (η : Fin 64 → UncorrSpace 32 → ℝ),
      (∀ i, μ.expect (η i) = 0) ∧
      (∀ i j, i ≠ j → μ.expect (fun ω => η i ω * η j ω) = 0) ∧
      (∀ i ω, |η i ω| = 1) ∧
      coherence (Finset.univ : Finset (Fin 64)) (fun _ => (1 : ℝ)) (fun _ => (1 : ℝ)) = 64 ∧
      (1 / 64 : ℝ) ≤
        μ.prob (fun ω => 1 ≤ |∑ i : Fin 64, (1 : ℝ) * η i ω| / |∑ _i : Fin 64, (1 : ℝ) * 1|) ∧
      2 * Real.exp (-(1 ^ 2 * 64) / (8 * 1 ^ 2)) < (1 / 64 : ℝ) := by
  let μ := uncorrProb 32 (by norm_num)
  let η : Fin 64 → UncorrSpace 32 → ℝ := fun i => uncorrRV (m := 32) i
  refine ⟨μ, η, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · exact uncorrProb_expect_eq_zero 32 (by norm_num)
  · exact uncorrProb_cov_eq_zero 32 (by norm_num)
  · exact fun i ω => uncorrRV_abs_eq_one i ω
  · rw [coherence_aligned_equal _ _ _ (1 : ℝ) Finset.univ_nonempty one_ne_zero (by intro i _; simp)]
    norm_num
  · unfold FinProb.prob
    have hmem_t : Sum.inl true ∈ Finset.univ.filter
        (fun ω : UncorrSpace 32 =>
          1 ≤ |∑ i : Fin 64, (1 : ℝ) * η i ω| / |∑ _i : Fin 64, (1 : ℝ) * 1|) := by
      simp [η, uncorrRV]
    have hmem_f : Sum.inl false ∈ Finset.univ.filter
        (fun ω : UncorrSpace 32 =>
          1 ≤ |∑ i : Fin 64, (1 : ℝ) * η i ω| / |∑ _i : Fin 64, (1 : ℝ) * 1|) := by
      simp [η, uncorrRV]
    have hpair : ({Sum.inl true, Sum.inl false} : Finset (UncorrSpace 32)) ⊆
        Finset.univ.filter (fun ω : UncorrSpace 32 =>
          1 ≤ |∑ i : Fin 64, (1 : ℝ) * η i ω| / |∑ _i : Fin 64, (1 : ℝ) * 1|) := by
      intro x hx
      simp only [Finset.mem_insert, Finset.mem_singleton] at hx
      rcases hx with rfl | rfl <;> assumption
    calc (1 / 64 : ℝ)
        = μ.p (Sum.inl true) + μ.p (Sum.inl false) := by
          simp [μ, uncorrProb]; norm_num
      _ = ∑ ω ∈ ({Sum.inl true, Sum.inl false} : Finset (UncorrSpace 32)), μ.p ω := by
          rw [Finset.sum_pair (by simp)]
      _ ≤ ∑ ω ∈ Finset.univ.filter (fun ω : UncorrSpace 32 =>
            1 ≤ |∑ i : Fin 64, (1 : ℝ) * η i ω| / |∑ _i : Fin 64, (1 : ℝ) * 1|), μ.p ω :=
          Finset.sum_le_sum_of_subset_of_nonneg hpair (fun ω _ _ => μ.nonneg ω)
  · have h1 : (2 : ℝ) < Real.exp 1 := by linarith [Real.add_one_lt_exp (by norm_num : (1 : ℝ) ≠ 0)]
    have h2 : (256 : ℝ) < Real.exp 8 := by
      have : (2 : ℝ) ^ 8 < (Real.exp 1) ^ 8 := pow_lt_pow_left₀ h1 (by norm_num) (by norm_num)
      rw [← Real.exp_nat_mul] at this
      norm_num at this
      exact this
    have h3 : -(1 ^ 2 * 64 : ℝ) / (8 * 1 ^ 2) = -8 := by norm_num
    rw [h3, Real.exp_neg]
    rw [show (2 : ℝ) * (Real.exp 8)⁻¹ = 2 / Real.exp 8 by ring]
    rw [div_lt_div_iff₀ (Real.exp_pos 8) (by norm_num : (0 : ℝ) < 64)]
    linarith

end FinProb

/-! ### 3. Pinelis Hilbert-Space Hoeffding (Thm 1(2c)) & Minimum Bit-Width Law (Thm 1(3)) -/

section Pinelis

private theorem sinh_le_mul_cosh {z : ℝ} (hz : 0 ≤ z) :
    Real.sinh z ≤ z * Real.cosh z := by
  let f : ℝ → ℝ := fun x => x * Real.cosh x - Real.sinh x
  have hderiv : ∀ x : ℝ, HasDerivAt f (x * Real.sinh x) x := by
    intro x
    have h1 := (hasDerivAt_id x).mul (Real.hasDerivAt_cosh x)
    have h2 := Real.hasDerivAt_sinh x
    have h3 := h1.sub h2
    have heq : 1 * Real.cosh x + x * Real.sinh x - Real.cosh x = x * Real.sinh x := by ring
    exact heq ▸ h3
  have hmono : MonotoneOn f (Set.Ici 0) :=
    monotoneOn_of_deriv_nonneg (convex_Ici 0)
      (fun x _ => (hderiv x).continuousAt.continuousWithinAt)
      (fun x _ => (hderiv x).differentiableAt.differentiableWithinAt)
      (fun x hx => by
        rw [(hderiv x).deriv]
        have hx0 : 0 ≤ x := interior_subset hx
        exact mul_nonneg hx0 (Real.sinh_nonneg_iff.mpr hx0))
  have h0 : f 0 ≤ f z := hmono Set.self_mem_Ici hz hz
  simp [f] at h0
  linarith

private theorem cosh_le_exp_half_sq (u : ℝ) :
    Real.cosh u ≤ Real.exp (u ^ 2 / 2) := by
  suffices h : ∀ x : ℝ, 0 ≤ x → Real.cosh x ≤ Real.exp (x ^ 2 / 2) by
    rcases le_total 0 u with hu | hu
    · exact h u hu
    · have := h (-u) (by linarith)
      simpa [Real.cosh_neg] using this
  intro x hx
  let f : ℝ → ℝ := fun t => Real.exp (-(t ^ 2 / 2)) * Real.cosh t
  have hderiv : ∀ t : ℝ, HasDerivAt f
      (Real.exp (-(t ^ 2 / 2)) * (Real.sinh t - t * Real.cosh t)) t := by
    intro t
    have h1 : HasDerivAt (fun s => -(s ^ 2 / 2)) (-t) t := by
      have hsq : HasDerivAt (fun s : ℝ => s ^ 2) (2 * t) t := by
        simpa using hasDerivAt_pow 2 t
      have hdiv : HasDerivAt (fun s : ℝ => s ^ 2 / 2) t t := by
        have := hsq.div_const 2
        simpa using this
      exact hdiv.neg
    have h2 := h1.exp.mul (Real.hasDerivAt_cosh t)
    have heq : Real.exp (-(t ^ 2 / 2)) * -t * Real.cosh t + Real.exp (-(t ^ 2 / 2)) * Real.sinh t =
        Real.exp (-(t ^ 2 / 2)) * (Real.sinh t - t * Real.cosh t) := by ring
    exact heq ▸ h2
  have hanti : AntitoneOn f (Set.Ici 0) :=
    antitoneOn_of_deriv_nonpos (convex_Ici 0)
      (fun t _ => (hderiv t).continuousAt.continuousWithinAt)
      (fun t _ => (hderiv t).differentiableAt.differentiableWithinAt)
      (fun t ht => by
        rw [(hderiv t).deriv]
        exact mul_nonpos_of_nonneg_of_nonpos (le_of_lt (Real.exp_pos _))
          (sub_nonpos.mpr (sinh_le_mul_cosh (interior_subset ht))))
  have hle : f x ≤ f 0 := hanti Set.self_mem_Ici hx hx
  simp only [f, ne_eq, OfNat.ofNat_ne_zero, not_false_eq_true, zero_pow, zero_div, neg_zero,
    Real.exp_zero, Real.cosh_zero, mul_one] at hle
  have hmul := mul_le_mul_of_nonneg_left hle (le_of_lt (Real.exp_pos (x ^ 2 / 2)))
  rwa [← mul_assoc, ← Real.exp_add, add_neg_cancel, Real.exp_zero, one_mul, mul_one] at hmul

private theorem ode_cosh_comparison {g g' g'' : ℝ → ℝ} {γ : ℝ} (hγ : 0 < γ)
    (hg : ∀ t ∈ Set.Icc (0 : ℝ) 1, HasDerivAt g (g' t) t)
    (hg' : ∀ t ∈ Set.Icc (0 : ℝ) 1, HasDerivAt g' (g'' t) t)
    (hineq : ∀ t ∈ Set.Icc (0 : ℝ) 1, g'' t ≤ γ ^ 2 * g t) :
    g 1 ≤ g 0 * Real.cosh γ + (Real.sinh γ / γ) * g' 0 := by
  let Φ : ℝ → ℝ := fun t =>
    g t * Real.cosh (γ * (1 - t)) + g' t * (Real.sinh (γ * (1 - t)) / γ)
  have hΦ : ∀ t ∈ Set.Icc (0 : ℝ) 1,
      HasDerivAt Φ ((Real.sinh (γ * (1 - t)) / γ) * (g'' t - γ ^ 2 * g t)) t := by
    intro t ht
    have hlin : HasDerivAt (fun s => γ * (1 - s)) (-γ) t := by
      have := ((hasDerivAt_const t (1 : ℝ)).sub (hasDerivAt_id t)).const_mul γ
      exact by simpa using this
    have hcosh : HasDerivAt (fun s => Real.cosh (γ * (1 - s)))
        (-γ * Real.sinh (γ * (1 - t))) t := by
      have h1 := (Real.hasDerivAt_cosh (γ * (1 - t))).comp t hlin
      have heq : Real.sinh (γ * (1 - t)) * (-γ) = -γ * Real.sinh (γ * (1 - t)) := by ring
      exact heq ▸ h1
    have hsinh : HasDerivAt (fun s => Real.sinh (γ * (1 - s)) / γ)
        (-Real.cosh (γ * (1 - t))) t := by
      have h1 := ((Real.hasDerivAt_sinh (γ * (1 - t))).comp t hlin).div_const γ
      have heq : Real.cosh (γ * (1 - t)) * -γ / γ = -Real.cosh (γ * (1 - t)) := by
        field_simp [ne_of_gt hγ]
      rwa [heq] at h1
    have htot := ((hg t ht).mul hcosh).add ((hg' t ht).mul hsinh)
    have heq : (g' t * Real.cosh (γ * (1 - t)) + g t * (-γ * Real.sinh (γ * (1 - t)))) +
        (g'' t * (Real.sinh (γ * (1 - t)) / γ) + g' t * (-Real.cosh (γ * (1 - t)))) =
        (Real.sinh (γ * (1 - t)) / γ) * (g'' t - γ ^ 2 * g t) := by
      field_simp [ne_of_gt hγ]; ring
    exact heq ▸ htot
  have hanti : AntitoneOn Φ (Set.Icc 0 1) :=
    antitoneOn_of_deriv_nonpos (convex_Icc 0 1)
      (fun t ht => (hΦ t ht).continuousAt.continuousWithinAt)
      (fun t ht => (hΦ t (interior_subset ht)).differentiableAt.differentiableWithinAt)
      (fun t ht => by
        have ht' := interior_subset ht
        rw [(hΦ t ht').deriv]
        have hs : 0 ≤ Real.sinh (γ * (1 - t)) / γ :=
          div_nonneg (Real.sinh_nonneg_iff.mpr (mul_nonneg (le_of_lt hγ) (sub_nonneg.mpr ht'.2)))
            (le_of_lt hγ)
        exact mul_nonpos_of_nonneg_of_nonpos hs (sub_nonpos.mpr (hineq t ht')))
  have h10 := hanti (by norm_num : (0 : ℝ) ∈ Set.Icc 0 1)
    (by norm_num : (1 : ℝ) ∈ Set.Icc 0 1) (by norm_num)
  simp only [Φ, sub_self, mul_zero, Real.cosh_zero, mul_one, Real.sinh_zero, zero_div, add_zero,
    sub_zero] at h10
  linarith

/-- Gradient of `x ↦ cosh(lam * ‖x‖)` (with `0` at `x = 0`). -/
noncomputable def pinelisGrad {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (lam : ℝ) (x : E) : E := by
  classical
  exact if x = 0 then 0 else (lam * Real.sinh (lam * ‖x‖) / ‖x‖) • x

private theorem pinelisGrad_zero {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (lam : ℝ) : pinelisGrad lam (0 : E) = 0 := by
  simp [pinelisGrad]

private theorem pinelisGrad_of_ne_zero {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (lam : ℝ) {x : E} (hx : x ≠ 0) :
    pinelisGrad lam x = (lam * Real.sinh (lam * ‖x‖) / ‖x‖) • x := by
  simp [pinelisGrad, hx]

private theorem pinelis_step_pointwise {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    {lam c : ℝ} (hlam : 0 < lam) (hc : 0 < c) (x d : E) (hd : ‖d‖ ≤ c) :
    Real.cosh (lam * ‖x + d‖) ≤
      Real.cosh (lam * ‖x‖) * Real.cosh (lam * c) +
      (Real.sinh (lam * c) / (lam * c)) * @inner ℝ E _ (pinelisGrad lam x) d := by
  by_cases hd0 : d = 0
  · subst hd0
    simp only [add_zero, inner_zero_right, mul_zero]
    have h1 : 1 ≤ Real.cosh (lam * c) := Real.one_le_cosh _
    nlinarith [Real.cosh_pos (lam * ‖x‖)]
  · by_cases hcol : ∃ a : ℝ, x = a • d
    · rcases hcol with ⟨a, rfl⟩
      let g : ℝ → ℝ := fun t => Real.cosh (lam * (a + t) * ‖d‖)
      let g' : ℝ → ℝ := fun t => lam * ‖d‖ * Real.sinh (lam * (a + t) * ‖d‖)
      let g'' : ℝ → ℝ := fun t => (lam * ‖d‖) ^ 2 * Real.cosh (lam * (a + t) * ‖d‖)
      have harg : ∀ t : ℝ, HasDerivAt (fun s => lam * (a + s) * ‖d‖) (lam * ‖d‖) t := by
        intro t
        have := (((hasDerivAt_const t a).add (hasDerivAt_id t)).const_mul lam).mul_const ‖d‖
        simpa using this
      have hode := ode_cosh_comparison (g := g) (g' := g') (g'' := g'') (γ := lam * c)
        (mul_pos hlam hc)
        (fun t _ => by
          have h1 : HasDerivAt g (Real.sinh (lam * (a + t) * ‖d‖) * (lam * ‖d‖)) t :=
            (Real.hasDerivAt_cosh _).comp t (harg t)
          rwa [show Real.sinh (lam * (a + t) * ‖d‖) * (lam * ‖d‖) = g' t by
            simp only [g']; ring] at h1)
        (fun t _ => by
          have := ((Real.hasDerivAt_sinh _).comp t (harg t)).const_mul (lam * ‖d‖)
          have heq : lam * ‖d‖ * (Real.cosh (lam * (a + t) * ‖d‖) * (lam * ‖d‖)) =
              (lam * ‖d‖) ^ 2 * Real.cosh (lam * (a + t) * ‖d‖) := by ring
          rwa [heq] at this)
        (fun t _ => by
          simp only [g'', g]
          have hsq : (lam * ‖d‖) ^ 2 ≤ (lam * c) ^ 2 :=
            pow_le_pow_left₀ (mul_nonneg (le_of_lt hlam) (norm_nonneg d))
              (mul_le_mul_of_nonneg_left hd (le_of_lt hlam)) 2
          exact mul_le_mul_of_nonneg_right hsq (le_of_lt (Real.cosh_pos _)))
      have hg1 : g 1 = Real.cosh (lam * ‖a • d + d‖) := by
        simp only [g]
        rw [show a • d + d = (a + 1) • d by rw [add_smul, one_smul], norm_smul, Real.norm_eq_abs]
        rw [show lam * (|a + 1| * ‖d‖) = |lam * (a + 1) * ‖d‖| by
          rw [abs_mul, abs_mul, abs_of_pos hlam, abs_of_nonneg (norm_nonneg d)]; ring]
        rw [Real.cosh_abs]
      have hg0 : g 0 = Real.cosh (lam * ‖a • d‖) := by
        simp only [g, add_zero, norm_smul, Real.norm_eq_abs]
        rw [show lam * (|a| * ‖d‖) = |lam * a * ‖d‖| by
          rw [abs_mul, abs_mul, abs_of_pos hlam, abs_of_nonneg (norm_nonneg d)]; ring]
        rw [Real.cosh_abs]
      have hg'0 : g' 0 = @inner ℝ E _ (pinelisGrad lam (a • d)) d := by
        simp only [g', add_zero]
        by_cases ha : a = 0
        · simp [ha, pinelisGrad_zero]
        · have hne : a • d ≠ 0 := smul_ne_zero ha hd0
          rw [pinelisGrad_of_ne_zero lam hne, inner_smul_left, inner_smul_left,
            real_inner_self_eq_norm_sq, norm_smul, Real.norm_eq_abs]
          have hdpos : 0 < ‖d‖ := norm_pos_iff.mpr hd0
          rcases lt_or_gt_of_ne ha with haneg | hapos
          · rw [abs_of_neg haneg]
            have hsn : Real.sinh (lam * (-a * ‖d‖)) = -Real.sinh (lam * a * ‖d‖) := by
              rw [show lam * (-a * ‖d‖) = -(lam * a * ‖d‖) by ring, Real.sinh_neg]
            rw [hsn]; simp; field_simp [ha, ne_of_gt hdpos]
          · rw [abs_of_pos hapos]
            simp; field_simp [ha, ne_of_gt hdpos]
      rwa [hg1, hg0, hg'0] at hode
    · have hne_all : ∀ t : ℝ, x + t • d ≠ 0 := by
        intro t ht
        apply hcol
        exact ⟨-t, by simpa [neg_smul] using eq_neg_of_add_eq_zero_left ht⟩
      let r : ℝ → ℝ := fun t => ‖x‖ ^ 2 + 2 * t * @inner ℝ E _ x d + t ^ 2 * ‖d‖ ^ 2
      have hr_eq : ∀ t : ℝ, r t = ‖x + t • d‖ ^ 2 := by
        intro t
        simp only [r]
        rw [norm_add_sq_real, norm_smul, inner_smul_right, mul_pow, Real.norm_eq_abs, sq_abs]
        ring
      have hr_pos : ∀ t : ℝ, 0 < r t := fun t => by
        rw [hr_eq t]
        exact sq_pos_of_pos (norm_pos_iff.mpr (hne_all t))
      let u : ℝ → ℝ := fun t => Real.sqrt (r t)
      have hu_eq : ∀ t : ℝ, u t = ‖x + t • d‖ := fun t => by
        simp only [u, hr_eq t, Real.sqrt_sq (norm_nonneg _)]
      have hu_pos : ∀ t : ℝ, 0 < u t := fun t => Real.sqrt_pos.mpr (hr_pos t)
      let p : ℝ → ℝ := fun t => @inner ℝ E _ (x + t • d) d
      have hp_eq : ∀ t : ℝ, p t = @inner ℝ E _ x d + t * ‖d‖ ^ 2 := by
        intro t
        simp only [p, inner_add_left, inner_smul_left, real_inner_self_eq_norm_sq]
        simp
      have hr_deriv : ∀ t : ℝ, HasDerivAt r (2 * p t) t := by
        intro t
        rw [hp_eq t]
        have h1 : HasDerivAt (fun s : ℝ => ‖x‖ ^ 2 + 2 * s * @inner ℝ E _ x d)
            (0 + 2 * 1 * @inner ℝ E _ x d) t :=
          (hasDerivAt_const t (‖x‖ ^ 2)).add
            (((hasDerivAt_id t).const_mul 2).mul_const (@inner ℝ E _ x d))
        have h2 : HasDerivAt (fun s : ℝ => s ^ 2 * ‖d‖ ^ 2) (2 * t * ‖d‖ ^ 2) t := by
          have := (hasDerivAt_pow 2 t).mul_const (‖d‖ ^ 2)
          simpa using this
        have h3 : HasDerivAt r (0 + 2 * 1 * @inner ℝ E _ x d + 2 * t * ‖d‖ ^ 2) t :=
          h1.add h2
        rwa [show 0 + 2 * 1 * @inner ℝ E _ x d + 2 * t * ‖d‖ ^ 2 =
            2 * (@inner ℝ E _ x d + t * ‖d‖ ^ 2) by ring] at h3
      have hu_deriv : ∀ t : ℝ, HasDerivAt u (p t / u t) t := by
        intro t
        have h1 := (hr_deriv t).sqrt (ne_of_gt (hr_pos t))
        have heq : 2 * p t / (2 * Real.sqrt (r t)) = p t / u t := by
          simp only [u]; field_simp [ne_of_gt (hu_pos t)]
        rwa [heq] at h1
      have hp_deriv : ∀ t : ℝ, HasDerivAt p (‖d‖ ^ 2) t := by
        intro t
        have h1 : HasDerivAt (fun s : ℝ => @inner ℝ E _ x d + s * ‖d‖ ^ 2) (0 + 1 * ‖d‖ ^ 2) t :=
          (hasDerivAt_const t (@inner ℝ E _ x d)).add
            ((hasDerivAt_id t).mul_const (‖d‖ ^ 2))
        have h2 : HasDerivAt p (‖d‖ ^ 2) t := by
          rw [show p = fun s => @inner ℝ E _ x d + s * ‖d‖ ^ 2 from funext hp_eq]
          simpa using h1
        exact h2
      let g : ℝ → ℝ := fun t => Real.cosh (lam * u t)
      let g' : ℝ → ℝ := fun t => lam * (p t / u t) * Real.sinh (lam * u t)
      let g'' : ℝ → ℝ := fun t =>
        lam ^ 2 * (p t / u t) ^ 2 * Real.cosh (lam * u t) +
        lam * ((‖d‖ ^ 2 - (p t / u t) ^ 2) / u t) * Real.sinh (lam * u t)
      have hg_deriv : ∀ t : ℝ, HasDerivAt g (g' t) t := by
        intro t
        have h1 := (Real.hasDerivAt_cosh (lam * u t)).comp t ((hu_deriv t).const_mul lam)
        have heq : Real.sinh (lam * u t) * (lam * (p t / u t)) = g' t := by
          simp only [g']; ring
        rwa [heq] at h1
      have hg'_deriv : ∀ t : ℝ, HasDerivAt g' (g'' t) t := by
        intro t
        have hq : HasDerivAt (fun s => p s / u s) ((‖d‖ ^ 2 - (p t / u t) ^ 2) / u t) t := by
          have h1 := (hp_deriv t).div (hu_deriv t) (ne_of_gt (hu_pos t))
          have heq : (‖d‖ ^ 2 * u t - p t * (p t / u t)) / (u t) ^ 2 =
              (‖d‖ ^ 2 - (p t / u t) ^ 2) / u t := by
            field_simp [ne_of_gt (hu_pos t)]
          rwa [heq] at h1
        have h1 := (hq.const_mul lam).mul
          ((Real.hasDerivAt_sinh (lam * u t)).comp t ((hu_deriv t).const_mul lam))
        have heq : lam * ((‖d‖ ^ 2 - (p t / u t) ^ 2) / u t) * Real.sinh (lam * u t) +
            lam * (p t / u t) * (Real.cosh (lam * u t) * (lam * (p t / u t))) = g'' t := by
          simp only [g'']; ring
        exact heq ▸ h1
      have hcs : ∀ t : ℝ, (p t / u t) ^ 2 ≤ ‖d‖ ^ 2 := by
        intro t
        have h1 : |p t| ≤ u t * ‖d‖ := by
          rw [hu_eq t]
          exact abs_real_inner_le_norm (x + t • d) d
        have h2 : (p t) ^ 2 ≤ (u t) ^ 2 * ‖d‖ ^ 2 := by
          have := pow_le_pow_left₀ (abs_nonneg _) h1 2
          simpa [sq_abs, mul_pow] using this
        rw [div_pow, div_le_iff₀ (sq_pos_of_pos (hu_pos t))]
        linarith
      have hineq : ∀ t : ℝ, g'' t ≤ (lam * c) ^ 2 * g t := by
        intro t
        simp only [g'', g]
        have hsh : Real.sinh (lam * u t) ≤ lam * u t * Real.cosh (lam * u t) :=
          sinh_le_mul_cosh (mul_nonneg (le_of_lt hlam) (le_of_lt (hu_pos t)))
        have hcoef : 0 ≤ lam * ((‖d‖ ^ 2 - (p t / u t) ^ 2) / u t) :=
          mul_nonneg (le_of_lt hlam)
            (div_nonneg (sub_nonneg.mpr (hcs t)) (le_of_lt (hu_pos t)))
        have hstep1 : lam * ((‖d‖ ^ 2 - (p t / u t) ^ 2) / u t) * Real.sinh (lam * u t)
            ≤ lam ^ 2 * (‖d‖ ^ 2 - (p t / u t) ^ 2) * Real.cosh (lam * u t) := by
          calc lam * ((‖d‖ ^ 2 - (p t / u t) ^ 2) / u t) * Real.sinh (lam * u t)
              ≤ lam * ((‖d‖ ^ 2 - (p t / u t) ^ 2) / u t) * (lam * u t * Real.cosh (lam * u t)) :=
                mul_le_mul_of_nonneg_left hsh hcoef
            _ = lam ^ 2 * (‖d‖ ^ 2 - (p t / u t) ^ 2) * Real.cosh (lam * u t) := by
                field_simp [ne_of_gt (hu_pos t)]
        have hstep2 : lam ^ 2 * ‖d‖ ^ 2 ≤ (lam * c) ^ 2 := by
          rw [mul_pow]
          exact mul_le_mul_of_nonneg_left (pow_le_pow_left₀ (norm_nonneg d) hd 2) (sq_nonneg lam)
        nlinarith [Real.cosh_pos (lam * u t)]
      have hode := ode_cosh_comparison (g := g) (g' := g') (g'' := g'') (γ := lam * c)
        (mul_pos hlam hc) (fun t _ => hg_deriv t) (fun t _ => hg'_deriv t) (fun t _ => hineq t)
      have hg1 : g 1 = Real.cosh (lam * ‖x + d‖) := by
        simp [g, hu_eq 1]
      have hg0 : g 0 = Real.cosh (lam * ‖x‖) := by
        simp [g, hu_eq 0]
      have hg'0 : g' 0 = @inner ℝ E _ (pinelisGrad lam x) d := by
        have hx0 : x ≠ 0 := by simpa using hne_all 0
        rw [pinelisGrad_of_ne_zero lam hx0, inner_smul_left]
        simp only [g', p, zero_smul, add_zero, hu_eq 0, conj_trivial]
        ring
      rwa [hg1, hg0, hg'0] at hode

/-- Martingale-difference orthogonality against arbitrary functions of the prefix sum. -/
def IsMartingaleDiff {Ω E : Type*} [Fintype Ω] [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μ : FinProb Ω) {n : ℕ} (X : Fin n → Ω → E) : Prop :=
  ∀ (k : Fin n) (φ : E → E),
    μ.expect (fun ω => @inner ℝ E _ (φ (∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k.1), X j ω)) (X k ω)) = 0

/-- Product distribution over finite independent coordinate spaces. -/
def FinProb.pi {n : ℕ} {Ωi : Fin n → Type*} [∀ i, Fintype (Ωi i)]
    (μs : ∀ i, FinProb (Ωi i)) : FinProb (∀ i, Ωi i) where
  p ω := ∏ i : Fin n, (μs i).p (ω i)
  nonneg ω := Finset.prod_nonneg fun i _ => (μs i).nonneg (ω i)
  sum_eq_one := by
    rw [← Fintype.prod_sum (fun i x => (μs i).p x)]
    simp [(μs _).sum_eq_one]

/-- Independent zero-mean coordinate random variables form a martingale difference. -/
theorem product_indep_isMartingaleDiff {n : ℕ} {Ωi : Fin n → Type*} [∀ i, Fintype (Ωi i)]
    {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μs : ∀ i, FinProb (Ωi i))
    (Y : ∀ i : Fin n, Ωi i → E)
    (hzero : ∀ i, (μs i).expectVec (Y i) = 0) :
    IsMartingaleDiff (FinProb.pi μs) (fun i ω => Y i (ω i)) := by
  intro k φ
  let pre : (∀ i, Ωi i) → E := fun ω =>
    ∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k.1), Y j (ω j)
  let eqv := Equiv.piSplitAt k Ωi
  unfold FinProb.expect
  rw [← Equiv.sum_comp eqv.symm]
  simp only [FinProb.pi]
  rw [Fintype.sum_prod_type]
  have hfact : ∀ (xk : Ωi k) (rest : ∀ j : {j : Fin n // j ≠ k}, Ωi j.1),
      (∏ i : Fin n, (μs i).p (eqv.symm (xk, rest) i)) *
        @inner ℝ E _ (φ (pre (eqv.symm (xk, rest)))) (Y k (eqv.symm (xk, rest) k)) =
      (∏ j : {j : Fin n // j ≠ k}, (μs j.1).p (rest j)) *
        ((μs k).p xk * @inner ℝ E _ (φ (∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k.1),
          if hjk : j ≠ k then Y j (rest ⟨j, hjk⟩) else 0)) (Y k xk)) := by
    intro xk rest
    have hprod : ∏ i : Fin n, (μs i).p (eqv.symm (xk, rest) i) =
        (μs k).p xk * ∏ j : {j : Fin n // j ≠ k}, (μs j.1).p (rest j) := by
      rw [← Finset.mul_prod_erase Finset.univ _ (Finset.mem_univ k)]
      congr 1
      · simp [eqv, Equiv.piSplitAt_symm_apply]
      · refine Finset.prod_bij (fun i hi => ⟨i, (Finset.mem_erase.mp hi).1⟩) ?_ ?_ ?_ ?_
        · intro _ _; exact Finset.mem_univ _
        · intro i₁ _ i₂ _ h; exact congrArg Subtype.val h
        · intro j _; exact ⟨j.1, Finset.mem_erase.mpr ⟨j.2, Finset.mem_univ _⟩, rfl⟩
        · intro i hi
          have hne : i ≠ k := (Finset.mem_erase.mp hi).1
          simp [eqv, Equiv.piSplitAt_symm_apply, hne]
    have hpre : pre (eqv.symm (xk, rest)) =
        ∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k.1),
          if hjk : j ≠ k then Y j (rest ⟨j, hjk⟩) else 0 := by
      refine Finset.sum_congr rfl fun j hj => ?_
      have hne : j ≠ k := by
        intro h; rw [h] at hj; exact Nat.lt_irrefl _ (Finset.mem_filter.mp hj).2
      simp [eqv, Equiv.piSplitAt_symm_apply, hne]
    have hk_eq : eqv.symm (xk, rest) k = xk := by simp [eqv, Equiv.piSplitAt_symm_apply]
    rw [hprod, hpre, hk_eq]; ring
  have hfact_sum : ∑ xk : Ωi k, ∑ rest : (∀ j : {j : Fin n // j ≠ k}, Ωi j.1),
      (∏ i : Fin n, (μs i).p (eqv.symm (xk, rest) i)) *
        @inner ℝ E _ (φ (pre (eqv.symm (xk, rest)))) (Y k (eqv.symm (xk, rest) k)) =
      ∑ xk : Ωi k, ∑ rest : (∀ j : {j : Fin n // j ≠ k}, Ωi j.1),
        (∏ j : {j : Fin n // j ≠ k}, (μs j.1).p (rest j)) *
          ((μs k).p xk * @inner ℝ E _ (φ (∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k.1),
            if hjk : j ≠ k then Y j (rest ⟨j, hjk⟩) else 0)) (Y k xk)) :=
    Finset.sum_congr rfl fun xk _ => Finset.sum_congr rfl fun rest _ => hfact xk rest
  rw [hfact_sum, Finset.sum_comm]
  refine Finset.sum_eq_zero fun rest _ => ?_
  rw [← Finset.mul_sum]
  have hinner : ∑ xk : Ωi k, (μs k).p xk *
      @inner ℝ E _ (φ (∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k.1),
        if hjk : j ≠ k then Y j (rest ⟨j, hjk⟩) else 0)) (Y k xk) = 0 :=
    (μs k).expect_inner_eq_zero_of_expectVec_eq_zero _ (Y k) (hzero k)
  rw [hinner, mul_zero]

private theorem pinelis_prefix_mgf_le {Ω E : Type*} [Fintype Ω]
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μ : FinProb Ω) {n : ℕ} (X : Fin n → Ω → E) (c : Fin n → ℝ)
    (hmd : IsMartingaleDiff μ X)
    (hc_nn : ∀ i, 0 ≤ c i)
    (hb : ∀ i ω, ‖X i ω‖ ≤ c i)
    {lam : ℝ} (hlam : 0 < lam) :
    ∀ k : ℕ, (hk : k ≤ n) →
      μ.expect (fun ω => Real.cosh (lam * ‖∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k), X j ω‖))
        ≤ Real.exp (lam ^ 2 / 2 * ∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k), (c j) ^ 2) := by
  intro k
  induction k with
  | zero =>
      intro _
      simp [FinProb.expect_const]
  | succ k ih =>
      intro hk
      have hk_lt : k < n := Nat.lt_of_succ_le hk
      let kf : Fin n := ⟨k, hk_lt⟩
      have hfilter : Finset.univ.filter (fun j : Fin n => j.1 < k + 1) =
          insert kf (Finset.univ.filter (fun j : Fin n => j.1 < k)) := by
        ext j
        simp only [Finset.mem_filter, Finset.mem_univ, true_and, Finset.mem_insert, Fin.ext_iff, kf]
        omega
      have hk_not_mem : kf ∉ Finset.univ.filter (fun j : Fin n => j.1 < k) := by
        simp [kf]
      have hsum_eq : ∀ ω, ∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k + 1), X j ω =
          (∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k), X j ω) + X kf ω := by
        intro ω
        rw [hfilter, Finset.sum_insert hk_not_mem, add_comm]
      have hc_sum : ∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k + 1), (c j) ^ 2 =
          (∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k), (c j) ^ 2) + (c kf) ^ 2 := by
        rw [hfilter, Finset.sum_insert hk_not_mem, add_comm]
      have hih := ih (Nat.le_of_lt hk_lt)
      by_cases hck0 : c kf = 0
      · have hX0 : ∀ ω, X kf ω = 0 := fun ω =>
          norm_le_zero_iff.mp (hck0 ▸ hb kf ω)
        simp_rw [hsum_eq, hX0, add_zero, hc_sum, hck0]
        simpa using hih
      · have hck_pos : 0 < c kf := lt_of_le_of_ne (hc_nn kf) (Ne.symm hck0)
        have hstep : ∀ ω,
            Real.cosh (lam * ‖∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k + 1), X j ω‖)
              ≤ Real.cosh (lam * ‖∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k), X j ω‖) *
                  Real.cosh (lam * c kf) +
                (Real.sinh (lam * c kf) / (lam * c kf)) *
                  @inner ℝ E _ (pinelisGrad lam
                    (∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k), X j ω)) (X kf ω) := by
          intro ω
          rw [hsum_eq ω]
          exact pinelis_step_pointwise hlam hck_pos _ _ (hb kf ω)
        calc μ.expect (fun ω => Real.cosh (lam * ‖∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k + 1), X j ω‖))
            ≤ μ.expect (fun ω =>
                Real.cosh (lam * ‖∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k), X j ω‖) *
                  Real.cosh (lam * c kf) +
                (Real.sinh (lam * c kf) / (lam * c kf)) *
                  @inner ℝ E _ (pinelisGrad lam
                    (∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k), X j ω)) (X kf ω)) :=
              μ.expect_mono _ _ hstep
          _ = Real.cosh (lam * c kf) *
                μ.expect (fun ω => Real.cosh (lam * ‖∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k), X j ω‖)) := by
              rw [μ.expect_add, μ.expect_const_mul, hmd kf (pinelisGrad lam), mul_zero, add_zero]
              rw [← μ.expect_const_mul]
              refine congrArg μ.expect ?_
              funext ω; ring
          _ ≤ Real.exp ((lam * c kf) ^ 2 / 2) *
                Real.exp (lam ^ 2 / 2 * ∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k), (c j) ^ 2) :=
              mul_le_mul (cosh_le_exp_half_sq _) hih
                (μ.expect_nonneg _ fun _ => le_of_lt (Real.cosh_pos _))
                (le_of_lt (Real.exp_pos _))
          _ = Real.exp (lam ^ 2 / 2 * ∑ j ∈ Finset.univ.filter (fun j : Fin n => j.1 < k + 1), (c j) ^ 2) := by
              rw [← Real.exp_add, hc_sum]
              congr 1; ring

/-- **Pinelis Hilbert-space cosh-MGF bound.** -/
theorem pinelis_cosh_mgf_bound {Ω E : Type*} [Fintype Ω]
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μ : FinProb Ω) {n : ℕ} (X : Fin n → Ω → E) (c : Fin n → ℝ)
    (hmd : IsMartingaleDiff μ X)
    (hc_nn : ∀ i, 0 ≤ c i)
    (hb : ∀ i ω, ‖X i ω‖ ≤ c i)
    {lam : ℝ} (hlam : 0 < lam) :
    μ.expect (fun ω => Real.cosh (lam * ‖∑ i : Fin n, X i ω‖))
      ≤ Real.exp (lam ^ 2 / 2 * ∑ i : Fin n, (c i) ^ 2) := by
  have h := pinelis_prefix_mgf_le μ X c hmd hc_nn hb hlam n le_rfl
  have hf : Finset.univ.filter (fun j : Fin n => j.1 < n) = Finset.univ := by
    ext j; simp [j.2]
  simpa [hf] using h

/-- **Pinelis Hilbert-space Hoeffding tail bound (martingale-difference / independent form).** -/
theorem pinelis_hilbert_hoeffding_raw {Ω E : Type*} [Fintype Ω]
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μ : FinProb Ω) {n : ℕ} (X : Fin n → Ω → E) (c : Fin n → ℝ)
    (hmd : IsMartingaleDiff μ X)
    (hc_nn : ∀ i, 0 ≤ c i)
    (hb : ∀ i ω, ‖X i ω‖ ≤ c i)
    {t : ℝ} (ht : 0 < t)
    (hsum_pos : 0 < ∑ i : Fin n, (c i) ^ 2)
    [DecidablePred (fun ω => t ≤ ‖∑ i : Fin n, X i ω‖)] :
    μ.prob (fun ω => t ≤ ‖∑ i : Fin n, X i ω‖)
      ≤ 2 * Real.exp (-(t ^ 2) / (2 * ∑ i : Fin n, (c i) ^ 2)) := by
  set V := ∑ i : Fin n, (c i) ^ 2
  set lam := t / V
  have hlam : 0 < lam := div_pos ht hsum_pos
  have hsub : ∀ ω, t ≤ ‖∑ i : Fin n, X i ω‖ ↔
      Real.cosh (lam * t) ≤ Real.cosh (lam * ‖∑ i : Fin n, X i ω‖) := by
    intro ω
    constructor
    · intro h
      have h1 : lam * t ≤ lam * ‖∑ i : Fin n, X i ω‖ :=
        mul_le_mul_of_nonneg_left h (le_of_lt hlam)
      exact (Real.cosh_le_cosh.mpr (by
        rw [abs_of_nonneg (mul_nonneg (le_of_lt hlam) (le_of_lt ht)),
          abs_of_nonneg (mul_nonneg (le_of_lt hlam) (norm_nonneg _))]
        exact h1))
    · intro h
      have h1 := Real.cosh_le_cosh.mp h
      rw [abs_of_nonneg (mul_nonneg (le_of_lt hlam) (le_of_lt ht)),
        abs_of_nonneg (mul_nonneg (le_of_lt hlam) (norm_nonneg _))] at h1
      exact le_of_mul_le_mul_left h1 hlam
  have hprob_eq : μ.prob (fun ω => t ≤ ‖∑ i : Fin n, X i ω‖) =
      μ.prob (fun ω => Real.cosh (lam * t) ≤ Real.cosh (lam * ‖∑ i : Fin n, X i ω‖)) := by
    unfold FinProb.prob
    congr 1; ext ω; simp [hsub ω]
  rw [hprob_eq]
  have hm := μ.markov (fun ω => Real.cosh (lam * ‖∑ i : Fin n, X i ω‖))
    (t := Real.cosh (lam * t)) (Real.cosh_pos (lam * t))
    (fun _ => le_of_lt (Real.cosh_pos _))
  have hmgf := pinelis_cosh_mgf_bound μ X c hmd hc_nn hb hlam
  have hcosh_lb : Real.exp (lam * t) / 2 ≤ Real.cosh (lam * t) := by
    rw [Real.cosh_eq]
    linarith [Real.exp_pos (-(lam * t))]
  calc μ.prob (fun ω => Real.cosh (lam * t) ≤ Real.cosh (lam * ‖∑ i : Fin n, X i ω‖))
      ≤ μ.expect (fun ω => Real.cosh (lam * ‖∑ i : Fin n, X i ω‖)) / Real.cosh (lam * t) := hm
    _ ≤ Real.exp (lam ^ 2 / 2 * V) / (Real.exp (lam * t) / 2) :=
        div_le_div₀ (le_of_lt (Real.exp_pos _)) hmgf (by positivity) hcosh_lb
    _ = 2 * Real.exp (lam ^ 2 / 2 * V - lam * t) := by
        rw [div_div_eq_mul_div, mul_comm _ 2, mul_div_assoc, ← Real.exp_sub]
    _ = 2 * Real.exp (-(t ^ 2) / (2 * V)) := by
        congr 2; simp only [lam]; field_simp [ne_of_gt hsum_pos]; ring

/-- **Tile-dither Hoeffding bound (sharp `2 * β²` constant, Thm 1(2c)).** -/
theorem pinelis_tile_dither_hoeffding {Ω E : Type*} [Fintype Ω]
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μ : FinProb Ω) {n : ℕ} (w : Fin n → ℝ) (v : Fin n → E) (η : Fin n → Ω → E)
    {β ε : ℝ} (hβ : 0 < β) (hε : 0 < ε)
    (hmd : IsMartingaleDiff μ (fun i ω => w i • η i ω))
    (hb : ∀ i ω, ‖η i ω‖ ≤ β * ‖v i‖)
    (hy : weightedSum Finset.univ w v ≠ 0)
    [DecidablePred (fun ω => ε ≤ ‖∑ i : Fin n, w i • η i ω‖ / ‖weightedSum Finset.univ w v‖)] :
    μ.prob (fun ω => ε ≤ ‖∑ i : Fin n, w i • η i ω‖ / ‖weightedSum Finset.univ w v‖)
      ≤ 2 * Real.exp (-(ε ^ 2 * coherence Finset.univ w v) / (2 * β ^ 2)) := by
  let c : Fin n → ℝ := fun i => |w i| * (β * ‖v i‖)
  have hc_nn : ∀ i, 0 ≤ c i := fun i =>
    mul_nonneg (abs_nonneg _) (mul_nonneg (le_of_lt hβ) (norm_nonneg _))
  have hbw : ∀ i ω, ‖w i • η i ω‖ ≤ c i := by
    intro i ω
    rw [norm_smul, Real.norm_eq_abs]
    exact mul_le_mul_of_nonneg_left (hb i ω) (abs_nonneg _)
  have hEpos : 0 < weightedEnergy Finset.univ w v :=
    weightedEnergy_pos_of_weightedSum_ne_zero Finset.univ w v hy
  have hcsum : ∑ i : Fin n, (c i) ^ 2 = β ^ 2 * weightedEnergy Finset.univ w v := by
    unfold weightedEnergy
    rw [Finset.mul_sum]
    refine Finset.sum_congr rfl fun i _ => ?_
    simp only [c, mul_pow, sq_abs]; ring
  have hsum_pos : 0 < ∑ i : Fin n, (c i) ^ 2 := by
    rw [hcsum]; exact mul_pos (sq_pos_of_pos hβ) hEpos
  have hypos : 0 < ‖weightedSum Finset.univ w v‖ := norm_pos_iff.mpr hy
  have hprob_eq : μ.prob (fun ω => ε ≤ ‖∑ i : Fin n, w i • η i ω‖ / ‖weightedSum Finset.univ w v‖) =
      μ.prob (fun ω => ε * ‖weightedSum Finset.univ w v‖ ≤ ‖∑ i : Fin n, w i • η i ω‖) := by
    unfold FinProb.prob
    congr 1; ext ω; simp [le_div_iff₀ hypos]
  rw [hprob_eq]
  have hraw := pinelis_hilbert_hoeffding_raw μ (fun i ω => w i • η i ω) c hmd hc_nn hbw
    (mul_pos hε hypos) hsum_pos
  refine le_trans hraw ?_
  apply le_of_eq
  congr 2
  rw [hcsum, coherence, mul_pow]
  field_simp [ne_of_gt hEpos, ne_of_gt hβ]

/-- Weakened form matching the spec's `8 * β²` constant. -/
theorem tile_dither_hoeffding_8 {Ω E : Type*} [Fintype Ω]
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μ : FinProb Ω) {n : ℕ} (w : Fin n → ℝ) (v : Fin n → E) (η : Fin n → Ω → E)
    {β ε : ℝ} (hβ : 0 < β) (hε : 0 < ε)
    (hmd : IsMartingaleDiff μ (fun i ω => w i • η i ω))
    (hb : ∀ i ω, ‖η i ω‖ ≤ β * ‖v i‖)
    (hy : weightedSum Finset.univ w v ≠ 0)
    [DecidablePred (fun ω => ε ≤ ‖∑ i : Fin n, w i • η i ω‖ / ‖weightedSum Finset.univ w v‖)] :
    μ.prob (fun ω => ε ≤ ‖∑ i : Fin n, w i • η i ω‖ / ‖weightedSum Finset.univ w v‖)
      ≤ 2 * Real.exp (-(ε ^ 2 * coherence Finset.univ w v) / (8 * β ^ 2)) := by
  refine le_trans (pinelis_tile_dither_hoeffding μ w v η hβ hε hmd hb hy) ?_
  refine mul_le_mul_of_nonneg_left (Real.exp_le_exp.mpr ?_) (by norm_num)
  have hnn : 0 ≤ ε ^ 2 * coherence Finset.univ w v :=
    mul_nonneg (sq_nonneg ε) (coherence_nonneg _ _ _)
  have hβ2 : 0 < β ^ 2 := sq_pos_of_pos hβ
  rw [div_le_div_iff₀ (by linarith) (by linarith)]
  nlinarith

/-- Sufficient relative noise bound for failure probability `≤ δ` (Thm 1(3a)). -/
theorem min_bitwidth_sufficient {δ ε γ β : ℝ}
    (hδ0 : 0 < δ) (hδ1 : δ < 1) (hε : 0 < ε) (hγ : 0 < γ) (hβ : 0 < β)
    (hbound : β ≤ ε * Real.sqrt (γ / (8 * Real.log (2 / δ)))) :
    2 * Real.exp (-(ε ^ 2 * γ) / (8 * β ^ 2)) ≤ δ := by
  have h2δ : 1 < 2 / δ := by rw [one_lt_div hδ0]; linarith
  have hlog_pos : 0 < Real.log (2 / δ) := Real.log_pos h2δ
  have hsq : β ^ 2 ≤ ε ^ 2 * (γ / (8 * Real.log (2 / δ))) := by
    have := pow_le_pow_left₀ (le_of_lt hβ) hbound 2
    rwa [mul_pow, Real.sq_sqrt (div_nonneg (le_of_lt hγ) (by linarith))] at this
  have hratio : Real.log (2 / δ) ≤ (ε ^ 2 * γ) / (8 * β ^ 2) := by
    rw [le_div_iff₀ (by positivity)]
    have := mul_le_mul_of_nonneg_left hsq (by linarith : 0 ≤ 8 * Real.log (2 / δ))
    have heq : 8 * Real.log (2 / δ) * (ε ^ 2 * (γ / (8 * Real.log (2 / δ)))) = ε ^ 2 * γ := by
      field_simp [ne_of_gt hlog_pos]
    linarith
  have hexp : Real.exp (-(ε ^ 2 * γ) / (8 * β ^ 2)) ≤ δ / 2 := by
    calc Real.exp (-(ε ^ 2 * γ) / (8 * β ^ 2))
        ≤ Real.exp (-Real.log (2 / δ)) := Real.exp_le_exp.mpr (by rw [neg_div]; linarith)
      _ = (Real.exp (Real.log (2 / δ)))⁻¹ := Real.exp_neg _
      _ = (2 / δ)⁻¹ := by rw [Real.exp_log (by positivity)]
      _ = δ / 2 := by field_simp [ne_of_gt hδ0]
  linarith

/-- Minimum continuous bit-width under `β_b = C * 2^{-b}`. -/
noncomputable def minBits (C ε δ γ : ℝ) : ℝ :=
  Real.logb 2 ((C / ε) * Real.sqrt (8 * Real.log (2 / δ) / γ))

/-- Every doubling of coherence saves `1/2` bit under `β_b = C * 2^{-b}` (Thm 1(3b)). -/
theorem doubling_coherence_saves_half_bit {C ε δ γ : ℝ}
    (hC : 0 < C) (hε : 0 < ε) (hδ0 : 0 < δ) (hδ1 : δ < 1) (hγ : 0 < γ) :
    minBits C ε δ (2 * γ) = minBits C ε δ γ - 1 / 2 := by
  unfold minBits
  have h2δ : 1 < 2 / δ := by rw [one_lt_div hδ0]; linarith
  have hlog_pos : 0 < Real.log (2 / δ) := Real.log_pos h2δ
  set A := (C / ε) * Real.sqrt (8 * Real.log (2 / δ) / γ)
  have hA_pos : 0 < A := by positivity
  have harg : (C / ε) * Real.sqrt (8 * Real.log (2 / δ) / (2 * γ)) = A * (Real.sqrt 2)⁻¹ := by
    simp only [A]
    rw [show 8 * Real.log (2 / δ) / (2 * γ) = (8 * Real.log (2 / δ) / γ) * 2⁻¹ by ring,
      Real.sqrt_mul (by positivity), Real.sqrt_inv]
    ring
  rw [harg, Real.logb_mul (ne_of_gt hA_pos) (by positivity), Real.logb_inv]
  have hsqrt2 : Real.logb 2 (Real.sqrt 2) = 1 / 2 := by
    rw [Real.sqrt_eq_rpow, Real.logb_rpow_eq_mul_logb_of_pos (by norm_num : (0 : ℝ) < 2),
      Real.logb_self_eq_one (by norm_num : (1 : ℝ) < 2)]
    ring
  rw [hsqrt2]
  ring

end Pinelis

/-! ### 4. Premature Nonlinearity Bias (Thm 1 Necessary Condition) -/

section PrematureNonlinearity

/-- Exact quadratic bias from applying `x ↦ ‖x‖²` prior to linear accumulation. -/
theorem quadratic_premature_nonlinearity_bias {Ω ι E : Type*} [Fintype Ω]
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μ : FinProb Ω) (S : Finset ι) (w : ι → ℝ) (v : ι → E) (η : ι → Ω → E)
    (h_zero : ∀ i ∈ S, μ.expectVec (η i) = 0) :
    μ.expect (fun ω => ∑ i ∈ S, w i * ‖v i + η i ω‖ ^ 2) - ∑ i ∈ S, w i * ‖v i‖ ^ 2
      = ∑ i ∈ S, w i * μ.expect (fun ω => ‖η i ω‖ ^ 2) := by
  rw [μ.expect_sum, ← Finset.sum_sub_distrib]
  refine Finset.sum_congr rfl fun i hi => ?_
  rw [μ.expect_const_mul]
  have hexp : μ.expect (fun ω => ‖v i + η i ω‖ ^ 2)
      = ‖v i‖ ^ 2 + 2 * μ.expect (fun ω => @inner ℝ E _ (v i) (η i ω))
        + μ.expect (fun ω => ‖η i ω‖ ^ 2) := by
    have : (fun ω => ‖v i + η i ω‖ ^ 2)
        = (fun ω => (‖v i‖ ^ 2 + 2 * @inner ℝ E _ (v i) (η i ω)) + ‖η i ω‖ ^ 2) := by
      funext ω; rw [norm_add_sq_real]
    rw [this, μ.expect_add, μ.expect_add, μ.expect_const, μ.expect_const_mul]
  rw [hexp, μ.expect_inner_eq_zero_of_expectVec_eq_zero (v i) (η i) (h_zero i hi)]
  ring

/-- `m`-strongly convex Jensen lower bound on premature nonlinearity bias (requires `0 ≤ w i`). -/
theorem strong_convex_premature_nonlinearity_bias {Ω ι E : Type*} [Fintype Ω]
    [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (μ : FinProb Ω) (S : Finset ι) (w : ι → ℝ) (v : ι → E) (η : ι → Ω → E)
    (φ : E → ℝ) (grad : E → E) (m : ℝ)
    (hw : ∀ i ∈ S, 0 ≤ w i)
    (h_sc : ∀ x h : E, φ x + @inner ℝ E _ (grad x) h + (m / 2) * ‖h‖ ^ 2 ≤ φ (x + h))
    (h_zero : ∀ i ∈ S, μ.expectVec (η i) = 0) :
    (m / 2) * ∑ i ∈ S, w i * μ.expect (fun ω => ‖η i ω‖ ^ 2)
      ≤ μ.expect (fun ω => ∑ i ∈ S, w i * (φ (v i + η i ω) - φ (v i))) := by
  rw [μ.expect_sum, Finset.mul_sum]
  refine Finset.sum_le_sum fun i hi => ?_
  rw [μ.expect_const_mul]
  have h1 : (m / 2) * μ.expect (fun ω => ‖η i ω‖ ^ 2)
      ≤ μ.expect (fun ω => φ (v i + η i ω) - φ (v i)) := by
    have h2 : μ.expect (fun ω => @inner ℝ E _ (grad (v i)) (η i ω) + (m / 2) * ‖η i ω‖ ^ 2)
        ≤ μ.expect (fun ω => φ (v i + η i ω) - φ (v i)) :=
      μ.expect_mono _ _ fun ω => by linarith [h_sc (v i) (η i ω)]
    rw [μ.expect_add, μ.expect_inner_eq_zero_of_expectVec_eq_zero (grad (v i)) (η i) (h_zero i hi),
      zero_add, μ.expect_const_mul] at h2
    exact h2
  calc (m / 2) * (w i * μ.expect (fun ω => ‖η i ω‖ ^ 2))
      = w i * ((m / 2) * μ.expect (fun ω => ‖η i ω‖ ^ 2)) := by ring
    _ ≤ w i * μ.expect (fun ω => φ (v i + η i ω) - φ (v i)) :=
        mul_le_mul_of_nonneg_left h1 (hw i hi)

end PrematureNonlinearity

/-! ### 5. Deterministic `ΣΔ` Error-Diffusion Tiles (Thm 2) -/

section SigmaDelta

variable {E : Type*}

/-- Full-block exact telescoping sum (zero-indexed `e 0 = 0`, `ṽ i - v i = e (i+1) - e i`). -/
theorem sigmaDelta_full_block_sum [AddCommGroup E] (v v_tilde e : ℕ → E) (K : ℕ)
    (he0 : e 0 = 0) (hstep : ∀ i, v_tilde i - v i = e (i + 1) - e i) :
    ∑ i ∈ Finset.range K, (v_tilde i - v i) = e K := by
  simp_rw [hstep]
  rw [Finset.sum_range_sub e K, he0, sub_zero]

/-- Full-block deterministic norm bound independent of `K`. -/
theorem sigmaDelta_full_block_bound [SeminormedAddCommGroup E] (v v_tilde e : ℕ → E) (K : ℕ)
    {B : ℝ} (he0 : e 0 = 0) (hstep : ∀ i, v_tilde i - v i = e (i + 1) - e i)
    (hB : ‖e K‖ ≤ B) :
    ‖∑ i ∈ Finset.range K, v_tilde i - ∑ i ∈ Finset.range K, v i‖ ≤ B := by
  rw [← Finset.sum_sub_distrib, sigmaDelta_full_block_sum v v_tilde e K he0 hstep]
  exact hB

/-- `O(1/K)` relative error decay on coherent blocks with `‖∑ v_i‖ ≥ c * K`. -/
theorem sigmaDelta_relative_decay [SeminormedAddCommGroup E] (v v_tilde e : ℕ → E) (K : ℕ)
    {B c : ℝ} (hc : 0 < c) (hK : 0 < K)
    (he0 : e 0 = 0) (hstep : ∀ i, v_tilde i - v i = e (i + 1) - e i)
    (hB : ‖e K‖ ≤ B)
    (hcoh : c * (K : ℝ) ≤ ‖∑ i ∈ Finset.range K, v i‖) :
    ‖∑ i ∈ Finset.range K, v_tilde i - ∑ i ∈ Finset.range K, v i‖ /
      ‖∑ i ∈ Finset.range K, v i‖ ≤ B / (c * (K : ℝ)) := by
  have hcK : 0 < c * (K : ℝ) := mul_pos hc (Nat.cast_pos.mpr hK)
  have hnum := sigmaDelta_full_block_bound v v_tilde e K he0 hstep hB
  calc ‖∑ i ∈ Finset.range K, v_tilde i - ∑ i ∈ Finset.range K, v i‖ /
        ‖∑ i ∈ Finset.range K, v i‖
      ≤ B / ‖∑ i ∈ Finset.range K, v i‖ :=
        div_le_div_of_nonneg_right hnum (le_trans (le_of_lt hcK) hcoh)
    _ ≤ B / (c * (K : ℝ)) :=
        div_le_div_of_nonneg_left (le_trans (norm_nonneg _) hB) hcK hcoh

/-- Number of maximal contiguous index runs in `S : Finset ℕ`, counted by left endpoints. -/
def runCount (S : Finset ℕ) : ℕ :=
  (S \ S.image (· + 1)).card

theorem runCount_eq_left_endpoints (S : Finset ℕ) :
    runCount S = (S.filter (fun i => i = 0 ∨ i - 1 ∉ S)).card := by
  unfold runCount
  congr 1
  ext i
  simp only [Finset.mem_sdiff, Finset.mem_image, Finset.mem_filter]
  constructor
  · rintro ⟨hi, hnot⟩
    refine ⟨hi, ?_⟩
    by_cases h0 : i = 0
    · exact Or.inl h0
    · right
      intro hmem
      exact hnot ⟨i - 1, hmem, by omega⟩
  · rintro ⟨hi, hcond⟩
    refine ⟨hi, ?_⟩
    rintro ⟨j, hj, rfl⟩
    rcases hcond with h0 | hnot
    · omega
    · simp at hnot; exact hnot hj

theorem card_sdiff_image_succ_eq_runCount (S : Finset ℕ) :
    (S.image (· + 1) \ S).card = runCount S := by
  unfold runCount
  have hinj : Function.Injective (fun i : ℕ => i + 1) := fun _ _ h => Nat.succ.inj h
  have hcard_img : (S.image (· + 1)).card = S.card :=
    Finset.card_image_of_injective S hinj
  have h1 := Finset.card_sdiff_add_card_inter (S.image (· + 1)) S
  have h2 := Finset.card_sdiff_add_card_inter S (S.image (· + 1))
  rw [Finset.inter_comm] at h1
  omega

/-- Exact boundary-telescoping identity for an arbitrary subset `S : Finset ℕ`. -/
theorem sigmaDelta_subset_identity [AddCommGroup E] (v v_tilde e : ℕ → E) (S : Finset ℕ)
    (hstep : ∀ i, v_tilde i - v i = e (i + 1) - e i) :
    ∑ i ∈ S, (v_tilde i - v i) =
      ∑ j ∈ S.image (· + 1) \ S, e j - ∑ i ∈ S \ S.image (· + 1), e i := by
  simp_rw [hstep]
  rw [Finset.sum_sub_distrib]
  have himg : ∑ i ∈ S, e (i + 1) = ∑ j ∈ S.image (· + 1), e j := by
    rw [Finset.sum_image (fun _ _ _ _ h => Nat.succ.inj h)]
  rw [himg]
  set Spos := S.image (· + 1)
  have hA := Finset.sum_sdiff (Finset.inter_subset_left (s₁ := Spos) (s₂ := S)) (f := e)
  have hB := Finset.sum_sdiff (Finset.inter_subset_left (s₁ := S) (s₂ := Spos)) (f := e)
  have hss1 : Spos \ (Spos ∩ S) = Spos \ S := by ext x; simp
  have hss2 : S \ (S ∩ Spos) = S \ Spos := by ext x; simp
  rw [hss1] at hA
  rw [hss2, Finset.inter_comm] at hB
  have hsumA : ∑ j ∈ Spos, e j = ∑ j ∈ Spos \ S, e j + ∑ j ∈ Spos ∩ S, e j := hA.symm
  have hsumB : ∑ i ∈ S, e i = ∑ i ∈ S \ Spos, e i + ∑ i ∈ Spos ∩ S, e i := hB.symm
  rw [hsumA, hsumB]
  abel

/-- **Fragmentation bound (Thm 2(2)):** `‖∑_{i ∈ S} (ṽ_i - v_i)‖ ≤ 2 * m(S) * B`. -/
theorem sigmaDelta_fragmentation_bound [SeminormedAddCommGroup E] (v v_tilde e : ℕ → E)
    (S : Finset ℕ) {B : ℝ}
    (hstep : ∀ i, v_tilde i - v i = e (i + 1) - e i)
    (hB_nn : 0 ≤ B) (hB : ∀ i, ‖e i‖ ≤ B) :
    ‖∑ i ∈ S, v_tilde i - ∑ i ∈ S, v i‖ ≤ 2 * (runCount S : ℝ) * B := by
  rw [← Finset.sum_sub_distrib, sigmaDelta_subset_identity v v_tilde e S hstep]
  calc ‖∑ j ∈ S.image (· + 1) \ S, e j - ∑ i ∈ S \ S.image (· + 1), e i‖
      ≤ ‖∑ j ∈ S.image (· + 1) \ S, e j‖ + ‖∑ i ∈ S \ S.image (· + 1), e i‖ := norm_sub_le _ _
    _ ≤ ∑ j ∈ S.image (· + 1) \ S, ‖e j‖ + ∑ i ∈ S \ S.image (· + 1), ‖e i‖ :=
        add_le_add (norm_sum_le _ _) (norm_sum_le _ _)
    _ ≤ ∑ _j ∈ S.image (· + 1) \ S, B + ∑ _i ∈ S \ S.image (· + 1), B :=
        add_le_add (Finset.sum_le_sum fun j _ => hB j) (Finset.sum_le_sum fun i _ => hB i)
    _ = ((S.image (· + 1) \ S).card : ℝ) * B + ((S \ S.image (· + 1)).card : ℝ) * B := by
        simp [Finset.sum_const, nsmul_eq_mul]
    _ = 2 * (runCount S : ℝ) * B := by
        rw [card_sdiff_image_succ_eq_runCount]; unfold runCount; ring

/-- Sharper fragmentation bound when `0 ∈ S` and `e 0 = 0`: `(2 * m(S) - 1) * B`. -/
theorem sigmaDelta_fragmentation_bound_zero_mem [SeminormedAddCommGroup E] (v v_tilde e : ℕ → E)
    (S : Finset ℕ) {B : ℝ} (h0S : 0 ∈ S) (he0 : e 0 = 0)
    (hstep : ∀ i, v_tilde i - v i = e (i + 1) - e i)
    (hB_nn : 0 ≤ B) (hB : ∀ i, ‖e i‖ ≤ B) :
    ‖∑ i ∈ S, v_tilde i - ∑ i ∈ S, v i‖ ≤ (2 * (runCount S : ℝ) - 1) * B := by
  rw [← Finset.sum_sub_distrib, sigmaDelta_subset_identity v v_tilde e S hstep]
  have h0mem : 0 ∈ S \ S.image (· + 1) := by
    simp [h0S]
  have hleft : ‖∑ j ∈ S.image (· + 1) \ S, e j‖ ≤ (runCount S : ℝ) * B := by
    calc ‖∑ j ∈ S.image (· + 1) \ S, e j‖
        ≤ ∑ j ∈ S.image (· + 1) \ S, ‖e j‖ := norm_sum_le _ _
      _ ≤ ∑ _j ∈ S.image (· + 1) \ S, B := Finset.sum_le_sum fun j _ => hB j
      _ = ((S.image (· + 1) \ S).card : ℝ) * B := by simp [Finset.sum_const, nsmul_eq_mul]
      _ = (runCount S : ℝ) * B := by rw [card_sdiff_image_succ_eq_runCount]
  have hright : ‖∑ i ∈ S \ S.image (· + 1), e i‖ ≤ ((runCount S : ℝ) - 1) * B := by
    rw [← Finset.add_sum_erase _ _ h0mem, he0, zero_add]
    calc ‖∑ i ∈ (S \ S.image (· + 1)).erase 0, e i‖
        ≤ ∑ i ∈ (S \ S.image (· + 1)).erase 0, ‖e i‖ := norm_sum_le _ _
      _ ≤ ∑ _i ∈ (S \ S.image (· + 1)).erase 0, B := Finset.sum_le_sum fun i _ => hB i
      _ = (((S \ S.image (· + 1)).erase 0).card : ℝ) * B := by
          simp [Finset.sum_const, nsmul_eq_mul]
      _ = ((runCount S : ℝ) - 1) * B := by
          rw [Finset.card_erase_of_mem h0mem]
          have hpos : 1 ≤ runCount S := Finset.card_pos.mpr ⟨0, h0mem⟩
          unfold runCount at hpos ⊢
          rw [Nat.cast_sub hpos]; simp
  calc ‖∑ j ∈ S.image (· + 1) \ S, e j - ∑ i ∈ S \ S.image (· + 1), e i‖
      ≤ ‖∑ j ∈ S.image (· + 1) \ S, e j‖ + ‖∑ i ∈ S \ S.image (· + 1), e i‖ := norm_sub_le _ _
    _ ≤ (runCount S : ℝ) * B + ((runCount S : ℝ) - 1) * B := add_le_add hleft hright
    _ = (2 * (runCount S : ℝ) - 1) * B := by ring

/-- Abel summation-by-parts total-variation bound for weighted `ΣΔ` retrieval. -/
theorem sigmaDelta_abel_weighted_bound [NormedAddCommGroup E] [NormedSpace ℝ E]
    (v v_tilde e : ℕ → E) (w : ℕ → ℝ) (K : ℕ) {B : ℝ}
    (hK : 1 ≤ K) (he0 : e 0 = 0)
    (hstep : ∀ i, v_tilde i - v i = e (i + 1) - e i)
    (hB_nn : 0 ≤ B) (hB : ∀ i, ‖e i‖ ≤ B) :
    ‖∑ i ∈ Finset.range K, w i • (v_tilde i - v i)‖ ≤
      (|w (K - 1)| + ∑ i ∈ Finset.range (K - 1), |w i - w (i + 1)|) * B := by
  have habel : ∀ m : ℕ, 1 ≤ m →
      ∑ i ∈ Finset.range m, w i • (e (i + 1) - e i) =
        w (m - 1) • e m + ∑ i ∈ Finset.range (m - 1), (w i - w (i + 1)) • e (i + 1) := by
    intro m hm
    obtain ⟨r, rfl⟩ := Nat.exists_eq_add_of_le' hm
    clear hm
    induction r with
    | zero => simp [he0]
    | succ r ih =>
        rw [Finset.sum_range_succ, ih]
        simp only [Nat.add_sub_cancel]
        rw [Finset.sum_range_succ]
        rw [smul_sub, sub_smul]
        abel
  simp_rw [hstep]
  rw [habel K hK]
  calc ‖w (K - 1) • e K + ∑ i ∈ Finset.range (K - 1), (w i - w (i + 1)) • e (i + 1)‖
      ≤ ‖w (K - 1) • e K‖ + ‖∑ i ∈ Finset.range (K - 1), (w i - w (i + 1)) • e (i + 1)‖ :=
        norm_add_le _ _
    _ ≤ |w (K - 1)| * ‖e K‖ + ∑ i ∈ Finset.range (K - 1), |w i - w (i + 1)| * ‖e (i + 1)‖ := by
        apply add_le_add
        · rw [norm_smul, Real.norm_eq_abs]
        · refine le_trans (norm_sum_le _ _) (Finset.sum_le_sum fun i _ => ?_)
          rw [norm_smul, Real.norm_eq_abs]
    _ ≤ |w (K - 1)| * B + ∑ i ∈ Finset.range (K - 1), |w i - w (i + 1)| * B :=
        add_le_add (mul_le_mul_of_nonneg_left (hB K) (abs_nonneg _))
          (Finset.sum_le_sum fun i _ => mul_le_mul_of_nonneg_left (hB (i + 1)) (abs_nonneg _))
    _ = (|w (K - 1)| + ∑ i ∈ Finset.range (K - 1), |w i - w (i + 1)|) * B := by
        rw [← Finset.sum_mul, add_mul]

/-- **Negative control:** Alternating weights `w_i = (-1)^i` defeat `ΣΔ`
telescoping, producing linear error blowup `(2K - 1) * B` despite `|e_i| ≤ B`. -/
theorem sigmaDelta_alternating_weights_blowup {B : ℝ} (hB : 0 ≤ B) (K : ℕ) (hK : 1 ≤ K) :
    let w : ℕ → ℝ := fun i => (-1 : ℝ) ^ i
    let e : ℕ → ℝ := fun i => if i = 0 then 0 else (-1 : ℝ) ^ (i - 1) * B
    (∀ i, |e i| ≤ B) ∧
    ∑ i ∈ Finset.range K, w i * (e (i + 1) - e i) = (2 * (K : ℝ) - 1) * B := by
  intro w e
  constructor
  · intro i
    cases i with
    | zero => simpa [e] using hB
    | succ i =>
        simp [e, abs_mul, abs_pow, abs_of_nonneg hB]
  · obtain ⟨r, rfl⟩ := Nat.exists_eq_add_of_le' hK
    clear hK
    induction r with
    | zero => simp [w, e]; ring
    | succ r ih =>
        rw [Finset.sum_range_succ, ih]
        have hterm : w (r + 1) * (e (r + 2) - e (r + 1)) = 2 * B := by
          simp only [w, e, Nat.succ_ne_zero, ↓reduceIte, Nat.add_sub_cancel]
          have h1 : (-1 : ℝ) ^ (r + 1) * (-1 : ℝ) ^ (r + 1) = 1 := by
            rw [← pow_add, ← two_mul]; simp
          have h2 : (-1 : ℝ) ^ (r + 1) * (-1 : ℝ) ^ r = -1 := by
            rw [← pow_add, show r + 1 + r = 2 * r + 1 by ring, pow_add, pow_mul]; norm_num
          calc (-1 : ℝ) ^ (r + 1) * ((-1 : ℝ) ^ (r + 1) * B - (-1 : ℝ) ^ r * B)
              = ((-1 : ℝ) ^ (r + 1) * (-1 : ℝ) ^ (r + 1) -
                  (-1 : ℝ) ^ (r + 1) * (-1 : ℝ) ^ r) * B := by ring
            _ = (1 - (-1)) * B := by rw [h1, h2]
            _ = 2 * B := by ring
        rw [hterm]
        push_cast; ring

end SigmaDelta

/-! ### 6. Orthonormal 1D Haar Subband Skyline -/

section HaarSkyline

variable {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]

/-- Orthonormal Haar scaling (DC) coefficient over `2 ^ J` tiles. -/
noncomputable def haarDC (J : ℕ) (x : ℕ → E) : E :=
  (Real.sqrt (2 ^ J : ℝ))⁻¹ • ∑ i ∈ Finset.range (2 ^ J), x i

/-- Orthonormal Haar detail coefficient at scale `j < J` (support `2^(J-j)`), index `k`. -/
noncomputable def haarDetail (J j k : ℕ) (x : ℕ → E) : E :=
  (Real.sqrt (2 ^ (J - j) : ℝ))⁻¹ •
    (∑ i ∈ Finset.Ico (k * 2 ^ (J - j)) (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)), x i -
     ∑ i ∈ Finset.Ico (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) (k * 2 ^ (J - j) + 2 ^ (J - j)), x i)

/-- Identity A: uniform-weight coherence equals `2^J` times Haar DC energy fraction. -/
theorem coherence_eq_haar_dc (J : ℕ) (v : ℕ → E) :
    coherence (Finset.range (2 ^ J)) (fun _ => (1 : ℝ)) v =
      (2 ^ J : ℝ) * (‖haarDC J v‖ ^ 2 / weightedEnergy (Finset.range (2 ^ J)) (fun _ => (1 : ℝ)) v) := by
  unfold coherence haarDC weightedSum
  simp only [one_smul, norm_smul, mul_pow, Real.norm_eq_abs, sq_abs, inv_pow,
    Real.sq_sqrt (by positivity : (0 : ℝ) ≤ (2 : ℝ) ^ J)]
  have h2J : ((2 : ℝ) ^ J) ≠ 0 := pow_ne_zero J (by norm_num)
  field_simp [h2J]

private theorem haar_pair_parseval (u v : E) :
    ‖(Real.sqrt 2)⁻¹ • (u + v)‖ ^ 2 + ‖(Real.sqrt 2)⁻¹ • (u - v)‖ ^ 2 = ‖u‖ ^ 2 + ‖v‖ ^ 2 := by
  simp only [norm_smul, mul_pow, Real.norm_eq_abs, sq_abs, inv_pow,
    Real.sq_sqrt (by norm_num : (0 : ℝ) ≤ 2)]
  rw [norm_add_sq_real, norm_sub_sq_real]
  ring

private theorem sum_range_two_mul_add (m : ℕ) (f : ℕ → E) :
    ∑ i ∈ Finset.range (2 * m), f i = ∑ k ∈ Finset.range m, (f (2 * k) + f (2 * k + 1)) := by
  induction m with
  | zero => simp
  | succ m ih =>
      rw [show 2 * (m + 1) = 2 * m + 1 + 1 by ring, Finset.sum_range_succ, Finset.sum_range_succ,
        ih, Finset.sum_range_succ, add_assoc]

private theorem sum_Ico_pair_avg (a m : ℕ) (x : ℕ → E) :
    (Real.sqrt 2)⁻¹ • ∑ i ∈ Finset.Ico (2 * a) (2 * (a + m)), x i =
      ∑ k ∈ Finset.Ico a (a + m), (Real.sqrt 2)⁻¹ • (x (2 * k) + x (2 * k + 1)) := by
  have h1 : Finset.Ico (2 * a) (2 * (a + m)) =
      (Finset.range (2 * m)).image (fun t => 2 * a + t) := by
    ext t
    simp only [Finset.mem_Ico, Finset.mem_image, Finset.mem_range]
    constructor
    · intro h; exact ⟨t - 2 * a, by omega, by omega⟩
    · rintro ⟨s, hs, rfl⟩; omega
  have h2 : Finset.Ico a (a + m) = (Finset.range m).image (fun t => a + t) := by
    ext t
    simp only [Finset.mem_Ico, Finset.mem_image, Finset.mem_range]
    constructor
    · intro h; exact ⟨t - a, by omega, by omega⟩
    · rintro ⟨s, hs, rfl⟩; omega
  rw [h1, h2, Finset.sum_image (fun _ _ _ _ h => by omega),
    Finset.sum_image (fun _ _ _ _ h => by omega), sum_range_two_mul_add, Finset.smul_sum]
  refine Finset.sum_congr rfl fun k _ => ?_
  congr 1
  rw [show 2 * a + 2 * k = 2 * (a + k) by ring, show 2 * a + (2 * k + 1) = 2 * (a + k) + 1 by ring]

/-- Orthonormal 1D Haar Parseval energy conservation over `2 ^ J` tiles. -/
theorem haar_parseval (J : ℕ) (x : ℕ → E) :
    ‖haarDC J x‖ ^ 2 + ∑ j ∈ Finset.range J, ∑ k ∈ Finset.range (2 ^ j), ‖haarDetail J j k x‖ ^ 2 =
      ∑ i ∈ Finset.range (2 ^ J), ‖x i‖ ^ 2 := by
  induction J generalizing x with
  | zero =>
      simp [haarDC]
  | succ J ih =>
      let y : ℕ → E := fun k => (Real.sqrt 2)⁻¹ • (x (2 * k) + x (2 * k + 1))
      have hDC : haarDC (J + 1) x = haarDC J y := by
        unfold haarDC
        rw [show 2 ^ (J + 1) = 2 * 2 ^ J by ring, sum_range_two_mul_add]
        have hsq : (Real.sqrt ((2 ^ (J + 1) : ℕ) : ℝ))⁻¹ =
            (Real.sqrt ((2 ^ J : ℕ) : ℝ))⁻¹ * (Real.sqrt 2)⁻¹ := by
          rw [show 2 ^ (J + 1) = 2 * 2 ^ J by ring, Nat.cast_mul, Nat.cast_ofNat,
            Real.sqrt_mul (by norm_num : (0 : ℝ) ≤ 2), mul_inv]
          ring
        push_cast at hsq ⊢
        rw [hsq, mul_smul, Finset.smul_sum]
      have hDet : ∀ j ∈ Finset.range J, ∀ k : ℕ,
          haarDetail (J + 1) j k x = haarDetail J j k y := by
        intro j hj k
        have hjlt : j < J := Finset.mem_range.mp hj
        unfold haarDetail
        have hlen1 : 2 ^ (J + 1 - j) = 2 * 2 ^ (J - j) := by
          rw [show J + 1 - j = (J - j) + 1 by omega, pow_succ]; ring
        have hlen2 : 2 ^ (J + 1 - 1 - j) = 2 * 2 ^ (J - 1 - j) := by
          rw [show J + 1 - 1 - j = (J - 1 - j) + 1 by omega, pow_succ]; ring
        have hsq : (Real.sqrt ((2 ^ (J + 1 - j) : ℕ) : ℝ))⁻¹ =
            (Real.sqrt ((2 ^ (J - j) : ℕ) : ℝ))⁻¹ * (Real.sqrt 2)⁻¹ := by
          rw [hlen1, Nat.cast_mul, Nat.cast_ofNat, Real.sqrt_mul (by norm_num : (0 : ℝ) ≤ 2),
            mul_inv]; ring
        push_cast at hsq ⊢
        rw [hsq, mul_smul, smul_sub]
        congr 1
        have hhalf : 2 ^ (J - j) = 2 * 2 ^ (J - 1 - j) := by
          rw [show J - j = (J - 1 - j) + 1 by omega, pow_succ]; ring
        have hL := sum_Ico_pair_avg (k * 2 ^ (J - j)) (2 ^ (J - 1 - j)) x
        have hR := sum_Ico_pair_avg (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) (2 ^ (J - 1 - j)) x
        rw [hlen1]
        congr 1
        · rw [show k * (2 * 2 ^ (J - j)) = 2 * (k * 2 ^ (J - j)) by ring,
            show 2 * (k * 2 ^ (J - j)) + 2 ^ (J - j) =
              2 * (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) by rw [hhalf]; ring]
          exact hL
        · rw [show k * (2 * 2 ^ (J - j)) + 2 ^ (J - j) =
              2 * (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) by rw [hhalf]; ring,
            show k * (2 * 2 ^ (J - j)) + 2 * 2 ^ (J - j) =
              2 * (k * 2 ^ (J - j) + 2 ^ (J - 1 - j) + 2 ^ (J - 1 - j)) by rw [hhalf]; ring,
            show k * 2 ^ (J - j) + 2 ^ (J - j) =
              k * 2 ^ (J - j) + 2 ^ (J - 1 - j) + 2 ^ (J - 1 - j) by rw [hhalf]; ring]
          exact hR
      have hLast : ∀ k : ℕ, ‖haarDetail (J + 1) J k x‖ ^ 2 =
          ‖(Real.sqrt 2)⁻¹ • (x (2 * k) - x (2 * k + 1))‖ ^ 2 := by
        intro k
        unfold haarDetail
        have h1 : J + 1 - J = 1 := by omega
        have h2 : J + 1 - 1 - J = 0 := by omega
        rw [h1, h2]
        simp only [pow_one, pow_zero, mul_comm k 2, Nat.Ico_succ_singleton, Finset.sum_singleton]
      have hstep := ih y
      rw [Finset.sum_range_succ]
      rw [hDC]
      have hmid : ∑ j ∈ Finset.range J, ∑ k ∈ Finset.range (2 ^ j), ‖haarDetail (J + 1) j k x‖ ^ 2 =
          ∑ j ∈ Finset.range J, ∑ k ∈ Finset.range (2 ^ j), ‖haarDetail J j k y‖ ^ 2 := by
        refine Finset.sum_congr rfl fun j hj => Finset.sum_congr rfl fun k _ => ?_
        rw [hDet j hj k]
      rw [hmid]
      simp_rw [hLast]
      rw [← add_assoc, hstep, ← Finset.sum_add_distrib]
      have hsum_x : ∑ i ∈ Finset.range (2 ^ (J + 1)), ‖x i‖ ^ 2 =
          ∑ k ∈ Finset.range (2 ^ J), (‖x (2 * k)‖ ^ 2 + ‖x (2 * k + 1)‖ ^ 2) := by
        rw [show 2 ^ (J + 1) = 2 * 2 ^ J by ring]
        induction (2 ^ J) with
        | zero => simp
        | succ m ihm =>
            rw [show 2 * (m + 1) = 2 * m + 1 + 1 by ring, Finset.sum_range_succ,
              Finset.sum_range_succ, ihm, Finset.sum_range_succ, add_assoc]
      rw [hsum_x]
      refine Finset.sum_congr rfl fun k _ => haar_pair_parseval (x (2 * k)) (x (2 * k + 1))

private theorem sum_Ico_telescope (a b : ℕ) (hab : a ≤ b) (e : ℕ → E) :
    ∑ i ∈ Finset.Ico a b, (e (i + 1) - e i) = e b - e a := by
  obtain ⟨m, rfl⟩ := Nat.exists_eq_add_of_le hab
  induction m with
  | zero => simp
  | succ m ih =>
      rw [show a + (m + 1) = (a + m) + 1 by omega,
        Finset.sum_Ico_succ_top (by omega : a ≤ a + m), ih (by omega)]
      abel

/-- Exact `ΣΔ` Haar DC coefficient: single endpoint `e (2^J) / √(2^J)`. -/
theorem sigmaDelta_haar_dc (J : ℕ) (e η : ℕ → E)
    (he0 : e 0 = 0) (hstep : ∀ i, η i = e (i + 1) - e i) :
    haarDC J η = (Real.sqrt (2 ^ J : ℝ))⁻¹ • e (2 ^ J) := by
  unfold haarDC
  simp_rw [hstep]
  rw [Finset.sum_range_sub e (2 ^ J), he0, sub_zero]

/-- Identity B: exact 3-point `ΣΔ` Haar detail coefficient at scale `j < J`. -/
theorem sigmaDelta_haar_detail (J j k : ℕ) (hj : j < J) (e η : ℕ → E)
    (hstep : ∀ i, η i = e (i + 1) - e i) :
    haarDetail J j k η =
      (Real.sqrt (2 ^ (J - j) : ℝ))⁻¹ •
        ((2 : ℝ) • e (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) -
          e (k * 2 ^ (J - j)) - e (k * 2 ^ (J - j) + 2 ^ (J - j))) := by
  unfold haarDetail
  simp_rw [hstep]
  have hhalf : 2 ^ (J - 1 - j) ≤ 2 ^ (J - j) :=
    Nat.pow_le_pow_right (by norm_num) (by omega)
  rw [sum_Ico_telescope _ _ (Nat.le_add_right _ _) e,
    sum_Ico_telescope _ _ (Nat.add_le_add_left hhalf _) e]
  congr 1
  rw [two_smul]
  abel

/-- Expected `ΣΔ` Haar detail variance on an **interior** block (`1 ≤ k`): `6 / L_j * σsq`. -/
theorem sigmaDelta_haar_detail_expected_interior {Ω : Type*} [Fintype Ω]
    (μ : FinProb Ω) (J j k : ℕ) (hj : j < J) (hk : 1 ≤ k)
    (e : ℕ → Ω → E) (σsq : ℝ)
    (hvar : ∀ i, 0 < i → μ.expect (fun ω => ‖e i ω‖ ^ 2) = σsq)
    (hcov : ∀ i₁ i₂, 0 < i₁ → 0 < i₂ → i₁ ≠ i₂ →
      μ.expect (fun ω => @inner ℝ E _ (e i₁ ω) (e i₂ ω)) = 0) :
    μ.expect (fun ω => ‖haarDetail J j k (fun i => e (i + 1) ω - e i ω)‖ ^ 2) =
      (6 / (2 ^ (J - j) : ℝ)) * σsq := by
  set a := k * 2 ^ (J - j)
  set b := k * 2 ^ (J - j) + 2 ^ (J - 1 - j)
  set c := k * 2 ^ (J - j) + 2 ^ (J - j)
  have hhalf_pos : 0 < 2 ^ (J - 1 - j) := Nat.pow_pos (by norm_num)
  have hpow_pos : 0 < 2 ^ (J - j) := Nat.pow_pos (by norm_num)
  have hpow_eq : 2 ^ (J - j) = 2 ^ (J - 1 - j) + 2 ^ (J - 1 - j) := by
    rw [show J - j = (J - 1 - j) + 1 by omega, pow_succ]; ring
  have ha_pos : 0 < a := Nat.mul_pos (by omega) hpow_pos
  have hab : a < b := by omega
  have hbc : b < c := by omega
  have hac : a < c := lt_trans hab hbc
  have hdet : ∀ ω, haarDetail J j k (fun i => e (i + 1) ω - e i ω) =
      (Real.sqrt (2 ^ (J - j) : ℝ))⁻¹ • ((2 : ℝ) • e b ω - e a ω - e c ω) :=
    fun ω => sigmaDelta_haar_detail J j k hj (fun i => e i ω) _ (fun _ => rfl)
  simp_rw [hdet, norm_smul, mul_pow, Real.norm_eq_abs, sq_abs, inv_pow,
    Real.sq_sqrt (by positivity : (0 : ℝ) ≤ 2 ^ (J - j))]
  rw [μ.expect_const_mul]
  have hnorm_exp : ∀ ω, ‖(2 : ℝ) • e b ω - e a ω - e c ω‖ ^ 2 =
      4 * ‖e b ω‖ ^ 2 + ‖e a ω‖ ^ 2 + ‖e c ω‖ ^ 2
        - 4 * @inner ℝ E _ (e b ω) (e a ω)
        - 4 * @inner ℝ E _ (e b ω) (e c ω)
        + 2 * @inner ℝ E _ (e a ω) (e c ω) := by
    intro ω
    rw [norm_sub_sq_real, norm_sub_sq_real, norm_smul, Real.norm_eq_abs, mul_pow, sq_abs,
      inner_sub_left, inner_smul_left, inner_smul_left]
    simp; ring
  simp_rw [hnorm_exp]
  rw [μ.expect_add, μ.expect_sub, μ.expect_sub, μ.expect_add, μ.expect_add,
    μ.expect_const_mul, μ.expect_const_mul, μ.expect_const_mul, μ.expect_const_mul]
  rw [hvar b (by omega), hvar a ha_pos, hvar c (by omega),
    hcov b a (by omega) ha_pos (by omega),
    hcov b c (by omega) (by omega) (by omega),
    hcov a c ha_pos (by omega) (by omega)]
  ring

/-- Expected `ΣΔ` Haar detail variance on the **boundary** block (`k = 0`, `e 0 = 0`): `5 / L_j * σsq`. -/
theorem sigmaDelta_haar_detail_expected_boundary {Ω : Type*} [Fintype Ω]
    (μ : FinProb Ω) (J j : ℕ) (hj : j < J)
    (e : ℕ → Ω → E) (σsq : ℝ)
    (he0 : ∀ ω, e 0 ω = 0)
    (hvar : ∀ i, 0 < i → μ.expect (fun ω => ‖e i ω‖ ^ 2) = σsq)
    (hcov : ∀ i₁ i₂, 0 < i₁ → 0 < i₂ → i₁ ≠ i₂ →
      μ.expect (fun ω => @inner ℝ E _ (e i₁ ω) (e i₂ ω)) = 0) :
    μ.expect (fun ω => ‖haarDetail J j 0 (fun i => e (i + 1) ω - e i ω)‖ ^ 2) =
      (5 / (2 ^ (J - j) : ℝ)) * σsq := by
  set b := 2 ^ (J - 1 - j)
  set c := 2 ^ (J - j)
  have hb_pos : 0 < b := Nat.pow_pos (by norm_num)
  have hpow_eq : c = b + b := by
    simp only [c, b]
    rw [show J - j = (J - 1 - j) + 1 by omega, pow_succ]; ring
  have hbc : b < c := by omega
  have hdet : ∀ ω, haarDetail J j 0 (fun i => e (i + 1) ω - e i ω) =
      (Real.sqrt (2 ^ (J - j) : ℝ))⁻¹ • ((2 : ℝ) • e b ω - e c ω) := by
    intro ω
    have := sigmaDelta_haar_detail J j 0 hj (fun i => e i ω) _ (fun _ => rfl)
    simpa [he0 ω, b, c] using this
  simp_rw [hdet, norm_smul, mul_pow, Real.norm_eq_abs, sq_abs, inv_pow,
    Real.sq_sqrt (by positivity : (0 : ℝ) ≤ 2 ^ (J - j))]
  rw [μ.expect_const_mul]
  have hnorm_exp : ∀ ω, ‖(2 : ℝ) • e b ω - e c ω‖ ^ 2 =
      4 * ‖e b ω‖ ^ 2 + ‖e c ω‖ ^ 2 - 4 * @inner ℝ E _ (e b ω) (e c ω) := by
    intro ω
    rw [norm_sub_sq_real, norm_smul, Real.norm_eq_abs, mul_pow, sq_abs, inner_smul_left]
    simp; ring
  simp_rw [hnorm_exp]
  rw [μ.expect_sub, μ.expect_add, μ.expect_const_mul, μ.expect_const_mul]
  rw [hvar b hb_pos, hvar c (by omega), hcov b c hb_pos (by omega) (by omega)]
  ring

/-- Expected white-dither Haar detail variance at any scale `j < J`: invariant `σsq`. -/
theorem white_dither_haar_detail_expected {Ω : Type*} [Fintype Ω]
    (μ : FinProb Ω) (J j k : ℕ) (hj : j < J)
    (η : ℕ → Ω → E) (σsq : ℝ)
    (hvar : ∀ i, μ.expect (fun ω => ‖η i ω‖ ^ 2) = σsq)
    (hcov : ∀ i₁ i₂, i₁ ≠ i₂ →
      μ.expect (fun ω => @inner ℝ E _ (η i₁ ω) (η i₂ ω)) = 0) :
    μ.expect (fun ω => ‖haarDetail J j k (fun i => η i ω)‖ ^ 2) = σsq := by
  let S := Finset.Ico (k * 2 ^ (J - j)) (k * 2 ^ (J - j) + 2 ^ (J - j))
  let sgn : ℕ → ℝ := fun i => if i < k * 2 ^ (J - j) + 2 ^ (J - 1 - j) then 1 else -1
  have hhalf : 2 ^ (J - 1 - j) ≤ 2 ^ (J - j) :=
    Nat.pow_le_pow_right (by norm_num) (by omega)
  have hrewrite : ∀ ω, haarDetail J j k (fun i => η i ω) =
      (Real.sqrt (2 ^ (J - j) : ℝ))⁻¹ • ∑ i ∈ S, sgn i • η i ω := by
    intro ω
    unfold haarDetail
    congr 1
    have hsplit : S =
        Finset.Ico (k * 2 ^ (J - j)) (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) ∪
        Finset.Ico (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) (k * 2 ^ (J - j) + 2 ^ (J - j)) := by
      ext i; simp only [S, Finset.mem_Ico, Finset.mem_union]
      constructor
      · intro ⟨h1, h2⟩
        by_cases hm : i < k * 2 ^ (J - j) + 2 ^ (J - 1 - j)
        · exact Or.inl ⟨h1, hm⟩
        · exact Or.inr ⟨Nat.le_of_not_lt hm, h2⟩
      · rintro (⟨h1, h2⟩ | ⟨h1, h2⟩)
        · exact ⟨h1, lt_of_lt_of_le h2 (Nat.add_le_add_left hhalf _)⟩
        · exact ⟨le_trans (Nat.le_add_right _ _) h1, h2⟩
    have hdisj : Disjoint
        (Finset.Ico (k * 2 ^ (J - j)) (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)))
        (Finset.Ico (k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) (k * 2 ^ (J - j) + 2 ^ (J - j))) := by
      rw [Finset.disjoint_left]
      intro i h1 h2
      simp only [Finset.mem_Ico] at h1 h2; omega
    rw [hsplit, Finset.sum_union hdisj, sub_eq_add_neg, ← Finset.sum_neg_distrib]
    congr 1
    · refine Finset.sum_congr rfl fun i hi => by simp [sgn, (Finset.mem_Ico.mp hi).2]
    · refine Finset.sum_congr rfl fun i hi => by
        have : ¬ (i < k * 2 ^ (J - j) + 2 ^ (J - 1 - j)) := by
          have := (Finset.mem_Ico.mp hi).1; omega
        simp [sgn, this]
  simp_rw [hrewrite, norm_smul, mul_pow, Real.norm_eq_abs, sq_abs, inv_pow,
    Real.sq_sqrt (by positivity : (0 : ℝ) ≤ 2 ^ (J - j))]
  rw [μ.expect_const_mul]
  have hexp : μ.expect (fun ω => ‖∑ i ∈ S, sgn i • η i ω‖ ^ 2) = (S.card : ℝ) * σsq := by
    simp_rw [norm_sq_sum_eq_sum_inner]
    rw [μ.expect_sum]
    have hrow : ∀ i ∈ S, ∑ j ∈ S, μ.expect (fun ω => @inner ℝ E _ (sgn i • η i ω) (sgn j • η j ω)) = σsq := by
      intro i hi
      rw [Finset.sum_eq_single i]
      · simp_rw [inner_smul_left, inner_smul_right, real_inner_self_eq_norm_sq]
        have hs : sgn i * sgn i = 1 := by unfold sgn; split_ifs <;> norm_num
        rw [show (fun ω => (starRingEnd ℝ) (sgn i) * (sgn i * ‖η i ω‖ ^ 2))
            = (fun ω => ‖η i ω‖ ^ 2) by funext ω; simp; rw [← mul_assoc, hs, one_mul]]
        exact hvar i
      · intro l _ hli
        rw [show (fun ω => @inner ℝ E _ (sgn i • η i ω) (sgn l • η l ω))
            = (fun ω => (sgn i * sgn l) * @inner ℝ E _ (η i ω) (η l ω)) by
          funext ω; rw [inner_smul_left, inner_smul_right]; simp; ring]
        rw [μ.expect_const_mul, hcov i l (Ne.symm hli), mul_zero]
      · intro hi'; exact absurd hi hi'
    calc ∑ i ∈ S, μ.expect (fun ω => ∑ j ∈ S, @inner ℝ E _ (sgn i • η i ω) (sgn j • η j ω))
        = ∑ i ∈ S, ∑ j ∈ S, μ.expect (fun ω => @inner ℝ E _ (sgn i • η i ω) (sgn j • η j ω)) :=
          Finset.sum_congr rfl fun i _ => μ.expect_sum _ _
      _ = ∑ _i ∈ S, σsq := Finset.sum_congr rfl hrow
      _ = (S.card : ℝ) * σsq := by simp [Finset.sum_const, nsmul_eq_mul]
  rw [hexp]
  have hcard : S.card = 2 ^ (J - j) := by simp [S]
  rw [hcard, Nat.cast_pow, Nat.cast_ofNat]
  have h2Jj : ((2 : ℝ) ^ (J - j)) ≠ 0 := pow_ne_zero (J - j) (by norm_num)
  field_simp [h2Jj]

/-- **Haar skyline crossover (interior):** `ΣΔ` beats white dithering iff `L_j ≥ 8`. -/
theorem haar_skyline_crossover_interior (J j : ℕ) (hj : j < J) {σsq : ℝ} (hσ : 0 < σsq) :
    (6 / (2 ^ (J - j) : ℝ)) * σsq < σsq ↔ 8 ≤ 2 ^ (J - j) := by
  have hpos : (0 : ℝ) < (2 ^ (J - j) : ℝ) := by positivity
  constructor
  · intro h
    have h6 : (6 : ℝ) < (2 ^ (J - j) : ℝ) := by
      have h1 : 6 / (2 ^ (J - j) : ℝ) < 1 := by nlinarith
      rwa [div_lt_one hpos] at h1
    have hnat : 6 < 2 ^ (J - j) := by exact_mod_cast h6
    have hd : 3 ≤ J - j := by
      by_contra hlt
      push Not at hlt
      interval_cases (J - j) <;> norm_num at hnat
    simpa using Nat.pow_le_pow_right (n := 2) (by norm_num) hd
  · intro h8
    have h8r : (8 : ℝ) ≤ (2 ^ (J - j) : ℝ) := by exact_mod_cast h8
    have h1 : 6 / (2 ^ (J - j) : ℝ) < 1 := by
      rw [div_lt_one hpos]; linarith
    nlinarith

/-- **Haar skyline crossover (boundary `e 0 = 0`):** `ΣΔ` beats white dithering iff `L_j ≥ 8`. -/
theorem haar_skyline_crossover_boundary (J j : ℕ) (hj : j < J) {σsq : ℝ} (hσ : 0 < σsq) :
    (5 / (2 ^ (J - j) : ℝ)) * σsq < σsq ↔ 8 ≤ 2 ^ (J - j) := by
  have hpos : (0 : ℝ) < (2 ^ (J - j) : ℝ) := by positivity
  constructor
  · intro h
    have h5 : (5 : ℝ) < (2 ^ (J - j) : ℝ) := by
      have h1 : 5 / (2 ^ (J - j) : ℝ) < 1 := by nlinarith
      rwa [div_lt_one hpos] at h1
    have hnat : 5 < 2 ^ (J - j) := by exact_mod_cast h5
    have hd : 3 ≤ J - j := by
      by_contra hlt
      push Not at hlt
      interval_cases (J - j) <;> norm_num at hnat
    simpa using Nat.pow_le_pow_right (n := 2) (by norm_num) hd
  · intro h8
    have h8r : (8 : ℝ) ≤ (2 ^ (J - j) : ℝ) := by exact_mod_cast h8
    have h1 : 5 / (2 ^ (J - j) : ℝ) < 1 := by
      rw [div_lt_one hpos]; linarith
    nlinarith

end HaarSkyline

end LaserCortex.ConditionalMemory.TileDither
