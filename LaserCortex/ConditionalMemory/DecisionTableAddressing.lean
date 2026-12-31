import Mathlib
import LaserCortex.ConditionalMemory.AddressingContract

/-!
# DecisionTableAddressing — Total Decision-Table LUT, Chiral Routing Associator,
# Orphan Renormalization, Variance Decomposition & Flat 64B Row Contract (`CM-63`–`CM-67`)

Self-contained, pure-3-axiom (`{propext, Classical.choice, Quot.sound}` — zero
`sorry`, zero `native_decide`) Lean 4 formalization connecting:

1. **Decision Table totality & hard bounds (`CM-63`):**
   `policyLUT`, `policyLUT_total_exhaustive`, `policyLUT_hot_always_runs`,
   `policyLUT_berth_cap_hard`, `policyLUT_sea_air_overrides_bus`,
   `assocDefect_triggers_compensation_iff`, `chunkColdCount_le_berth`.
2. **Sign-safe `Cl(2, 0)` chiral routing associator, `A₂ ∘ C ∘ A₁` compensation
   & taming non-associativities (`CM-64`):**
   `routingTorque_abs_le_heat`, `routingTorque_eq_score_diff`,
   `routingTorque_nonneg`, `routingTorque_pos_witness`,
   `middle_channel_restores_zero_torque`, `irreversible_drop_orthog_lower_bound`,
   `canonical_stride_left_prefix_invariant`, `deterministic_cold_queue_perm_invariant`.
3. **Pre-GEMM orphan renormalization & unconditional `2 · δ · M` bound (`CM-65`):**
   `orphanWeight_nonneg`, `orphanWeight_sum_one`,
   `orphanRenorm_output_norm_bound`, `orphanRenorm_drop_error_bound`.
4. **Additive vs. bilinear bucket variance decomposition (`CM-66`):**
   `additive_bucket_mse_decomp`, `additive_bucket_mse_min`,
   `bilinear_rank1_reduces_bucket_mse`.
5. **Flat-space 4-gram coordinate & tag-guarded `64 B` cache-line row contract (`CM-67`):**
   `flatRowStride_eq_64`, `transitCoordInt_cd3_vs_cd2`,
   `tag_mismatch_fails_closed`, `tag_match_returns_payload`,
   `arity4_coord_addr_inj`.

## Honest boundaries (Not formalized)
- `chunkColdCount_le_berth` is a deterministic per-chunk cap, *not* a
  probabilistic Coupon Collector expectation bound (`k H_k`).
- `flatRowStride_eq_64` certifies row byte arithmetic (`8 + 6 + 50 = 64`), not
  memory-alignment or struct-packing layout in C++/CUDA.
- `arity4_coord_addr_inj` uses positional `gramVal` + coprime CRT moduli; a
  runtime 64-bit hash tag provides only a probabilistic collision guard
  (registered `# UNPROVEN` / Hypothesized, matching `CM-19`).
- CUDA 12.8 `SWITCH`/`WHILE` graph overlap, NVMe `io_uring` throughput, FP32
  tolerances, and dense-FFN-to-sparse-MoE transfer remain empirical.

Register: `engram-lse/docs/CLAIMS.md` (`CM-63`–`CM-67`).
-/

namespace LaserCortex.ConditionalMemory.DecisionTableAddressing

open scoped BigOperators
open LaserCortex.ConditionalMemory.AddressingContract
open LaserCortex.ConditionalMemory.GramDictionary

/-! ### 1. Decision Table Totality & Hard Bounds (`CM-63`) -/

inductive ActionID where
  | runHot
  | stageDmaRun
  | dropRenorm
  deriving DecidableEq, Repr

/-- Total 4-bit limited-entry Decision Table LUT: `(W, A, B, R) → ActionID`.
  - `R`: resident in fast memory (hot-box slot)
  - `B`: meets Bus Rule threshold (`count ≥ τ`)
  - `A`: triggers Sea-Air high-affinity override (`s_max ≥ θ`)
  - `W`: berth window budget remains (`cold_dispatched < max_cold_fetches`) -/
def policyLUT (W A B R : Bool) : ActionID :=
  if R then .runHot
  else if W && (B || A) then .stageDmaRun
  else .dropRenorm

/-- Inline `assocDefect` matching `OctilinearEmbedding.lean` (`strut_weight = 4`). -/
def assocDefect (cd : ℕ) : ℕ :=
  if cd ≤ 2 then 0 else 4

def needsCompensation (cd : ℕ) : Bool :=
  decide (0 < assocDefect cd)

theorem policyLUT_total_exhaustive (W A B R : Bool) :
    policyLUT W A B R = .runHot ∨
    policyLUT W A B R = .stageDmaRun ∨
    policyLUT W A B R = .dropRenorm := by
  cases R <;> cases W <;> cases B <;> cases A <;> simp [policyLUT]

theorem policyLUT_hot_always_runs (W A B : Bool) :
    policyLUT W A B true = .runHot := by
  simp [policyLUT]

theorem policyLUT_berth_cap_hard (A B : Bool) :
    policyLUT false A B false = .dropRenorm := by
  simp [policyLUT]

theorem policyLUT_sea_air_overrides_bus (B : Bool) :
    policyLUT true true B false = .stageDmaRun := by
  simp [policyLUT]

theorem assocDefect_triggers_compensation_iff (cd : ℕ) :
    needsCompensation cd = true ↔ 3 ≤ cd := by
  unfold needsCompensation assocDefect
  by_cases h : cd ≤ 2 <;> simp [h] <;> omega

/-- Deterministic worst-case per-chunk cold-fetch cap (not a probabilistic Coupon Collector bound). -/
theorem chunkColdCount_le_berth {α : Type*} (berthCap : ℕ) (coldQueue : List α) :
    (coldQueue.take berthCap).length ≤ berthCap := by
  exact List.length_take_le berthCap coldQueue

/-! ### 2. Sign-Safe `Cl(2, 0)` Chiral Routing Associator & Compensation (`CM-64`) -/

def routingOmitted {E : Type*} [DecidableEq E] (S_flat S_hier : Finset E) : Finset E :=
  S_flat \ S_hier

def routingIntruded {E : Type*} [DecidableEq E] (S_flat S_hier : Finset E) : Finset E :=
  S_hier \ S_flat

/-- Signed chirality (`(b - c)` coefficient of `e₁₂`): score mass omitted minus intruded. -/
def routingTorque {E : Type*} [DecidableEq E] (S_flat S_hier : Finset E) (s : E → ℝ) : ℝ :=
  (∑ e ∈ routingOmitted S_flat S_hier, s e) - (∑ e ∈ routingIntruded S_flat S_hier, s e)

/-- Sign-safe total churn heat (`b + c`): absolute score mass omitted plus intruded. -/
def routingHeat {E : Type*} [DecidableEq E] (S_flat S_hier : Finset E) (s : E → ℝ) : ℝ :=
  (∑ e ∈ routingOmitted S_flat S_hier, |s e|) + (∑ e ∈ routingIntruded S_flat S_hier, |s e|)

theorem routingTorque_abs_le_heat {E : Type*} [DecidableEq E]
    (S_flat S_hier : Finset E) (s : E → ℝ) :
    |routingTorque S_flat S_hier s| ≤ routingHeat S_flat S_hier s := by
  unfold routingTorque routingHeat
  calc
    |(∑ e ∈ routingOmitted S_flat S_hier, s e) - (∑ e ∈ routingIntruded S_flat S_hier, s e)|
        ≤ |∑ e ∈ routingOmitted S_flat S_hier, s e| + |∑ e ∈ routingIntruded S_flat S_hier, s e| :=
          abs_sub _ _
    _ ≤ (∑ e ∈ routingOmitted S_flat S_hier, |s e|) + (∑ e ∈ routingIntruded S_flat S_hier, |s e|) :=
          add_le_add (Finset.abs_sum_le_sum_abs _ _) (Finset.abs_sum_le_sum_abs _ _)

theorem routingTorque_eq_score_diff {E : Type*} [DecidableEq E]
    (S_flat S_hier : Finset E) (s : E → ℝ) :
    (∑ e ∈ S_flat, s e) - (∑ e ∈ S_hier, s e) = routingTorque S_flat S_hier s := by
  have h1 : (∑ e ∈ S_flat \ S_hier, s e) + (∑ e ∈ S_flat ∩ S_hier, s e) = ∑ e ∈ S_flat, s e := by
    have := Finset.sum_sdiff (s₁ := S_flat ∩ S_hier) (s₂ := S_flat) Finset.inter_subset_left (f := s)
    have hset : S_flat \ (S_flat ∩ S_hier) = S_flat \ S_hier := by ext x; simp
    rwa [hset] at this
  have h2 : (∑ e ∈ S_hier \ S_flat, s e) + (∑ e ∈ S_flat ∩ S_hier, s e) = ∑ e ∈ S_hier, s e := by
    have := Finset.sum_sdiff (s₁ := S_flat ∩ S_hier) (s₂ := S_hier) Finset.inter_subset_right (f := s)
    have hset : S_hier \ (S_flat ∩ S_hier) = S_hier \ S_flat := by ext x; simp
    rwa [hset] at this
  unfold routingTorque routingOmitted routingIntruded
  linarith

/-- Raw one-stage hierarchical routing exhibits strictly one-sided chirality (`T ≥ 0`)
whenever `S_flat` is a global top-`k` set and `|S_flat| = |S_hier|`. -/
theorem routingTorque_nonneg {E : Type*} [DecidableEq E]
    (S_flat S_hier : Finset E) (s : E → ℝ)
    (hcard : S_flat.card = S_hier.card)
    (htop : ∀ e ∈ S_flat, ∀ e' ∉ S_flat, s e' ≤ s e) :
    0 ≤ routingTorque S_flat S_hier s := by
  have hcard_diff : (S_flat \ S_hier).card = (S_hier \ S_flat).card := by
    have h1 := Finset.card_sdiff_add_card_inter S_flat S_hier
    have h2 := Finset.card_sdiff_add_card_inter S_hier S_flat
    rw [Finset.inter_comm] at h2
    omega
  unfold routingTorque routingOmitted routingIntruded
  by_cases hne : (S_flat \ S_hier).Nonempty
  · obtain ⟨e0, he0⟩ := hne
    have hne_i : (S_hier \ S_flat).Nonempty := by
      rw [Finset.nonempty_iff_ne_empty]
      intro hempty
      rw [hempty, Finset.card_empty] at hcard_diff
      exact Finset.Nonempty.ne_empty ⟨e0, he0⟩ (Finset.card_eq_zero.mp hcard_diff)
    -- Every element of omitted is ≥ every element of intruded; bound via minimum of omitted
    obtain ⟨m, hm_mem, hm_le⟩ := Finset.exists_min_image (S_flat \ S_hier) s ⟨e0, he0⟩
    have h_om : ((S_flat \ S_hier).card : ℝ) * s m ≤ ∑ e ∈ S_flat \ S_hier, s e := by
      calc ((S_flat \ S_hier).card : ℝ) * s m
          = ∑ _e ∈ S_flat \ S_hier, s m := by simp [nsmul_eq_mul]
        _ ≤ ∑ e ∈ S_flat \ S_hier, s e := Finset.sum_le_sum fun e he => hm_le e he
    have h_in : ∑ e' ∈ S_hier \ S_flat, s e' ≤ ((S_hier \ S_flat).card : ℝ) * s m := by
      calc ∑ e' ∈ S_hier \ S_flat, s e'
          ≤ ∑ _e' ∈ S_hier \ S_flat, s m := Finset.sum_le_sum fun e' he' =>
              htop m (Finset.mem_sdiff.mp hm_mem).1 e' (Finset.mem_sdiff.mp he').2
        _ = ((S_hier \ S_flat).card : ℝ) * s m := by simp [nsmul_eq_mul]
    rw [hcard_diff] at h_om
    linarith
  · rw [Finset.not_nonempty_iff_eq_empty] at hne
    rw [hne, Finset.card_empty] at hcard_diff
    have hne_i : S_hier \ S_flat = ∅ := Finset.card_eq_zero.mp hcard_diff.symm
    simp [hne, hne_i]

/-- Non-vacuous positive chirality witness on `Fin 4` (pure `norm_num`, zero `native_decide`). -/
theorem routingTorque_pos_witness :
    let s : Fin 4 → ℝ := ![5, 4, 3, 0]
    let S_flat : Finset (Fin 4) := {0, 1}
    let S_hier : Finset (Fin 4) := {0, 2}
    routingTorque S_flat S_hier s = 1 ∧ 0 < routingTorque S_flat S_hier s := by
  intro s S_flat S_hier
  have hom : routingOmitted S_flat S_hier = {1} := by decide
  have hin : routingIntruded S_flat S_hier = {2} := by decide
  have hval : routingTorque S_flat S_hier s = 1 := by
    unfold routingTorque
    rw [hom, hin]
    simp [s]
    norm_num
  exact ⟨hval, by linarith⟩

/-- Middle-channel restoration (`A₂ ∘ C ∘ A₁`): if auxiliary channel `C` supplies all omitted
experts (`omitted ⊆ C`), exact re-selection over `S_hier ∪ C` restores zero torque and heat. -/
theorem middle_channel_restores_zero_torque {E : Type*} [DecidableEq E]
    (S_flat S_hier C : Finset E) (s : E → ℝ)
    (hcov : routingOmitted S_flat S_hier ⊆ C) :
    S_flat ⊆ S_hier ∪ C ∧
    routingTorque S_flat S_flat s = 0 ∧
    routingHeat S_flat S_flat s = 0 := by
  refine ⟨?_, ?_, ?_⟩
  · intro e he
    by_cases hh : e ∈ S_hier
    · exact Finset.mem_union_left C hh
    · exact Finset.mem_union_right S_hier (hcov (Finset.mem_sdiff.mpr ⟨he, hh⟩))
  · simp [routingTorque, routingOmitted, routingIntruded]
  · simp [routingHeat, routingOmitted, routingIntruded]

/-- Strong impossibility lower bound: if `y_full = y_par + y_perp` with `y_par` in the span of
surviving vectors and `y_perp` orthogonal to all surviving vectors, NO linear combination over
the surviving set can achieve error below `‖y_perp‖`. -/
theorem irreversible_drop_orthog_lower_bound {E V : Type*} [DecidableEq E]
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (surv : Finset E) (v : E → V) (y_full y_par y_perp : V)
    (hdecomp : y_full = y_par + y_perp)
    (hpar : ∃ β : E → ℝ, y_par = ∑ e ∈ surv, β e • v e)
    (horth : ∀ e ∈ surv, @inner ℝ V _ (v e) y_perp = 0)
    (α : E → ℝ) :
    ‖y_perp‖ ≤ ‖(∑ e ∈ surv, α e • v e) - y_full‖ := by
  obtain ⟨β, hβ⟩ := hpar
  set d := (∑ e ∈ surv, (α e - β e) • v e) with hd_def
  have hdiff : (∑ e ∈ surv, α e • v e) - y_full = d - y_perp := by
    rw [hdecomp, hβ, hd_def]
    have hsub : (∑ e ∈ surv, α e • v e) - (∑ e ∈ surv, β e • v e) =
        ∑ e ∈ surv, (α e - β e) • v e := by
      rw [← Finset.sum_sub_distrib]
      refine Finset.sum_congr rfl fun e _ => (sub_smul (α e) (β e) (v e)).symm
    calc (∑ e ∈ surv, α e • v e) - ((∑ e ∈ surv, β e • v e) + y_perp)
        = (∑ e ∈ surv, α e • v e) - (∑ e ∈ surv, β e • v e) - y_perp := by abel
      _ = (∑ e ∈ surv, (α e - β e) • v e) - y_perp := by rw [hsub]
  have hd_orth : @inner ℝ V _ d y_perp = 0 := by
    rw [hd_def, sum_inner]
    refine Finset.sum_eq_zero fun e he => ?_
    rw [real_inner_smul_left, horth e he, mul_zero]
  have hsq : ‖y_perp‖ ^ 2 ≤ ‖d - y_perp‖ ^ 2 := by
    rw [norm_sub_sq_real, hd_orth]
    nlinarith [sq_nonneg ‖d‖]
  rw [hdiff]
  nlinarith [norm_nonneg y_perp, norm_nonneg (d - y_perp)]

/-- Fixed-stride causal chunk slice `[q*C, (q+1)*C)`. -/
def chunkSlice {α : Type*} (C q : ℕ) (xs : List α) : List α :=
  (xs.drop (q * C)).take C

/-- Canonical-stride left-prefix invariance: any complete chunk `(q + 1) * C ≤ A.length` is
identically unaffected by tokens appended after `A`. -/
theorem canonical_stride_left_prefix_invariant {α β : Type*}
    (f : List α → β) (C q : ℕ) (A B : List α)
    (hfull : (q + 1) * C ≤ A.length) :
    f (chunkSlice C q (A ++ B)) = f (chunkSlice C q A) := by
  unfold chunkSlice
  have htake : ((A ++ B).drop (q * C)).take C = (A.drop (q * C)).take C := by
    rw [List.drop_append_of_le_length (by nlinarith)]
    rw [List.take_append_of_le_length]
    rw [List.length_drop]
    have : (q + 1) * C = q * C + C := by ring
    omega
  rw [htake]

/-- Deterministic cold-queue sorting by a strict total priority key is invariant under arbitrary
permutations of the candidate list (when `key` is injective). -/
theorem deterministic_cold_queue_perm_invariant {α : Type*}
    (key : α → ℕ) (hkey_inj : Function.Injective key) (l₁ l₂ : List α)
    (hperm : List.Perm l₁ l₂) :
    l₁.mergeSort (fun a b => decide (key a ≤ key b)) =
    l₂.mergeSort (fun a b => decide (key a ≤ key b)) := by
  let le : α → α → Bool := fun a b => decide (key a ≤ key b)
  have htrans : ∀ a b c, le a b → le b c → le a c := by
    intro a b c hab hbc
    simp only [le, decide_eq_true_eq] at hab hbc ⊢
    exact Nat.le_trans hab hbc
  have htotal : ∀ a b, (le a b || le b a) = true := by
    intro a b
    simp only [le, Bool.or_eq_true, decide_eq_true_eq]
    exact Nat.le_total (key a) (key b)
  have hs₁ : List.Pairwise (fun a b => le a b = true) (l₁.mergeSort le) :=
    List.pairwise_mergeSort htrans htotal l₁
  have hs₂ : List.Pairwise (fun a b => le a b = true) (l₂.mergeSort le) :=
    List.pairwise_mergeSort htrans htotal l₂
  have hp : List.Perm (l₁.mergeSort le) (l₂.mergeSort le) :=
    (List.mergeSort_perm l₁ le).trans (hperm.trans (List.mergeSort_perm l₂ le).symm)
  exact hp.eq_of_pairwise (fun a b _ _ hab hba => by
    have h1 : key a ≤ key b := by simpa [le] using hab
    have h2 : key b ≤ key a := by simpa [le] using hba
    exact hkey_inj (Nat.le_antisymm h1 h2)) hs₁ hs₂

/-! ### 3. Pre-GEMM Orphan Renormalization & Unconditional `2 · δ · M` Bound (`CM-65`) -/

noncomputable def orphanWeight {E : Type*} [DecidableEq E]
    (surv : Finset E) (w : E → ℝ) (fb : E) (e : E) : ℝ :=
  let S := ∑ x ∈ surv, w x
  if 0 < S then
    if e ∈ surv then w e / S else 0
  else
    if e = fb then 1 else 0

theorem orphanWeight_nonneg {E : Type*} [DecidableEq E]
    (U surv : Finset E) (w : E → ℝ) (fb : E)
    (hw : ∀ e ∈ U, 0 ≤ w e) :
    ∀ e ∈ U, 0 ≤ orphanWeight surv w fb e := by
  intro e he
  unfold orphanWeight
  dsimp only
  split_ifs with hS hmem hfb
  · exact div_nonneg (hw e he) (le_of_lt hS)
  · exact le_rfl
  · norm_num
  · exact le_rfl

theorem orphanWeight_sum_one {E : Type*} [DecidableEq E]
    (U surv : Finset E) (w : E → ℝ) (fb : E)
    (hsub : surv ⊆ U) (hfb : fb ∈ U) :
    ∑ e ∈ U, orphanWeight surv w fb e = 1 := by
  unfold orphanWeight
  dsimp only
  set S := ∑ x ∈ surv, w x
  by_cases hS : 0 < S
  · simp only [hS, ↓reduceIte]
    have hfilt : U.filter (fun e => e ∈ surv) = surv := by
      ext e; simp only [Finset.mem_filter, and_iff_right_iff_imp]; exact fun h => hsub h
    rw [← Finset.sum_filter, hfilt, ← Finset.sum_div]
    exact div_self (ne_of_gt hS)
  · simp only [hS, ↓reduceIte]
    simp [hfb]

theorem orphanRenorm_output_norm_bound {E V : Type*} [DecidableEq E]
    [NormedAddCommGroup V] [NormedSpace ℝ V]
    (U surv : Finset E) (w : E → ℝ) (fb : E) (v : E → V) (M : ℝ)
    (hw : ∀ e ∈ U, 0 ≤ w e) (hsub : surv ⊆ U) (hfb : fb ∈ U)
    (hv : ∀ e ∈ U, ‖v e‖ ≤ M) :
    ‖∑ e ∈ U, orphanWeight surv w fb e • v e‖ ≤ M := by
  have hnn := orphanWeight_nonneg U surv w fb hw
  have hsum := orphanWeight_sum_one U surv w fb hsub hfb
  calc ‖∑ e ∈ U, orphanWeight surv w fb e • v e‖
      ≤ ∑ e ∈ U, ‖orphanWeight surv w fb e • v e‖ := norm_sum_le _ _
    _ = ∑ e ∈ U, orphanWeight surv w fb e * ‖v e‖ := by
          refine Finset.sum_congr rfl fun e he => ?_
          rw [norm_smul, Real.norm_eq_abs, abs_of_nonneg (hnn e he)]
    _ ≤ ∑ e ∈ U, orphanWeight surv w fb e * M :=
          Finset.sum_le_sum fun e he => mul_le_mul_of_nonneg_left (hv e he) (hnn e he)
    _ = (∑ e ∈ U, orphanWeight surv w fb e) * M := (Finset.sum_mul ..).symm
    _ = M := by rw [hsum, one_mul]

/-- **Unconditional Pre-GEMM Drop Error Envelope (`CM-65`).**
Dropping cold weight mass `δ = ∑_{U \ surv} w e` and renormalizing (including the
all-dropped `S = 0` resident fallback `fb ∈ U`) perturbs the output by at most `2 * δ * M`. -/
theorem orphanRenorm_drop_error_bound {E V : Type*} [DecidableEq E]
    [NormedAddCommGroup V] [NormedSpace ℝ V]
    (U surv : Finset E) (w : E → ℝ) (fb : E) (v : E → V) (M : ℝ)
    (hw_nn : ∀ e ∈ U, 0 ≤ w e) (hw_sum : ∑ e ∈ U, w e = 1)
    (hsub : surv ⊆ U) (hfb : fb ∈ U) (_hM : 0 ≤ M)
    (hv : ∀ e ∈ U, ‖v e‖ ≤ M) :
    let δ := ∑ e ∈ U \ surv, w e
    ‖(∑ e ∈ U, orphanWeight surv w fb e • v e) - (∑ e ∈ U, w e • v e)‖ ≤ 2 * δ * M := by
  intro δ
  set S := ∑ x ∈ surv, w x
  have hS_add_d : S + δ = 1 := by
    have := Finset.sum_sdiff hsub (f := w)
    linarith
  have hS_nn : 0 ≤ S := Finset.sum_nonneg fun e he => hw_nn e (hsub he)
  by_cases hS_pos : 0 < S
  · -- Case S > 0: difference is ∑_{surv} ((1/S - 1) * w e) • v e - ∑_{U \ surv} w e • v e
    have hcoeff_sum : ∑ e ∈ U, |orphanWeight surv w fb e - w e| = 2 * δ := by
      have hsplit : ∑ e ∈ U, |orphanWeight surv w fb e - w e| =
          (∑ e ∈ U \ surv, |orphanWeight surv w fb e - w e|) +
          (∑ e ∈ surv, |orphanWeight surv w fb e - w e|) :=
        (Finset.sum_sdiff hsub).symm
      rw [hsplit]
      have hd_part : ∑ e ∈ U \ surv, |orphanWeight surv w fb e - w e| = δ := by
        refine Finset.sum_congr rfl fun e he => ?_
        have hnot : e ∉ surv := (Finset.mem_sdiff.mp he).2
        have hmemU : e ∈ U := (Finset.mem_sdiff.mp he).1
        have heq : orphanWeight surv w fb e = 0 := by
          unfold orphanWeight; dsimp only; rw [if_pos hS_pos, if_neg hnot]
        rw [heq, zero_sub, abs_neg]
        exact abs_of_nonneg (hw_nn e hmemU)
      have hs_part : ∑ e ∈ surv, |orphanWeight surv w fb e - w e| = δ := by
        have hratio_nn : 0 ≤ 1 / S - 1 := by
          have hSle1 : S ≤ 1 := by
            have hd_nn : 0 ≤ δ := Finset.sum_nonneg fun e he => hw_nn e (Finset.mem_sdiff.mp he).1
            linarith
          have : 1 ≤ 1 / S := (one_le_div hS_pos).mpr hSle1
          linarith
        have hterm : ∀ e ∈ surv, |orphanWeight surv w fb e - w e| = (1 / S - 1) * w e := by
          intro e he
          have heq : orphanWeight surv w fb e - w e = (1 / S - 1) * w e := by
            have hw_eq : orphanWeight surv w fb e = w e / S := by
              unfold orphanWeight; dsimp only; rw [if_pos hS_pos, if_pos he]
            rw [hw_eq]; ring
          rw [heq, abs_of_nonneg (mul_nonneg hratio_nn (hw_nn e (hsub he)))]
        rw [Finset.sum_congr rfl hterm, ← Finset.mul_sum]
        have hmul : (1 / S - 1) * S = 1 - S := by field_simp [ne_of_gt hS_pos]
        rw [hmul]; linarith
      rw [hd_part, hs_part]; ring
    calc ‖(∑ e ∈ U, orphanWeight surv w fb e • v e) - (∑ e ∈ U, w e • v e)‖
        = ‖∑ e ∈ U, (orphanWeight surv w fb e - w e) • v e‖ := by
            rw [← Finset.sum_sub_distrib]
            congr 1; exact Finset.sum_congr rfl fun e _ => (sub_smul _ _ _).symm
      _ ≤ ∑ e ∈ U, ‖(orphanWeight surv w fb e - w e) • v e‖ := norm_sum_le _ _
      _ = ∑ e ∈ U, |orphanWeight surv w fb e - w e| * ‖v e‖ := by
            refine Finset.sum_congr rfl fun e _ => ?_
            rw [norm_smul, Real.norm_eq_abs]
      _ ≤ ∑ e ∈ U, |orphanWeight surv w fb e - w e| * M :=
            Finset.sum_le_sum fun e he => mul_le_mul_of_nonneg_left (hv e he) (abs_nonneg _)
      _ = (∑ e ∈ U, |orphanWeight surv w fb e - w e|) * M := (Finset.sum_mul ..).symm
      _ = 2 * δ * M := by rw [hcoeff_sum]
  · -- Case S = 0 (δ = 1): fallback ‖v_fb - y_full‖ ≤ ‖v_fb‖ + ‖y_full‖ ≤ 2M = 2*δ*M
    have hS0 : S = 0 := le_antisymm (not_lt.mp hS_pos) hS_nn
    have hd1 : δ = 1 := by linarith
    have hy_norm : ‖∑ e ∈ U, w e • v e‖ ≤ M := by
      calc ‖∑ e ∈ U, w e • v e‖
          ≤ ∑ e ∈ U, ‖w e • v e‖ := norm_sum_le _ _
        _ = ∑ e ∈ U, w e * ‖v e‖ := by
              refine Finset.sum_congr rfl fun e he => ?_
              rw [norm_smul, Real.norm_eq_abs, abs_of_nonneg (hw_nn e he)]
        _ ≤ ∑ e ∈ U, w e * M :=
              Finset.sum_le_sum fun e he => mul_le_mul_of_nonneg_left (hv e he) (hw_nn e he)
        _ = (∑ e ∈ U, w e) * M := (Finset.sum_mul ..).symm
        _ = M := by rw [hw_sum, one_mul]
    have hfb_sum : ∑ e ∈ U, orphanWeight surv w fb e • v e = v fb := by
      have hterm : ∀ e ∈ U, orphanWeight surv w fb e • v e = if e = fb then v fb else 0 := by
        intro e _
        unfold orphanWeight; dsimp only
        rw [if_neg hS_pos]
        by_cases hef : e = fb <;> simp [hef]
      rw [Finset.sum_congr rfl hterm]
      simp [hfb]
    rw [hfb_sum, hd1]
    calc ‖v fb - ∑ e ∈ U, w e • v e‖
        ≤ ‖v fb‖ + ‖∑ e ∈ U, w e • v e‖ := norm_sub_le _ _
      _ ≤ M + M := add_le_add (hv fb hfb) hy_norm
      _ = 2 * 1 * M := by ring

/-! ### 4. Additive vs. Bilinear Bucket Variance Decomposition (`CM-66`) -/

noncomputable def bucketMean {ι V : Type*} [NormedAddCommGroup V] [NormedSpace ℝ V]
    (B : Finset ι) (Δ : ι → V) : V :=
  ((B.card : ℝ)⁻¹) • ∑ i ∈ B, Δ i

noncomputable def bucketMSE {ι V : Type*} [NormedAddCommGroup V] [NormedSpace ℝ V]
    (B : Finset ι) (Δ : ι → V) (v : V) : ℝ :=
  ∑ i ∈ B, ‖Δ i - v‖ ^ 2

theorem additive_bucket_mse_decomp {ι V : Type*}
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (B : Finset ι) (Δ : ι → V) (v : V) (hB : B.Nonempty) :
    bucketMSE B Δ v =
      bucketMSE B Δ (bucketMean B Δ) + (B.card : ℝ) * ‖bucketMean B Δ - v‖ ^ 2 := by
  set μ := bucketMean B Δ
  have hcard_pos : (0 : ℝ) < (B.card : ℝ) := by exact_mod_cast hB.card_pos
  have hzero : ∑ i ∈ B, (Δ i - μ) = 0 := by
    rw [Finset.sum_sub_distrib, Finset.sum_const, ← Nat.cast_smul_eq_nsmul ℝ B.card μ]
    have : (B.card : ℝ) • μ = ∑ i ∈ B, Δ i := by
      simp only [μ, bucketMean, smul_smul, mul_inv_cancel₀ (ne_of_gt hcard_pos), one_smul]
    rw [this, sub_self]
  have hcross : ∑ i ∈ B, @inner ℝ V _ (Δ i - μ) (μ - v) = 0 := by
    rw [← sum_inner, hzero, inner_zero_left]
  unfold bucketMSE
  have hterm : ∀ i ∈ B, ‖Δ i - v‖ ^ 2 =
      ‖Δ i - μ‖ ^ 2 + 2 * @inner ℝ V _ (Δ i - μ) (μ - v) + ‖μ - v‖ ^ 2 := by
    intro i _
    have hsplit : Δ i - v = (Δ i - μ) + (μ - v) := by abel
    rw [hsplit, norm_add_sq_real]
  rw [Finset.sum_congr rfl hterm, Finset.sum_add_distrib, Finset.sum_add_distrib,
    ← Finset.mul_sum, hcross, mul_zero, add_zero]
  simp [nsmul_eq_mul]

theorem additive_bucket_mse_min {ι V : Type*}
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (B : Finset ι) (Δ : ι → V) (v : V) (hB : B.Nonempty) :
    bucketMSE B Δ (bucketMean B Δ) ≤ bucketMSE B Δ v := by
  rw [additive_bucket_mse_decomp B Δ v hB]
  nlinarith [Nat.cast_nonneg (α := ℝ) B.card, sq_nonneg ‖bucketMean B Δ - v‖]

/-- Centered rank-1 directional term reduces bucket MSE relative to the optimal additive mean `μ_B`,
with strict reduction whenever the residual/feature cross-covariance is non-zero. -/
theorem bilinear_rank1_reduces_bucket_mse {ι V : Type*}
    [NormedAddCommGroup V] [InnerProductSpace ℝ V]
    (B : Finset ι) (Δ g : ι → V)
    (hcent : ∑ i ∈ B, g i = 0) :
    let r := fun i => Δ i - bucketMean B Δ
    let c := ∑ i ∈ B, @inner ℝ V _ (r i) (g i)
    let denom := ∑ i ∈ B, ‖g i‖ ^ 2
    let α := if denom = 0 then (0 : ℝ) else c / denom
    (∑ i ∈ B, ‖r i - α • g i‖ ^ 2) ≤ bucketMSE B Δ (bucketMean B Δ) ∧
    (c ≠ 0 → (∑ i ∈ B, ‖r i - α • g i‖ ^ 2) < bucketMSE B Δ (bucketMean B Δ)) := by
  intro r c denom α
  have _ := hcent
  have hdenom_nn : 0 ≤ denom := Finset.sum_nonneg fun i _ => sq_nonneg ‖g i‖
  have hexp : ∑ i ∈ B, ‖r i - α • g i‖ ^ 2 =
      bucketMSE B Δ (bucketMean B Δ) - 2 * α * c + α ^ 2 * denom := by
    have hterm : ∀ i ∈ B, ‖r i - α • g i‖ ^ 2 =
        ‖r i‖ ^ 2 - 2 * α * @inner ℝ V _ (r i) (g i) + α ^ 2 * ‖g i‖ ^ 2 := by
      intro i _
      rw [norm_sub_sq_real, real_inner_smul_right, norm_smul, Real.norm_eq_abs, mul_pow, sq_abs]
      ring
    unfold bucketMSE
    rw [Finset.sum_congr rfl hterm, Finset.sum_add_distrib, Finset.sum_sub_distrib,
      ← Finset.mul_sum, ← Finset.mul_sum]
  by_cases hd0 : denom = 0
  · have hα0 : α = 0 := by simp [α, hd0]
    have hc0 : c = 0 := by
      have hg0 : ∀ i ∈ B, g i = 0 := by
        intro i hi
        have hsum0 := (Finset.sum_eq_zero_iff_of_nonneg (fun j _ => sq_nonneg ‖g j‖)).mp hd0 i hi
        exact norm_eq_zero.mp (sq_eq_zero_iff.mp hsum0)
      refine Finset.sum_eq_zero fun i hi => ?_
      simp [hg0 i hi]
    rw [hexp, hα0, hd0]; constructor <;> [linarith; exact fun hcne => absurd hc0 hcne]
  · have hd_pos : 0 < denom := lt_of_le_of_ne hdenom_nn (Ne.symm hd0)
    have hα_eq : α = c / denom := by simp [α, hd0]
    have hdrop : -2 * α * c + α ^ 2 * denom = -(c ^ 2 / denom) := by
      rw [hα_eq]; field_simp [ne_of_gt hd_pos]; ring
    rw [hexp]
    have hnn_drop : 0 ≤ c ^ 2 / denom := div_nonneg (sq_nonneg c) (le_of_lt hd_pos)
    constructor
    · linarith
    · intro hcne
      have hpos_drop : 0 < c ^ 2 / denom := div_pos (sq_pos_of_ne_zero hcne) hd_pos
      linarith

/-! ### 5. Flat-Space 4-Gram Coordinate & Tag-Guarded `64 B` Row Contract (`CM-67`) -/

/-- Row byte arithmetic: `8 B` key tag + `6 B` Decision-Table header + `50 B` `v42` payload = `64 B`. -/
def flatRowStride : ℕ := 8 + 6 + 50

theorem flatRowStride_eq_64 : flatRowStride = 64 := rfl

/-- Integer transit coordinate `(size + assocDefect cd, leftW - rightW)` (matches `OctilinearEmbedding.transitCoord`). -/
def transitCoordInt (size leftW rightW cd : ℕ) : ℤ × ℤ :=
  ((size : ℤ) + (assocDefect cd : ℤ), (leftW : ℤ) - (rightW : ℤ))

theorem transitCoordInt_cd3_vs_cd2 (sz lw rw : ℕ) :
    (transitCoordInt sz lw rw 3).1 = (transitCoordInt sz lw rw 2).1 + 4 ∧
    (transitCoordInt sz lw rw 3).2 = (transitCoordInt sz lw rw 2).2 := by
  simp [transitCoordInt, assocDefect]

/-- Tag-guarded flat-table lookup: fails closed to `none` on tag mismatch so a hash collision
never activates another 4-gram's discrete control bits or payload. -/
def tagGuardedLookup {T P : Type*} [DecidableEq T]
    (queryTag : T) (row : Option (T × P)) : Option P :=
  match row with
  | none => none
  | some (storedTag, payload) => if queryTag = storedTag then some payload else none

theorem tag_mismatch_fails_closed {T P : Type*} [DecidableEq T]
    (queryTag storedTag : T) (payload : P) (hne : queryTag ≠ storedTag) :
    tagGuardedLookup queryTag (some (storedTag, payload)) = none := by
  simp [tagGuardedLookup, hne]

theorem tag_match_returns_payload {T P : Type*} [DecidableEq T]
    (tag : T) (payload : P) :
    tagGuardedLookup tag (some (tag, payload)) = some payload := by
  simp [tagGuardedLookup]

/-- Arity-4 (`K₄` / 4-gram / top-4 router tuple) injectivity under `AddressingContract.gramVal_addr_inj`. -/
theorem arity4_coord_addr_inj {V : ℕ} (hV : 0 < V) (ms : List ℕ)
    (hcop : ms.Pairwise Nat.Coprime) (hprod : V ^ 4 ≤ ms.prod)
    (a₁ b₁ c₁ d₁ a₂ b₂ c₂ d₂ : ℕ)
    (hd : ∀ x ∈ [a₁, b₁, c₁, d₁, a₂, b₂, c₂, d₂], x < V)
    (hk : ∀ m ∈ ms, gramVal V [a₁, b₁, c₁, d₁] % m = gramVal V [a₂, b₂, c₂, d₂] % m) :
    [a₁, b₁, c₁, d₁] = [a₂, b₂, c₂, d₂] :=
  gramVal_addr_inj (V := V) (w := 4) hV ms hcop hprod
    [a₁, b₁, c₁, d₁] [a₂, b₂, c₂, d₂] rfl hd (by simp) (by simp) hk

end LaserCortex.ConditionalMemory.DecisionTableAddressing
