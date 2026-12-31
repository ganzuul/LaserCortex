import Mathlib
import LaserCortex.ConditionalMemory.DecisionTableAddressing

/-!
# AddressingBounds (`CM-68`–`CM-70`)

Certified upper and lower envelopes for the non-exact seams left outside
`DecisionTableAddressing.lean` (`CM-63`–`CM-67`):

1. **`CM-68` — Empirical Bayes Shrinkage Bias–Variance Upper & Lower Bounds**:
   - Deterministic vector-space decomposition (`shrinkage_error_sq_decomp`) for
     general weight `w : ℝ`: exact Pythagorean identity under orthogonality,
     plus unconditional Cauchy–Schwarz / triangle sandwich for `0 ≤ w ≤ 1`.
   - Exact out-of-sample risk envelope (`shrinkageOOSRisk`) parameterized by
     real `n : ℝ` (`0 < n`, so it directly covers effective sample size
     `n_eff ≤ n`):
     * irreducible lower bound (`σ² ≤ R`),
     * uniform AM-GM no-blowup ceiling (`R ≤ σ² + σ² / (4λ) + b²`, independent
       of `n > 0`),
     * exact excess-risk identity (`R(n, λ) - R(n, λ*) = (σ²/n + b²)(w - w*)²`),
     * exact optimality of `λ* = σ² / b²` (strictly beats both unshrunk and
       global mean, achieves `σ² + σ²/(n + λ*) ≤ σ² + b²`),
     * universal safe-dominance window (`λ b² ≤ 2 σ² → R(n, λ) ≤ R(n, 0)`),
     * effective-sample-size rescaling (`shrinkage_neff_rescaling`) explaining
       why plugging nominal `n_nom ≫ n_eff` under-shrinks by `n_eff / n_nom`.
   - **Explicit statistical assumptions (outside this kernel proof):**
     `shrinkageOOSRisk` assumes (i) a fixed known prior `μ₀`, (ii) an unbiased
     sample mean `μ̂_B` with variance `σ²/n` (no intra-document clustering),
     (iii) stationary `μ_B` across train and eval splits, and (iv) fixed `λ`.
     Empirical plug-in `λ̂_tok`, `λ̂_doc`, `μ̂₀`, and train→eval shift remain
     runtime diagnostics.

2. **`CM-69` — Partition Law of Total Variance, Nested Refinement Monotonicity,
   and Global Frobenius Feature-Orthogonal Lower Bound**:
   - `partition_mse_decomp_ref`: exact decomposition for arbitrary reference
     `v : V`, specializing to centered ANOVA (`v = μ_I`) and raw-energy `R²`
     (`v = 0`).
   - `partition_refinement_withinMSE_le`: **nested** partitions only
     (explicitly does *not* cover non-nested K-means clusterings).
   - `feature_orthog_residual_lower_bound`: exact Pythagorean sum identity
     under **global Frobenius** orthogonality `∑ ⟪q i, p i⟫ = 0` and
     `∑ ⟪q i, pred i⟫ = 0` (not pointwise orthogonality), yielding the
     irreducible linear/bilinear residual floor `∑ ‖q i‖²`.

3. **`CM-70` — Closing the `CM-64` Middle-Channel Re-Selection Gap**:
   - `reselect_exact_under_strict_gap`: exact set equality and zero torque/heat
     when `S_flat` has a strict score gap over `U \ S_flat`.
   - `reselect_eps_tie_torque_bound`: exact two-sided envelope
     `0 ≤ torque ≤ |S_flat \ S_resel| · ε ≤ |S_flat| · ε` for `ε`-approximate
     top-`k` re-selection over `U`.
   - `reselect_exact_tie_zero_torque`: exact zero torque at `ε = 0` even when
     `S_resel ≠ S_flat` (while `routingHeat` may remain strictly positive,
     witnessed on `Fin 3`).
   - `middle_channel_reselect_bridge`: instantiates `U := S_hier ∪ C` directly
     from `CM-64`'s `routingOmitted S_flat S_hier ⊆ C`.

All proofs use pure Lean axioms (`propext`, `Classical.choice`, `Quot.sound`);
zero `sorry`, zero `native_decide`.
-/

namespace LaserCortex.ConditionalMemory.AddressingBounds

open scoped BigOperators
open LaserCortex.ConditionalMemory.DecisionTableAddressing

/-! ### 1. Empirical Bayes Shrinkage Upper & Lower Bounds (`CM-68`) -/

/-- Exact Pythagorean decomposition under `⟪μ_B - μ₀, e⟫ = 0` and unconditional
Cauchy–Schwarz / triangle sandwich for any shrinkage estimator
`μ̃ = w • (μ_B + e) + (1 - w) • μ₀`. -/
theorem shrinkage_error_sq_decomp {V : Type*}
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (μ_B μ_0 e : V) (w : ℝ) :
    let μ_tilde := w • (μ_B + e) + (1 - w) • μ_0
    (@inner ℝ V _ (μ_B - μ_0) e = 0 →
      ‖μ_tilde - μ_B‖ ^ 2 = w ^ 2 * ‖e‖ ^ 2 + (1 - w) ^ 2 * ‖μ_B - μ_0‖ ^ 2) ∧
    (0 ≤ w → w ≤ 1 →
      (w * ‖e‖ - (1 - w) * ‖μ_B - μ_0‖) ^ 2 ≤ ‖μ_tilde - μ_B‖ ^ 2 ∧
      ‖μ_tilde - μ_B‖ ^ 2 ≤ (w * ‖e‖ + (1 - w) * ‖μ_B - μ_0‖) ^ 2) := by
  intro μ_tilde
  have hdiff : μ_tilde - μ_B = w • e - (1 - w) • (μ_B - μ_0) := by
    simp only [μ_tilde, smul_add, smul_sub, sub_smul, one_smul]
    abel
  constructor
  · intro horth
    rw [hdiff, norm_sub_sq_real, real_inner_smul_left, real_inner_smul_right,
      real_inner_comm (μ_B - μ_0) e, horth]
    simp only [mul_zero, norm_smul, Real.norm_eq_abs, mul_pow, sq_abs]
    ring
  · intro hw0 hw1
    have h1w : 0 ≤ 1 - w := by linarith
    have hcs : |@inner ℝ V _ e (μ_B - μ_0)| ≤ ‖e‖ * ‖μ_B - μ_0‖ :=
      abs_real_inner_le_norm e (μ_B - μ_0)
    have hlo : -(‖e‖ * ‖μ_B - μ_0‖) ≤ @inner ℝ V _ e (μ_B - μ_0) := (abs_le.mp hcs).1
    have hhi : @inner ℝ V _ e (μ_B - μ_0) ≤ ‖e‖ * ‖μ_B - μ_0‖ := (abs_le.mp hcs).2
    have hexp : ‖μ_tilde - μ_B‖ ^ 2 =
        w ^ 2 * ‖e‖ ^ 2 - 2 * w * (1 - w) * @inner ℝ V _ e (μ_B - μ_0) +
        (1 - w) ^ 2 * ‖μ_B - μ_0‖ ^ 2 := by
      rw [hdiff, norm_sub_sq_real, real_inner_smul_left, real_inner_smul_right,
        norm_smul, norm_smul, Real.norm_eq_abs, Real.norm_eq_abs, mul_pow, mul_pow, sq_abs, sq_abs]
      ring
    rw [hexp]
    have hcoeff : 0 ≤ 2 * w * (1 - w) := by positivity
    constructor <;> nlinarith

/-- Theoretical expected OOS MSE of Empirical Bayes shrinkage under fixed known `μ₀`,
unbiased sample mean with variance `sigSq / n` (real `n > 0` covering `n_eff`),
stationary `μ_B`, and fixed `lam ≥ 0`. -/
noncomputable def shrinkageOOSRisk (n lam sigSq biasSq : ℝ) : ℝ :=
  sigSq + (n / (n + lam)) ^ 2 * (sigSq / n) + (lam / (n + lam)) ^ 2 * biasSq

noncomputable def unshrunkOOSRisk (n sigSq : ℝ) : ℝ :=
  sigSq + sigSq / n

noncomputable def globalOOSRisk (sigSq biasSq : ℝ) : ℝ :=
  sigSq + biasSq

/-- Certified irreducible lower bound: no additive shrinkage can beat `σ²`. -/
theorem shrinkage_risk_lower_bound (n lam sigSq biasSq : ℝ)
    (hn : 0 < n) (hlam : 0 ≤ lam) (hsig : 0 ≤ sigSq) (hbias : 0 ≤ biasSq) :
    sigSq ≤ shrinkageOOSRisk n lam sigSq biasSq := by
  unfold shrinkageOOSRisk
  have h1 : 0 ≤ (n / (n + lam)) ^ 2 * (sigSq / n) := by positivity
  have h2 : 0 ≤ (lam / (n + lam)) ^ 2 * biasSq := by positivity
  linarith

/-- Uniform small-`n` no-blowup upper bound (independent of `n > 0`!):
by AM-GM `(n + λ)² ≥ 4 n λ`, shrinking with any `λ > 0` caps variance inflation at `σ² / (4λ)`. -/
theorem shrinkage_risk_no_blowup_ceiling (n lam sigSq biasSq : ℝ)
    (hn : 0 < n) (hlam : 0 < lam) (hsig : 0 ≤ sigSq) (hbias : 0 ≤ biasSq) :
    shrinkageOOSRisk n lam sigSq biasSq ≤ sigSq + sigSq / (4 * lam) + biasSq := by
  unfold shrinkageOOSRisk
  have hd_pos : 0 < n + lam := by linarith
  have hvar : (n / (n + lam)) ^ 2 * (sigSq / n) ≤ sigSq / (4 * lam) := by
    have hrew : (n / (n + lam)) ^ 2 * (sigSq / n) = n * sigSq / (n + lam) ^ 2 := by
      field_simp [ne_of_gt hn, ne_of_gt hd_pos]
    rw [hrew, div_le_div_iff₀ (sq_pos_of_pos hd_pos) (by positivity)]
    have hamgm : 4 * n * lam ≤ (n + lam) ^ 2 := by nlinarith [sq_nonneg (n - lam)]
    nlinarith
  have hbias_le : (lam / (n + lam)) ^ 2 * biasSq ≤ biasSq := by
    have hw_le : lam / (n + lam) ≤ 1 := (div_le_one hd_pos).mpr (by linarith)
    have hw_nn : 0 ≤ lam / (n + lam) := by positivity
    have hsq_le : (lam / (n + lam)) ^ 2 ≤ 1 := by nlinarith
    nlinarith
  linarith

/-- Exact quadratic excess-risk identity around `λ* = σ² / b²`. -/
theorem shrinkage_excess_risk_eq (n lam sigSq biasSq : ℝ)
    (hn : 0 < n) (hlam : 0 ≤ lam) (hsig : 0 < sigSq) (hbias : 0 < biasSq) :
    let lamStar := sigSq / biasSq
    let w := n / (n + lam)
    let wStar := n / (n + lamStar)
    shrinkageOOSRisk n lam sigSq biasSq - shrinkageOOSRisk n lamStar sigSq biasSq =
      (sigSq / n + biasSq) * (w - wStar) ^ 2 := by
  intro lamStar w wStar
  have hd1 : n + lam ≠ 0 := by linarith
  have hls_pos : 0 < lamStar := div_pos hsig hbias
  have hd2 : n + lamStar ≠ 0 := by linarith
  unfold shrinkageOOSRisk
  have h1 : lam / (n + lam) = 1 - w := by simp only [w]; field_simp [hd1]; ring
  have h2 : lamStar / (n + lamStar) = 1 - wStar := by simp only [wStar]; field_simp [hd2]; ring
  rw [h1, h2]
  have hwStar_eq : wStar * (sigSq / n + biasSq) = biasSq := by
    simp only [wStar, lamStar]
    field_simp [ne_of_gt hn, ne_of_gt hbias, hd2]
    ring
  nlinarith [hwStar_eq]

/-- Exact optimality of `λ* = σ² / b²`: simplifies risk to `σ² + σ² / (n + λ*)`,
bounds it by `σ² + b²`, strictly dominates both unshrunk and global baselines,
and minimizes risk over all `λ ≥ 0`. -/
theorem shrinkage_optimal_lambda_beats_both (n sigSq biasSq : ℝ)
    (hn : 0 < n) (hsig : 0 < sigSq) (hbias : 0 < biasSq) :
    let lamStar := sigSq / biasSq
    shrinkageOOSRisk n lamStar sigSq biasSq = sigSq + sigSq / (n + lamStar) ∧
    shrinkageOOSRisk n lamStar sigSq biasSq ≤ sigSq + biasSq ∧
    shrinkageOOSRisk n lamStar sigSq biasSq < unshrunkOOSRisk n sigSq ∧
    shrinkageOOSRisk n lamStar sigSq biasSq < globalOOSRisk sigSq biasSq ∧
    (∀ lam ≥ 0, shrinkageOOSRisk n lamStar sigSq biasSq ≤ shrinkageOOSRisk n lam sigSq biasSq) := by
  intro lamStar
  have hls_pos : 0 < lamStar := div_pos hsig hbias
  have hd_pos : 0 < n + lamStar := by linarith
  have hsimp : shrinkageOOSRisk n lamStar sigSq biasSq = sigSq + sigSq / (n + lamStar) := by
    unfold shrinkageOOSRisk
    simp only [lamStar]
    field_simp [ne_of_gt hn, ne_of_gt hbias, ne_of_gt hd_pos]
    ring
  have hlt_glob : sigSq + sigSq / (n + lamStar) < globalOOSRisk sigSq biasSq := by
    unfold globalOOSRisk
    have hfrac : sigSq / (n + lamStar) < biasSq := by
      rw [div_lt_iff₀ hd_pos]
      have hmul : lamStar * biasSq = sigSq := div_mul_cancel₀ sigSq (ne_of_gt hbias)
      nlinarith
    linarith
  have hlt_unsh : sigSq + sigSq / (n + lamStar) < unshrunkOOSRisk n sigSq := by
    unfold unshrunkOOSRisk
    have hfrac : sigSq / (n + lamStar) < sigSq / n :=
      div_lt_div_of_pos_left hsig hn (by linarith)
    linarith
  refine ⟨hsimp, ?_, ?_, ?_, ?_⟩
  · rw [hsimp]; unfold globalOOSRisk at hlt_glob; linarith
  · rw [hsimp]; exact hlt_unsh
  · rw [hsimp]; exact hlt_glob
  · intro lam hlam
    have hex := shrinkage_excess_risk_eq n lam sigSq biasSq hn hlam hsig hbias
    dsimp only at hex
    have hnn : 0 ≤ (sigSq / n + biasSq) * (n / (n + lam) - n / (n + lamStar)) ^ 2 := by
      positivity
    linarith

/-- Universal safe-dominance window: for ALL `n > 0`, any `λ` satisfying
`0 ≤ λ` and `λ · b² ≤ 2 · σ²` guarantees shrinkage beats or matches the raw bucket mean. -/
theorem shrinkage_safe_dominance_window (n lam sigSq biasSq : ℝ)
    (hn : 0 < n) (hlam : 0 ≤ lam) (hsig : 0 ≤ sigSq) (hbias : 0 ≤ biasSq)
    (hwin : lam * biasSq ≤ 2 * sigSq) :
    shrinkageOOSRisk n lam sigSq biasSq ≤ unshrunkOOSRisk n sigSq := by
  have _ := hbias
  unfold shrinkageOOSRisk unshrunkOOSRisk
  have hd_pos : 0 < n + lam := by linarith
  have hdiff : (n / (n + lam)) ^ 2 * (sigSq / n) + (lam / (n + lam)) ^ 2 * biasSq - sigSq / n =
      lam * (lam * (n * biasSq - sigSq) - 2 * n * sigSq) / (n * (n + lam) ^ 2) := by
    field_simp [ne_of_gt hn, ne_of_gt hd_pos]
    ring
  have hnum : lam * (lam * (n * biasSq - sigSq) - 2 * n * sigSq) ≤ 0 := by
    have hinner : lam * (n * biasSq - sigSq) - 2 * n * sigSq ≤ 0 := by nlinarith
    exact mul_nonpos_of_nonneg_of_nonpos hlam hinner
  have hden : 0 < n * (n + lam) ^ 2 := by positivity
  have hle : lam * (lam * (n * biasSq - sigSq) - 2 * n * sigSq) / (n * (n + lam) ^ 2) ≤ 0 :=
    div_nonpos_of_nonpos_of_nonneg hnum (le_of_lt hden)
  linarith

/-- Effective-sample-size rescaling identity: using nominal token count `n_nom ≫ n_eff`
with shrinkage `λ` applies only `λ_eff = λ · (n_eff / n_nom)` at the true effective sample size. -/
theorem shrinkage_neff_rescaling (n_eff n_nom lam : ℝ)
    (heff : 0 < n_eff) (hnom : 0 < n_nom) (hlam : 0 ≤ lam) :
    n_eff / (n_eff + lam * (n_eff / n_nom)) = n_nom / (n_nom + lam) := by
  have hd1 : n_eff + lam * (n_eff / n_nom) ≠ 0 := by positivity
  have hd2 : n_nom + lam ≠ 0 := by linarith
  field_simp [ne_of_gt heff, ne_of_gt hnom, hd1, hd2]

/-! ### 2. Partition Law of Total Variance & Feature-Orthogonal Lower Bound (`CM-69`) -/

def bucketOf {ι β : Type*} [DecidableEq β]
    (I : Finset ι) (assign : ι → β) (b : β) : Finset ι :=
  I.filter (fun i => assign i = b)

noncomputable def partitionWithinMSE {ι β V : Type*} [DecidableEq β]
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (I : Finset ι) (assign : ι → β) (Δ : ι → V) : ℝ :=
  ∑ b ∈ I.image assign, bucketMSE (bucketOf I assign b) Δ (bucketMean (bucketOf I assign b) Δ)

noncomputable def partitionBetweenMSE {ι β V : Type*} [DecidableEq β]
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (I : Finset ι) (assign : ι → β) (Δ : ι → V) (v : V) : ℝ :=
  ∑ b ∈ I.image assign, ((bucketOf I assign b).card : ℝ) * ‖bucketMean (bucketOf I assign b) Δ - v‖ ^ 2

/-- Law of Total Variance / MSE decomposition around an arbitrary reference vector `v`. -/
theorem partition_mse_decomp_ref {ι β V : Type*} [DecidableEq ι] [DecidableEq β]
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (I : Finset ι) (assign : ι → β) (Δ : ι → V) (v : V) :
    bucketMSE I Δ v = partitionWithinMSE I assign Δ + partitionBetweenMSE I assign Δ v := by
  unfold bucketMSE partitionWithinMSE partitionBetweenMSE
  rw [← Finset.sum_fiberwise_of_maps_to (s := I) (t := I.image assign) (g := assign)
    (fun i hi => Finset.mem_image_of_mem assign hi)]
  rw [← Finset.sum_add_distrib]
  refine Finset.sum_congr rfl fun b hb => ?_
  obtain ⟨i, hi, rfl⟩ := Finset.mem_image.mp hb
  have hne : (bucketOf I assign (assign i)).Nonempty :=
    ⟨i, Finset.mem_filter.mpr ⟨hi, rfl⟩⟩
  exact additive_bucket_mse_decomp (bucketOf I assign (assign i)) Δ v hne

/-- Centered ANOVA corollary (`v = μ_I`). -/
theorem partition_anova_centered {ι β V : Type*} [DecidableEq ι] [DecidableEq β]
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (I : Finset ι) (assign : ι → β) (Δ : ι → V) :
    bucketMSE I Δ (bucketMean I Δ) =
      partitionWithinMSE I assign Δ + partitionBetweenMSE I assign Δ (bucketMean I Δ) :=
  partition_mse_decomp_ref I assign Δ (bucketMean I Δ)

/-- Centered ANOVA bounds: `0 ≤ betweenVar ≤ totalVar`. -/
theorem partition_anova_bounds {ι β V : Type*} [DecidableEq ι] [DecidableEq β]
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (I : Finset ι) (assign : ι → β) (Δ : ι → V) :
    0 ≤ partitionBetweenMSE I assign Δ (bucketMean I Δ) ∧
    partitionBetweenMSE I assign Δ (bucketMean I Δ) ≤ bucketMSE I Δ (bucketMean I Δ) := by
  have hbetween_nn : 0 ≤ partitionBetweenMSE I assign Δ (bucketMean I Δ) :=
    Finset.sum_nonneg fun b _ => mul_nonneg (Nat.cast_nonneg _) (sq_nonneg _)
  have hwithin_nn : 0 ≤ partitionWithinMSE I assign Δ :=
    Finset.sum_nonneg fun b _ => Finset.sum_nonneg fun i _ => sq_nonneg _
  have heq := partition_anova_centered I assign Δ
  exact ⟨hbetween_nn, by linarith⟩

/-- Raw-energy (`v = 0`) decomposition matching `explained_additive` in Python diagnostics. -/
theorem partition_energy_decomp_zero {ι β V : Type*} [DecidableEq ι] [DecidableEq β]
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (I : Finset ι) (assign : ι → β) (Δ : ι → V) :
    (∑ i ∈ I, ‖Δ i‖ ^ 2) =
      partitionWithinMSE I assign Δ + partitionBetweenMSE I assign Δ 0 := by
  have h := partition_mse_decomp_ref I assign Δ (0 : V)
  simpa [bucketMSE] using h

/-- **Nested** refinement monotonicity: if `assign₂` refines `assign₁` on `I`,
in-sample within-bucket MSE cannot increase. (Does *not* apply to non-nested K-means.) -/
theorem partition_refinement_withinMSE_le {ι β₁ β₂ V : Type*}
    [DecidableEq ι] [DecidableEq β₁] [DecidableEq β₂]
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (I : Finset ι) (assign₁ : ι → β₁) (assign₂ : ι → β₂) (Δ : ι → V)
    (href : ∀ i ∈ I, ∀ j ∈ I, assign₂ i = assign₂ j → assign₁ i = assign₁ j) :
    partitionWithinMSE I assign₂ Δ ≤ partitionWithinMSE I assign₁ Δ := by
  unfold partitionWithinMSE
  -- Group fine buckets by the coarse bucket containing them.
  have hmaps : ∀ b₂ ∈ I.image assign₂,
      ∀ i ∈ bucketOf I assign₂ b₂, assign₁ i ∈ I.image assign₁ := by
    intro b₂ _ i hi
    exact Finset.mem_image_of_mem assign₁ (Finset.mem_filter.mp hi).1
  -- For each coarse bucket b₁, apply the Law of Total Variance over the fine partition.
  have hcoarse : ∀ b₁ ∈ I.image assign₁,
      ∑ b₂ ∈ (bucketOf I assign₁ b₁).image assign₂,
        bucketMSE (bucketOf I assign₂ b₂) Δ (bucketMean (bucketOf I assign₂ b₂) Δ) ≤
      bucketMSE (bucketOf I assign₁ b₁) Δ (bucketMean (bucketOf I assign₁ b₁) Δ) := by
    intro b₁ _
    have hsplit := partition_mse_decomp_ref (bucketOf I assign₁ b₁) assign₂ Δ
      (bucketMean (bucketOf I assign₁ b₁) Δ)
    have hbetween_nn : 0 ≤ partitionBetweenMSE (bucketOf I assign₁ b₁) assign₂ Δ
        (bucketMean (bucketOf I assign₁ b₁) Δ) :=
      Finset.sum_nonneg fun b _ => mul_nonneg (Nat.cast_nonneg _) (sq_nonneg _)
    have hwithin_eq : partitionWithinMSE (bucketOf I assign₁ b₁) assign₂ Δ =
        ∑ b₂ ∈ (bucketOf I assign₁ b₁).image assign₂,
          bucketMSE (bucketOf I assign₂ b₂) Δ (bucketMean (bucketOf I assign₂ b₂) Δ) := by
      unfold partitionWithinMSE
      refine Finset.sum_congr rfl fun b₂ hb₂ => ?_
      obtain ⟨i, hi, rfl⟩ := Finset.mem_image.mp hb₂
      have hiI : i ∈ I := (Finset.mem_filter.mp hi).1
      have hib₁ : assign₁ i = b₁ := (Finset.mem_filter.mp hi).2
      have hset : bucketOf (bucketOf I assign₁ b₁) assign₂ (assign₂ i) =
          bucketOf I assign₂ (assign₂ i) := by
        ext j
        simp only [bucketOf, Finset.mem_filter]
        constructor
        · rintro ⟨⟨hjI, _⟩, hja⟩; exact ⟨hjI, hja⟩
        · rintro ⟨hjI, hja⟩
          refine ⟨⟨hjI, ?_⟩, hja⟩
          rw [href j hjI i hiI hja, hib₁]
      rw [hset]
    rw [hwithin_eq] at hsplit
    linarith
  have hsum_le := Finset.sum_le_sum hcoarse
  have hdisj : ∀ x ∈ I.image assign₁, ∀ y ∈ I.image assign₁, x ≠ y →
      Disjoint ((bucketOf I assign₁ x).image assign₂) ((bucketOf I assign₁ y).image assign₂) := by
    intro x _ y _ hxy
    rw [Finset.disjoint_left]
    intro b₂ hbx hby
    obtain ⟨i, hi, hbi⟩ := Finset.mem_image.mp hbx
    obtain ⟨j, hj, hbj⟩ := Finset.mem_image.mp hby
    have h1 := href i (Finset.mem_filter.mp hi).1 j (Finset.mem_filter.mp hj).1 (hbi.trans hbj.symm)
    rw [(Finset.mem_filter.mp hi).2, (Finset.mem_filter.mp hj).2] at h1
    exact hxy h1
  have hbiUnion : (I.image assign₁).biUnion (fun b₁ => (bucketOf I assign₁ b₁).image assign₂) =
      I.image assign₂ := by
    ext b₂
    simp only [Finset.mem_biUnion, Finset.mem_image, bucketOf, Finset.mem_filter]
    constructor
    · rintro ⟨_, ⟨_, _, _⟩, i, ⟨hiI, _⟩, rfl⟩; exact ⟨i, hiI, rfl⟩
    · rintro ⟨i, hiI, rfl⟩; exact ⟨assign₁ i, ⟨i, hiI, rfl⟩, i, ⟨hiI, rfl⟩, rfl⟩
  rw [← Finset.sum_biUnion hdisj, hbiUnion] at hsum_le
  exact hsum_le

/-- Global Frobenius feature-orthogonal residual lower bound:
if `r = p + q` on `I` with `∑ ⟪q i, p i⟫ = 0` and `∑ ⟪q i, pred i⟫ = 0`
(global sum orthogonality — does *not* require pointwise orthogonality), then
`∑ ‖r i - pred i‖² = ∑ ‖p i - pred i‖² + ∑ ‖q i‖² ≥ ∑ ‖q i‖²`. -/
theorem feature_orthog_residual_lower_bound {ι V : Type*}
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (I : Finset ι) (r p q pred : ι → V)
    (hdecomp : ∀ i ∈ I, r i = p i + q i)
    (hqp : ∑ i ∈ I, @inner ℝ V _ (q i) (p i) = 0)
    (hqpred : ∑ i ∈ I, @inner ℝ V _ (q i) (pred i) = 0) :
    (∑ i ∈ I, ‖r i - pred i‖ ^ 2) =
      (∑ i ∈ I, ‖p i - pred i‖ ^ 2) + (∑ i ∈ I, ‖q i‖ ^ 2) ∧
    (∑ i ∈ I, ‖q i‖ ^ 2) ≤ (∑ i ∈ I, ‖r i - pred i‖ ^ 2) := by
  have hterm : ∀ i ∈ I, ‖r i - pred i‖ ^ 2 =
      ‖p i - pred i‖ ^ 2 + ‖q i‖ ^ 2 + 2 * (@inner ℝ V _ (q i) (p i) - @inner ℝ V _ (q i) (pred i)) := by
    intro i hi
    have hrew : r i - pred i = (p i - pred i) + q i := by rw [hdecomp i hi]; abel
    rw [hrew, norm_add_sq_real, real_inner_comm (q i) (p i - pred i), inner_sub_right]
    ring
  have heq : (∑ i ∈ I, ‖r i - pred i‖ ^ 2) =
      (∑ i ∈ I, ‖p i - pred i‖ ^ 2) + (∑ i ∈ I, ‖q i‖ ^ 2) := by
    rw [Finset.sum_congr rfl hterm, Finset.sum_add_distrib, Finset.sum_add_distrib,
      ← Finset.mul_sum, Finset.sum_sub_distrib, hqp, hqpred]
    simp
  have hnn : 0 ≤ ∑ i ∈ I, ‖p i - pred i‖ ^ 2 := Finset.sum_nonneg fun i _ => sq_nonneg _
  exact ⟨heq, by linarith⟩

/-! ### 3. Closing `CM-64` Middle-Channel Re-Selection Gap (`CM-70`) -/

/-- Exact recovery under strict score gap: if `S_flat` and `S_resel` are equal-size subsets
of `U`, `S_flat` strictly dominates `U \ S_flat`, and `S_resel` is top-`k` on `U`,
then `S_resel = S_flat` and both torque and heat vanish identically. -/
theorem reselect_exact_under_strict_gap {E : Type*} [DecidableEq E]
    (U S_flat S_resel : Finset E) (s : E → ℝ)
    (hflat_sub : S_flat ⊆ U) (hresel_sub : S_resel ⊆ U)
    (hcard : S_resel.card = S_flat.card)
    (hgap : ∀ a ∈ S_flat, ∀ b ∈ U \ S_flat, s b < s a)
    (htop_r : ∀ a ∈ S_resel, ∀ b ∈ U \ S_resel, s b ≤ s a) :
    S_resel = S_flat ∧
    routingTorque S_flat S_resel s = 0 ∧
    routingHeat S_flat S_resel s = 0 := by
  have hsub : S_flat ⊆ S_resel := by
    by_contra hnot
    obtain ⟨a, ha_flat, ha_not_r⟩ := Finset.not_subset.mp hnot
    have hcard_diff : (S_flat \ S_resel).card = (S_resel \ S_flat).card := by
      have h1 := Finset.card_sdiff_add_card_inter S_flat S_resel
      have h2 := Finset.card_sdiff_add_card_inter S_resel S_flat
      rw [Finset.inter_comm] at h2
      omega
    have hne_om : (S_flat \ S_resel).Nonempty := ⟨a, Finset.mem_sdiff.mpr ⟨ha_flat, ha_not_r⟩⟩
    have hne_in : (S_resel \ S_flat).Nonempty :=
      Finset.card_pos.mp (hcard_diff ▸ Finset.card_pos.mpr hne_om)
    obtain ⟨b, hb_in⟩ := hne_in
    have hb_r : b ∈ S_resel := (Finset.mem_sdiff.mp hb_in).1
    have hb_not_f : b ∉ S_flat := (Finset.mem_sdiff.mp hb_in).2
    have hlt : s b < s a := hgap a ha_flat b (Finset.mem_sdiff.mpr ⟨hresel_sub hb_r, hb_not_f⟩)
    have hle : s a ≤ s b := htop_r b hb_r a (Finset.mem_sdiff.mpr ⟨hflat_sub ha_flat, ha_not_r⟩)
    linarith
  have heq : S_resel = S_flat := (Finset.eq_of_subset_of_card_le hsub (le_of_eq hcard)).symm
  subst heq
  exact ⟨rfl, by simp [routingTorque, routingOmitted, routingIntruded],
              by simp [routingHeat, routingOmitted, routingIntruded]⟩

/-- Two-sided `ε`-tie torque bound over any candidate universe `U`:
if `S_flat` is top-`k` on `U` and `S_resel` is `ε`-approximate top-`k` on `U`
(`∀ a ∈ S_resel, ∀ b ∈ U \ S_resel, s b ≤ s a + ε`), then
`0 ≤ routingTorque S_flat S_resel s ≤ |S_flat \ S_resel| · ε ≤ |S_flat| · ε`. -/
theorem reselect_eps_tie_torque_bound {E : Type*} [DecidableEq E]
    (U S_flat S_resel : Finset E) (s : E → ℝ) (ε : ℝ)
    (hflat_sub : S_flat ⊆ U) (hresel_sub : S_resel ⊆ U)
    (hcard : S_resel.card = S_flat.card) (hε : 0 ≤ ε)
    (htop_f : ∀ a ∈ S_flat, ∀ b ∈ U \ S_flat, s b ≤ s a)
    (htop_r : ∀ a ∈ S_resel, ∀ b ∈ U \ S_resel, s b ≤ s a + ε) :
    0 ≤ routingTorque S_flat S_resel s ∧
    routingTorque S_flat S_resel s ≤ ((S_flat \ S_resel).card : ℝ) * ε ∧
    ((S_flat \ S_resel).card : ℝ) * ε ≤ (S_flat.card : ℝ) * ε := by
  have hcard_diff : (S_flat \ S_resel).card = (S_resel \ S_flat).card := by
    have h1 := Finset.card_sdiff_add_card_inter S_flat S_resel
    have h2 := Finset.card_sdiff_add_card_inter S_resel S_flat
    rw [Finset.inter_comm] at h2
    omega
  have hcard_le : ((S_flat \ S_resel).card : ℝ) * ε ≤ (S_flat.card : ℝ) * ε :=
    mul_le_mul_of_nonneg_right
      (Nat.cast_le.mpr (Finset.card_le_card Finset.sdiff_subset)) hε
  by_cases hne : (S_flat \ S_resel).Nonempty
  · have hne_i : (S_resel \ S_flat).Nonempty :=
      Finset.card_pos.mp (hcard_diff ▸ Finset.card_pos.mpr hne)
    obtain ⟨m, hm_mem, hm_min⟩ := Finset.exists_min_image (S_flat \ S_resel) s hne
    obtain ⟨M, hM_mem, hM_max⟩ := Finset.exists_max_image (S_flat \ S_resel) s hne
    obtain ⟨n, hn_mem, hn_min⟩ := Finset.exists_min_image (S_resel \ S_flat) s hne_i
    have hnn : 0 ≤ routingTorque S_flat S_resel s := by
      unfold routingTorque routingOmitted routingIntruded
      have h_om : ((S_flat \ S_resel).card : ℝ) * s m ≤ ∑ e ∈ S_flat \ S_resel, s e := by
        calc ((S_flat \ S_resel).card : ℝ) * s m
            = ∑ _ ∈ S_flat \ S_resel, s m := by simp [nsmul_eq_mul]
          _ ≤ ∑ e ∈ S_flat \ S_resel, s e := Finset.sum_le_sum fun e he => hm_min e he
      have h_in : ∑ e' ∈ S_resel \ S_flat, s e' ≤ ((S_resel \ S_flat).card : ℝ) * s m := by
        calc ∑ e' ∈ S_resel \ S_flat, s e'
            ≤ ∑ _ ∈ S_resel \ S_flat, s m := Finset.sum_le_sum fun e' he' =>
              htop_f m (Finset.mem_sdiff.mp hm_mem).1 e'
                (Finset.mem_sdiff.mpr ⟨hresel_sub (Finset.mem_sdiff.mp he').1,
                                       (Finset.mem_sdiff.mp he').2⟩)
          _ = ((S_resel \ S_flat).card : ℝ) * s m := by simp [nsmul_eq_mul]
      rw [hcard_diff] at h_om
      linarith
    have hup : routingTorque S_flat S_resel s ≤ ((S_flat \ S_resel).card : ℝ) * ε := by
      unfold routingTorque routingOmitted routingIntruded
      have h_om : ∑ e ∈ S_flat \ S_resel, s e ≤ ((S_flat \ S_resel).card : ℝ) * s M := by
        calc ∑ e ∈ S_flat \ S_resel, s e
            ≤ ∑ _ ∈ S_flat \ S_resel, s M := Finset.sum_le_sum fun e he => hM_max e he
          _ = ((S_flat \ S_resel).card : ℝ) * s M := by simp [nsmul_eq_mul]
      have h_in : ((S_resel \ S_flat).card : ℝ) * s n ≤ ∑ e' ∈ S_resel \ S_flat, s e' := by
        calc ((S_resel \ S_flat).card : ℝ) * s n
            = ∑ _ ∈ S_resel \ S_flat, s n := by simp [nsmul_eq_mul]
          _ ≤ ∑ e' ∈ S_resel \ S_flat, s e' := Finset.sum_le_sum fun e' he' => hn_min e' he'
      have hMn : s M ≤ s n + ε :=
        htop_r n (Finset.mem_sdiff.mp hn_mem).1 M
          (Finset.mem_sdiff.mpr ⟨hflat_sub (Finset.mem_sdiff.mp hM_mem).1,
                                 (Finset.mem_sdiff.mp hM_mem).2⟩)
      rw [← hcard_diff] at h_in
      nlinarith [Nat.cast_nonneg (α := ℝ) (S_flat \ S_resel).card]
    exact ⟨hnn, hup, hcard_le⟩
  · rw [Finset.not_nonempty_iff_eq_empty] at hne
    rw [hne, Finset.card_empty] at hcard_diff
    have hne_i : S_resel \ S_flat = ∅ := Finset.card_eq_zero.mp hcard_diff.symm
    have ht0 : routingTorque S_flat S_resel s = 0 := by
      simp [routingTorque, routingOmitted, routingIntruded, hne, hne_i]
    rw [ht0, hne, Finset.card_empty]
    simp only [Nat.cast_zero, zero_mul]
    exact ⟨le_rfl, le_rfl, mul_nonneg (Nat.cast_nonneg _) hε⟩

/-- At `ε = 0`, any tie-breaking top-`k` re-selection achieves exact zero torque
even when `S_resel ≠ S_flat`. -/
theorem reselect_exact_tie_zero_torque {E : Type*} [DecidableEq E]
    (U S_flat S_resel : Finset E) (s : E → ℝ)
    (hflat_sub : S_flat ⊆ U) (hresel_sub : S_resel ⊆ U)
    (hcard : S_resel.card = S_flat.card)
    (htop_f : ∀ a ∈ S_flat, ∀ b ∈ U \ S_flat, s b ≤ s a)
    (htop_r : ∀ a ∈ S_resel, ∀ b ∈ U \ S_resel, s b ≤ s a) :
    routingTorque S_flat S_resel s = 0 := by
  have hb := reselect_eps_tie_torque_bound U S_flat S_resel s 0 hflat_sub hresel_sub
    hcard le_rfl htop_f (by simpa using htop_r)
  have h0 : ((S_flat \ S_resel).card : ℝ) * 0 = 0 := by ring
  linarith [hb.1, hb.2.1, h0]

/-- Bridge from `CM-64`'s coverage hypothesis (`omitted ⊆ C`) to `CM-70` re-selection
bounds over `U := S_hier ∪ C`. -/
theorem middle_channel_reselect_bridge {E : Type*} [DecidableEq E]
    (S_flat S_hier C S_resel : Finset E) (s : E → ℝ) (ε : ℝ)
    (hcov : routingOmitted S_flat S_hier ⊆ C)
    (hresel_sub : S_resel ⊆ S_hier ∪ C)
    (hcard : S_resel.card = S_flat.card) (hε : 0 ≤ ε)
    (htop_f : ∀ a ∈ S_flat, ∀ b ∈ (S_hier ∪ C) \ S_flat, s b ≤ s a)
    (htop_r : ∀ a ∈ S_resel, ∀ b ∈ (S_hier ∪ C) \ S_resel, s b ≤ s a + ε) :
    S_flat ⊆ S_hier ∪ C ∧
    0 ≤ routingTorque S_flat S_resel s ∧
    routingTorque S_flat S_resel s ≤ (S_flat.card : ℝ) * ε := by
  have hflat_sub : S_flat ⊆ S_hier ∪ C :=
    (middle_channel_restores_zero_torque S_flat S_hier C s hcov).1
  have hb := reselect_eps_tie_torque_bound (S_hier ∪ C) S_flat S_resel s ε
    hflat_sub hresel_sub hcard hε htop_f htop_r
  exact ⟨hflat_sub, hb.1, le_trans hb.2.1 hb.2.2⟩

/-- Non-vacuous `Fin 3` tie-swap witness at `ε = 0`:
`S_resel ≠ S_flat` has exact zero `routingTorque` while `routingHeat = 8 > 0`. -/
theorem reselect_tie_swap_zero_torque_pos_heat_witness :
    let s : Fin 3 → ℝ := ![5, 4, 4]
    let S_flat : Finset (Fin 3) := {0, 1}
    let S_resel : Finset (Fin 3) := {0, 2}
    S_resel ≠ S_flat ∧
    routingTorque S_flat S_resel s = 0 ∧
    0 < routingHeat S_flat S_resel s := by
  intro s S_flat S_resel
  have hne : S_resel ≠ S_flat := by decide
  have hom : routingOmitted S_flat S_resel = {1} := by decide
  have hin : routingIntruded S_flat S_resel = {2} := by decide
  have ht : routingTorque S_flat S_resel s = 0 := by
    unfold routingTorque; rw [hom, hin]; simp [s]
  have hh : 0 < routingHeat S_flat S_resel s := by
    unfold routingHeat; rw [hom, hin]; simp [s]
  exact ⟨hne, ht, hh⟩

end LaserCortex.ConditionalMemory.AddressingBounds
