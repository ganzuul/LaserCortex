import Mathlib
import LaserCortex.ConditionalMemory.PentagonatorExpert

/-!
# LseKernel — structural model of the shipping Triton LSE kernel

Track A (A2/A3) abstraction lifting. This module describes the *algorithm* in
`pleio/lse_triton.py` as exact-real structural semantics. The executable
observation table is `ple-io/experiments/kernel_spec_observation.py`; the
as-built contract is `ple-io/docs/KERNEL-SPEC.md`.

The model deliberately excludes IEEE/fp32/fp8 arithmetic, Triton compilation,
non-finite input policy, eager hysteresis, and backward/autograd. Hardware
rounding remains in the empirical η contract. The theorems below are a
certificate of authenticity for this structural description, not a certificate
of model quality or hardware parity.

Design points:

* `nextPow2` models the launch column width. For valid `E ≥ 1`, `hasColPad E`
  is precisely strict launch widening.
* Column padding is structural: a non-power-of-two width gives an extended-real
  row range `⊤`, so UNIFORM cannot fire. This is a sentinel/control-flow model,
  not a floating-point model.
* Runner-up gaps force ties to zero, use finite `max - runner` for a unique
  maximum, and use `⊤` only for the no-runner `E = 1` case.
* Partial row tiles are represented by an `active` predicate; tile reductions
  range over active rows, matching the kernel's row-mask neutralization.
* The actual MAX classifier is connected to `lse_max_regime_bound` through
  `tile_max_lse_bound`.

UNIFORM error, fp32 accumulation, and eager/kernel parity remain outside this
module.
-/

namespace LaserCortex.ConditionalMemory.LseKernel

open LaserCortex.ConditionalMemory.PentagonatorExpert

/-! ### Launch shape and row statistics -/

/-- Smallest power of two at least `n`, for the kernel's valid `n ≥ 1`. -/
def nextPow2 (n : ℕ) : ℕ :=
  if n ≤ 1 then 1 else 2 ^ (Nat.log2 (n - 1) + 1)

/-- The launch has padded columns exactly when its width is not `E`. -/
def hasColPad (E : ℕ) : Prop := nextPow2 E ≠ E

/-- Maximum over a nonempty row. -/
noncomputable def rowMax {E : ℕ} (x : Fin E → ℝ) (hE : 0 < E) : ℝ := by
  classical
  haveI : Nonempty (Fin E) := ⟨⟨0, hE⟩⟩
  exact (Finset.univ.image x).max' (Finset.image_nonempty.mpr Finset.univ_nonempty)

/-- Minimum over a nonempty row. -/
noncomputable def rowMin {E : ℕ} (x : Fin E → ℝ) (hE : 0 < E) : ℝ := by
  classical
  haveI : Nonempty (Fin E) := ⟨⟨0, hE⟩⟩
  exact (Finset.univ.image x).min' (Finset.image_nonempty.mpr Finset.univ_nonempty)

/-- Real range over valid columns. -/
noncomputable def rowRange {E : ℕ} (x : Fin E → ℝ) (hE : 0 < E) : ℝ :=
  rowMax x hE - rowMin x hE

/-- As-built range: column padding makes the kernel's row minimum `−∞`, hence
its range is `⊤`. No IEEE arithmetic is being modeled here. -/
noncomputable def rowRangeAsBuilt {E : ℕ} (x : Fin E → ℝ) (hE : 0 < E) : WithTop ℝ :=
  if nextPow2 E = E then (rowRange x hE : WithTop ℝ) else ⊤

/-- Number of columns attaining the row maximum. -/
noncomputable def countMax {E : ℕ} (x : Fin E → ℝ) (hE : 0 < E) : ℕ := by
  classical
  exact (Finset.univ.filter (fun j => x j = rowMax x hE)).card

/-- Runner-up value: `some r` is the second-largest value with multiplicity;
`none` means that no runner-up exists (`E = 1`). -/
noncomputable def runnerUp {E : ℕ} (x : Fin E → ℝ) (hE : 0 < E) : Option ℝ := by
  classical
  exact
    let m := rowMax x hE
    if hties : 1 < countMax x hE then
      (some m : Option ℝ)
    else
      let below := (Finset.univ.filter (fun j => x j ≠ m)).image x
      if h : below.Nonempty then
        (some (below.max' h) : Option ℝ)
      else
        (none : Option ℝ)

/-- Ties give gap `0`; a unique maximum gives `max - runnerUp`; `E = 1` gives
`⊤` because there is no runner-up. -/
noncomputable def rowGap {E : ℕ} (x : Fin E → ℝ) (hE : 0 < E) : WithTop ℝ :=
  match runnerUp x hE with
  | none => ⊤
  | some r => (rowMax x hE - r : WithTop ℝ)

/-- A finite family of rows. -/
def Tile (B E : ℕ) := Fin B → Fin E → ℝ

/-- Minimum gap over active rows. Inactive rows are neutral, as in the
kernel's `rmask`-guarded `+∞` fill for the tile MIN. -/
noncomputable def tileMinGap {B E : ℕ} (rows : Tile B E) (active : Fin B → Prop)
    (hact : ∃ i, active i) (hE : 0 < E) : WithTop ℝ := by
  classical
  let idx : Finset (Fin B) := Finset.univ.filter (fun i => active i)
  have hidx : idx.Nonempty := by
    rcases hact with ⟨i, hi⟩
    exact ⟨i, by simp [idx, hi]⟩
  exact (idx.image (fun i => rowGap (rows i) hE)).min' (Finset.image_nonempty.mpr hidx)

/-- Maximum as-built range over active rows. Inactive rows are excluded, as in
the kernel's `rmask`-guarded `−∞` fill for the tile MAX. -/
noncomputable def tileMaxRange {B E : ℕ} (rows : Tile B E) (active : Fin B → Prop)
    (hact : ∃ i, active i) (hE : 0 < E) : WithTop ℝ := by
  classical
  let idx : Finset (Fin B) := Finset.univ.filter (fun i => active i)
  have hidx : idx.Nonempty := by
    rcases hact with ⟨i, hi⟩
    exact ⟨i, by simp [idx, hi]⟩
  exact (idx.image (fun i => rowRangeAsBuilt (rows i) hE)).max' (Finset.image_nonempty.mpr hidx)

/-- Branch codes matching the kernel: 0 = MAX, 1 = UNIFORM, 2 = FULL. -/
def Branch := Fin 3
def Branch.max : Branch := ⟨0, by decide⟩
def Branch.uniform : Branch := ⟨1, by decide⟩
def Branch.full : Branch := ⟨2, by decide⟩

lemma branch_max_ne_uniform : Branch.max ≠ Branch.uniform := by
  intro h
  have hval := congrArg Fin.val h
  norm_num [Branch.max, Branch.uniform] at hval

lemma branch_full_ne_uniform : Branch.full ≠ Branch.uniform := by
  intro h
  have hval := congrArg Fin.val h
  norm_num [Branch.full, Branch.uniform] at hval

lemma branch_uniform_ne_max : Branch.uniform ≠ Branch.max := by
  intro h
  have hval := congrArg Fin.val h
  norm_num [Branch.uniform, Branch.max] at hval

lemma branch_full_ne_max : Branch.full ≠ Branch.max := by
  intro h
  have hval := congrArg Fin.val h
  norm_num [Branch.full, Branch.max] at hval

/-- Actual branch order: strict MAX test, then strict UNIFORM test, then FULL. -/
noncomputable def tileBranch {B E : ℕ} (rows : Tile B E) (active : Fin B → Prop)
    (hact : ∃ i, active i) (hE : 0 < E) (cutoff ε : ℝ) : Branch :=
  if (cutoff : WithTop ℝ) < tileMinGap rows active hact hE then Branch.max
  else if tileMaxRange rows active hact hE < (ε : WithTop ℝ) then Branch.uniform
  else Branch.full

/-- Single-row specialization of the tile classifier. -/
noncomputable def rowBranch {E : ℕ} (x : Fin E → ℝ) (hE : 0 < E)
    (cutoff ε : ℝ) : Branch :=
  tileBranch (fun _ : Fin 1 => x) (fun _ => True) ⟨0, by simp⟩ hE cutoff ε

/-- Structural kernel value. FULL is ideal LSE in exact reals; this is not an
FP or hardware equivalence claim. -/
noncomputable def kernelLSE {E : ℕ} (x : Fin E → ℝ) (hE : 0 < E) (cutoff ε : ℝ) : ℝ := by
  classical
  exact
    let br := rowBranch x hE cutoff ε
    if br = Branch.max then rowMax x hE
    else if br = Branch.uniform then rowMax x hE + Real.log (E : ℝ)
    else lseFin x

/-! ### Launch-width arithmetic -/

/-- For the kernel's valid domain `E ≥ 1`, the launch width bounds `E`. -/
theorem nextPow2_ge (n : ℕ) (hn : 1 ≤ n) : n ≤ nextPow2 n := by
  by_cases hsmall : n ≤ 1
  · have hn1 : n = 1 := by omega
    simp [nextPow2, hn1]
  · have hn2 : 2 ≤ n := by omega
    have hlt : n - 1 < 2 ^ (Nat.log2 (n - 1)).succ := by
      simpa only [Nat.log2_eq_log_two] using
        (Nat.lt_pow_succ_log_self (b := 2) (by decide) (n - 1))
    have heq : nextPow2 n = 2 ^ (Nat.log2 (n - 1)).succ := by
      simp [nextPow2, Nat.not_le.mpr hn2, Nat.succ_eq_add_one]
    rw [heq]
    omega

/-- On the valid domain, `hasColPad` is precisely strict launch widening. -/
theorem hasColPad_iff {E : ℕ} (hE : 0 < E) :
    hasColPad E ↔ nextPow2 E > E := by
  constructor
  · intro h
    exact lt_of_le_of_ne (nextPow2_ge E (Nat.succ_le_of_lt hE)) (Ne.symm h)
  · intro h hEq
    omega

/-! ### Row separation and the MAX bridge -/

/-- The maximum is attained at some valid column. -/
theorem exists_argmax {E : ℕ} {x : Fin E → ℝ} (hE : 0 < E) :
    ∃ j : Fin E, x j = rowMax x hE := by
  classical
  haveI : Nonempty (Fin E) := ⟨⟨0, hE⟩⟩
  have hs : (Finset.univ.image x).Nonempty :=
    Finset.image_nonempty.mpr Finset.univ_nonempty
  have hm : (Finset.univ.image x).max' hs ∈ Finset.univ.image x :=
    Finset.max'_mem _ hs
  change ∃ j : Fin E, x j = (Finset.univ.image x).max' hs
  rcases Finset.mem_image.mp hm with ⟨j, -, hj⟩
  exact ⟨j, hj⟩

/-- If exactly one column attains the maximum, that column is unique. -/
theorem eq_of_countMax_one {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E}
    {j₀ j : Fin E} (hj₀ : x j₀ = rowMax x hE) (hj : x j = rowMax x hE)
    (hcount : countMax x hE = 1) : j = j₀ := by
  classical
  let S : Finset (Fin E) := Finset.univ.filter (fun k => x k = rowMax x hE)
  have hcount' : S.card = 1 := by simpa [S, countMax] using hcount
  have hj₀mem : j₀ ∈ S := by simp [S, hj₀]
  have hS : S = {j₀} := by
    rcases Finset.card_eq_one.mp hcount' with ⟨a, ha⟩
    have ha₀ : a = j₀ := by
      have ha₀mem : a ∈ S := by rw [ha]; simp
      have hj₀a : j₀ ∈ ({a} : Finset (Fin E)) := by rw [← ha]; exact hj₀mem
      exact (Finset.mem_singleton.mp hj₀a).symm
    rw [ha, ha₀]
  have hjmem : j ∈ S := by simp [S, hj]
  have hj₀ : j ∈ ({j₀} : Finset (Fin E)) := by rw [← hS]; exact hjmem
  exact Finset.mem_singleton.mp hj₀

/-- A finite runner-up dominates every strict sub-maximal column. -/
theorem runnerUp_le {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E} {r : ℝ}
    (hties : ¬ 1 < countMax x hE) (hr : runnerUp x hE = some r) :
    ∀ j, x j ≠ rowMax x hE → x j ≤ r := by
  classical
  let below : Finset ℝ := Finset.univ.filter (fun j => x j ≠ rowMax x hE) |>.image x
  have hr' :
      (if h : below.Nonempty then some (below.max' h) else none) = some r := by
    simpa [runnerUp, below, hties] using hr
  by_cases hne : below.Nonempty
  · rw [dif_pos hne] at hr'
    injection hr' with hval
    intro j hj
    have hmem : x j ∈ below := by
      apply Finset.mem_image.mpr
      exact ⟨j, Finset.mem_filter.mpr ⟨Finset.mem_univ j, hj⟩, rfl⟩
    exact (Finset.le_max' _ _ hmem).trans_eq hval
  · rw [dif_neg hne] at hr'
    simp at hr'

/-- The maximum is attained, so the count of maximizers is nonzero. -/
theorem countMax_pos {E : ℕ} {x : Fin E → ℝ} (hE : 0 < E) :
    0 < countMax x hE := by
  obtain ⟨j, hj⟩ := exists_argmax hE
  change 0 < (Finset.univ.filter (fun k : Fin E => x k = rowMax x hE)).card
  exact Finset.card_pos.mpr ⟨j, Finset.mem_filter.mpr ⟨Finset.mem_univ j, hj⟩⟩

/-- A unique maximum with no runner-up can only occur at `E = 1`. -/
theorem runnerUp_none_unique_max {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E}
    (hcount : countMax x hE = 1) (hr : runnerUp x hE = none) : E = 1 := by
  classical
  have hnoties : ¬ 1 < countMax x hE := by omega
  let below : Finset ℝ := Finset.univ.filter (fun j => x j ≠ rowMax x hE) |>.image x
  have hbelow : below = ∅ := by
    by_contra hne
    have hne' : below.Nonempty := Finset.nonempty_iff_ne_empty.mpr hne
    simp [runnerUp, below, hnoties, hne'] at hr
  have hbelow' :
      (Finset.univ.filter (fun j => x j ≠ rowMax x hE)).image x = ∅ := by
    simpa [below] using hbelow
  by_contra hE2
  have hE2' : 2 ≤ E := by omega
  let j₀ : Fin E := ⟨0, hE⟩
  let j₁ : Fin E := ⟨1, by omega⟩
  have hj₀max : x j₀ = rowMax x hE := by
    by_contra hne
    have hm : x j₀ ∈ (Finset.univ.filter (fun j => x j ≠ rowMax x hE)).image x := by
      exact Finset.mem_image.mpr ⟨j₀, Finset.mem_filter.mpr ⟨Finset.mem_univ _, hne⟩, rfl⟩
    rw [hbelow'] at hm
    simp at hm
  have hj₁max : x j₁ = rowMax x hE := by
    by_contra hne
    have hm : x j₁ ∈ (Finset.univ.filter (fun j => x j ≠ rowMax x hE)).image x := by
      exact Finset.mem_image.mpr ⟨j₁, Finset.mem_filter.mpr ⟨Finset.mem_univ _, hne⟩, rfl⟩
    rw [hbelow'] at hm
    simp at hm
  have hjeq : j₁ = j₀ := eq_of_countMax_one hj₀max hj₁max hcount
  have hv := congrArg Fin.val hjeq
  simp at hv

/-- A unique maximum and a real gap above `c` give the separation premise
required by `lse_max_regime_bound`. -/
theorem unique_max_runner_gap_separated {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E}
    {c r : ℝ} (hcount : countMax x hE = 1) (hr : runnerUp x hE = some r)
    (hgap : c < rowMax x hE - r) :
    ∃ j₀ : Fin E, x j₀ = rowMax x hE ∧
      ∀ j, j ≠ j₀ → x j + c ≤ x j₀ := by
  obtain ⟨j₀, hj₀⟩ := exists_argmax hE
  refine ⟨j₀, hj₀, ?_⟩
  intro j hj
  by_cases hxj : x j = rowMax x hE
  · exact (hj (eq_of_countMax_one hj₀ hxj hcount)).elim
  · have hle : x j ≤ r := runnerUp_le (by omega) hr j hxj
    linarith

/-- A positive real gap between the ties-aware runner-up statistic and `c`
implies the separation premise used by `lse_max_regime_bound`. -/
theorem rowGap_gt_isSeparated {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E} {c : ℝ}
    (hc : 0 ≤ c) (hgap : (c : WithTop ℝ) < rowGap x hE) :
    ∃ j₀ : Fin E, x j₀ = rowMax x hE ∧
      ∀ j, j ≠ j₀ → x j + c ≤ x j₀ := by
  classical
  have hpos : 0 < countMax x hE := countMax_pos hE
  by_cases hties : 1 < countMax x hE
  · have hz : rowGap x hE = 0 := by simp [rowGap, runnerUp, hties]
    rw [hz] at hgap
    have hc' : (0 : WithTop ℝ) ≤ (c : WithTop ℝ) := WithTop.coe_le_coe.mpr hc
    exfalso
    exact (not_lt_of_ge hc') hgap
  · have hcount : countMax x hE = 1 := by omega
    cases hrun : runnerUp x hE with
    | none =>
      have hE1 : E = 1 := runnerUp_none_unique_max hcount hrun
      subst E
      refine ⟨⟨0, by norm_num⟩, ?_, ?_⟩
      · have hmax1 : rowMax x hE = x 0 := by
          unfold rowMax
          simp
        exact hmax1.symm
      · intro j hj
        exfalso
        apply hj
        apply Fin.ext
        omega
    | some r =>
      have hgap' : (c : WithTop ℝ) < (rowMax x hE - r : WithTop ℝ) := by
        simpa [rowGap, hrun] using hgap
      have hgap'' : c < rowMax x hE - r := by
        simpa only [WithTop.coe_sub] using (WithTop.coe_lt_coe.mp hgap')
      exact unique_max_runner_gap_separated hcount hrun hgap''

/-- FULL is exact ideal LSE in the structural model; no FP statement. -/
theorem kernelLSE_full_eq_lseFin {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E}
    {cutoff ε : ℝ}
    (hbr : rowBranch x hE cutoff ε = Branch.full) :
    kernelLSE x hE cutoff ε = lseFin x := by
  unfold kernelLSE
  dsimp
  rw [hbr]
  have hne₁ : Branch.full ≠ Branch.max := by
    intro h
    have hv := congrArg Fin.val h
    norm_num [Branch.full, Branch.max] at hv
  have hne₂ : Branch.full ≠ Branch.uniform := by
    intro h
    have hv := congrArg Fin.val h
    norm_num [Branch.full, Branch.uniform] at hv
  simp [hne₁, hne₂]

/-- MAX returns the row maximum in the structural model. -/
theorem kernelLSE_max_eq_rowMax {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E}
    {cutoff ε : ℝ}
    (hbr : rowBranch x hE cutoff ε = Branch.max) :
    kernelLSE x hE cutoff ε = rowMax x hE := by
  unfold kernelLSE
  dsimp
  rw [hbr]
  simp only [if_true]

/-- UNIFORM returns `rowMax + log E`; this is not an error-budget theorem. -/
theorem kernelLSE_uniform_eq {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E}
    {cutoff ε : ℝ}
    (hbr : rowBranch x hE cutoff ε = Branch.uniform) :
    kernelLSE x hE cutoff ε = rowMax x hE + Real.log (E : ℝ) := by
  unfold kernelLSE
  dsimp
  rw [hbr]
  have hne : Branch.uniform ≠ Branch.max := by
    intro h
    have hv := congrArg Fin.val h
    norm_num [Branch.uniform, Branch.max] at hv
  simp [hne]

/-- If the actual tile classifier selects MAX, its first strict test holds. -/
theorem tileBranch_max_condition {B E : ℕ} {rows : Tile B E}
    {active : Fin B → Prop} {hact : ∃ i, active i} {hE : 0 < E} {cutoff ε : ℝ}
    (hbr : tileBranch rows active hact hE cutoff ε = Branch.max) :
    (cutoff : WithTop ℝ) < tileMinGap rows active hact hE := by
  by_contra hnot
  unfold tileBranch at hbr
  rw [if_neg hnot] at hbr
  split at hbr
  · exact branch_uniform_ne_max (by simpa using hbr)
  · exact branch_full_ne_max (by simpa using hbr)

/-- The actual MAX classifier gives every active row a certified LSE
shortfall. This is the tile-level bridge to `lse_max_regime_bound`. -/
theorem tile_max_lse_bound {B E : ℕ} {rows : Tile B E}
    {active : Fin B → Prop} {hact : ∃ i, active i} {hE : 0 < E} {cutoff ε : ℝ}
    (hc : 0 ≤ cutoff)
    (hbr : tileBranch rows active hact hE cutoff ε = Branch.max) :
    ∀ i, active i →
      lseFin (rows i) - rowMax (rows i) hE ≤
        (E - 1 : ℝ) * Real.exp (-cutoff) := by
  classical
  intro i hi
  have hgap : (cutoff : WithTop ℝ) < rowGap (rows i) hE := by
    have hcond := tileBranch_max_condition hbr
    have hmem : rowGap (rows i) hE ∈
        (Finset.univ.filter (fun k => active k)).image
          (fun k => rowGap (rows k) hE) := by
      exact Finset.mem_image.mpr ⟨i, Finset.mem_filter.mpr ⟨Finset.mem_univ i, hi⟩, rfl⟩
    exact lt_of_lt_of_le hcond (Finset.min'_le _ _ hmem)
  obtain ⟨j₀, hj₀, hsep⟩ := rowGap_gt_isSeparated hc hgap
  have hb := lse_max_regime_bound (rows i) j₀ cutoff (by
    intro j hj
    exact hsep j hj)
  rw [← hj₀]
  exact hb

/-- Single-row specialization of the actual MAX classifier bridge. -/
theorem rowBranch_max_lse_bound {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E}
    {cutoff ε : ℝ} (hc : 0 ≤ cutoff)
    (hbr : rowBranch x hE cutoff ε = Branch.max) :
    lseFin x - rowMax x hE ≤ (E - 1 : ℝ) * Real.exp (-cutoff) := by
  have ht : tileBranch (fun _ : Fin 1 => x) (fun _ => True) ⟨0, by simp⟩
      hE cutoff ε = Branch.max := by
    simpa [rowBranch] using hbr
  have h := tile_max_lse_bound (active := fun _ : Fin 1 => True)
    (hact := ⟨0, by simp⟩) hc ht (i := 0) (by simp)
  simpa using h

/-! ### Padding and branch-selection corollaries -/

/-- Ties at the max force gap `0`. -/
theorem rowGap_ties_zero {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E}
    (hties : 1 < countMax x hE) : rowGap x hE = 0 := by
  simp [rowGap, runnerUp, hties]

/-- `E = 1` has no runner-up, so its gap is `⊤`. -/
theorem rowGap_E1_top {x : Fin 1 → ℝ} (hE : 0 < 1) : rowGap x hE = ⊤ := by
  have hmax1 : rowMax x hE = x 0 := by
    unfold rowMax
    simp
  unfold rowGap
  have hru : runnerUp x hE = none := by
    unfold runnerUp
    classical
    rw [hmax1]
    have hcm : countMax x hE = 1 := by
      unfold countMax
      rw [hmax1]
      simp [Fin.eq_zero]
    simp [hcm]
  rw [hru]

/-- Power-of-two `E` has no column pad and hence a finite range. -/
theorem rowRangeAsBuilt_pow2 {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E}
    (h : nextPow2 E = E) : rowRangeAsBuilt x hE = (rowRange x hE : WithTop ℝ) := by
  simp [rowRangeAsBuilt, h]

/-- Non-power-of-two `E` has a column pad and hence extended range `⊤`. -/
theorem rowRangeAsBuilt_nonpow2 {E : ℕ} {x : Fin E → ℝ} {hE : 0 < E}
    (h : nextPow2 E ≠ E) : rowRangeAsBuilt x hE = ⊤ := by
  simp [rowRangeAsBuilt, h]

/-- An active row with extended range prevents UNIFORM selection. -/
theorem tileBranch_not_uniform_of_top_range {B E : ℕ} {rows : Tile B E}
    {active : Fin B → Prop} {hact : ∃ i, active i} {hE : 0 < E} {cutoff ε : ℝ}
    (htop : ∃ i, active i ∧ rowRangeAsBuilt (rows i) hE = ⊤) :
    tileBranch rows active hact hE cutoff ε ≠ Branch.uniform := by
  have hmax : tileMaxRange rows active hact hE = ⊤ := by
    unfold tileMaxRange
    classical
    rcases htop with ⟨i, hi, htopi⟩
    have hmem : (⊤ : WithTop ℝ) ∈ (Finset.univ.filter (fun i => active i)).image
        (fun i => rowRangeAsBuilt (rows i) hE) := by
      refine Finset.mem_image.mpr ⟨i, ?_, ?_⟩
      · simp [hi]
      · exact htopi
    apply le_antisymm
    · exact le_top
    · exact Finset.le_max' _ _ hmem
  unfold tileBranch
  by_cases hmaxbr : (cutoff : WithTop ℝ) < tileMinGap rows active hact hE
  · rw [if_pos hmaxbr]
    exact branch_max_ne_uniform
  · rw [if_neg hmaxbr, if_neg (by simp [hmax])]
    exact branch_full_ne_uniform

/-- `E = 1` selects MAX. -/
theorem tileBranch_E1_max {x : Fin 1 → ℝ} {hE : 0 < 1} {cutoff ε : ℝ} :
    tileBranch (fun _ : Fin 1 => x) (fun _ => True) ⟨0, by simp⟩ hE cutoff ε = Branch.max := by
  unfold tileBranch
  have hgap : tileMinGap (fun _ : Fin 1 => x) (fun _ => True) ⟨0, by simp⟩ hE = ⊤ := by
    unfold tileMinGap
    dsimp
    simp [rowGap_E1_top hE]
  rw [hgap]
  simp

/-- If MAX did not fire and the tile range is below ε, UNIFORM is selected. -/
theorem tileBranch_uniform_of_finite_range {B E : ℕ} {rows : Tile B E}
    {active : Fin B → Prop} {hact : ∃ i, active i} {hE : 0 < E} {cutoff ε : ℝ}
    (hnotmax : ¬ (cutoff : WithTop ℝ) < tileMinGap rows active hact hE)
    (hrange : tileMaxRange rows active hact hE < (ε : WithTop ℝ)) :
    tileBranch rows active hact hE cutoff ε = Branch.uniform := by
  unfold tileBranch
  simp [hnotmax, hrange]

end LaserCortex.ConditionalMemory.LseKernel
