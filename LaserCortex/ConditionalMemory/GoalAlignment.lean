import Mathlib.Tactic
import LaserCortex.ConditionalMemory.FirewallDominance
import LaserCortex.ConditionalMemory.PentagonatorExpert

/-!
# GoalAlignment — Dual-Axis Goal-Alignment & Algebraic Blast-Radius Formalism

Formalizes the **goal contract, deduction algebra, no-masking scorecard verdict,
and 6-rung Erlangen obstruction / blast-radius lattice** used by
`engram-lse/tools/goal_report.py` and the printable desk cheatsheet.

Every tracked verification row carries two orthogonal axes:
1. **World Intent & Goal Deduction:** what real-world claim is tested, at what
   severity (`veto`, `gate`, `track`) and scope (`ciUnit`, `poc05B`, `ship35B`),
   with exact shortfall `deduction g x ≥ 0` (`= 0 ↔ passes g x`).
2. **Algebraic Obstruction & Blast Radius:** the 6-rung algebraic breakdown
   class (`exactSymmetry` → `uncertifiedCone`) and the causal light cone
   (`zero` → `globalTrunkOrTime`). Crossing from Rung 1 (`boundedContraction`)
   to Rung 2 (`commutatorDefect`) or higher automatically raises a **seam alert**.

Zero `sorry`, zero `admit`, zero `native_decide`. Pure standard 3 axioms
(`propext`, `Classical.choice`, `Quot.sound`).

Note: This module certifies the *soundness of the scorecard algebra and its
bridges to existing theorems*; empirical metrics passed into `EvalRow` remain
external measurements, not theorems.
-/

namespace LaserCortex.ConditionalMemory.GoalAlignment

open LaserCortex.ConditionalMemory.FirewallDominance
open LaserCortex.ConditionalMemory.PentagonatorExpert

/-! ## 1. Core Enumerations & Evaluation Scope -/

/-- Severity tier for a verification goal. -/
inductive Severity where
  | veto
  | gate
  | track
  deriving DecidableEq, Repr

/-- Evaluation scope tier so `0.5B` PoC runs do not silently fail `35B` bars. -/
inductive EvalScope where
  | ciUnit
  | poc05B
  | ship35B
  deriving DecidableEq, Repr

def EvalScope.rank : EvalScope → Nat
  | .ciUnit => 0
  | .poc05B => 1
  | .ship35B => 2

/-- A goal is active at `runScope` iff `goalScope.rank ≤ runScope.rank`. -/
def EvalScope.activeAt (goalScope runScope : EvalScope) : Bool :=
  decide (goalScope.rank ≤ runScope.rank)

/-- Threshold direction for a real-valued goal predicate. -/
inductive Direction where
  | atLeast
  | atMost
  | exactZero
  deriving DecidableEq, Repr

/-! ## 2. Six-Rung Algebraic Obstruction Ladder & Blast Radius -/

/-- Six-rung breakdown ladder aligned with the Erlangen / physics intuition:
- `0: exactSymmetry`      — abelian / associative / invertible / ACI
- `1: boundedContraction` — 1D boundary compression, decoupled axes, no holonomy
- `2: commutatorDefect`   — `[A, B] ≠ 0`, order or cross-axis coupling active
- `3: associatorHolonomy` — `[A, B, C] ≠ 0`, path-dependent drift / `G/H` loop
- `4: semigroupCollapse`  — irreversible erasure, rank drop, causal breach
- `5: uncertifiedCone`    — outside formal geometry (`# UNPROVEN`) -/
inductive ObstructionClass where
  | exactSymmetry
  | boundedContraction
  | commutatorDefect
  | associatorHolonomy
  | semigroupCollapse
  | uncertifiedCone
  deriving DecidableEq, Repr

def ObstructionClass.rank : ObstructionClass → Nat
  | .exactSymmetry => 0
  | .boundedContraction => 1
  | .commutatorDefect => 2
  | .associatorHolonomy => 3
  | .semigroupCollapse => 4
  | .uncertifiedCone => 5

def ObstructionClass.join (a b : ObstructionClass) : ObstructionClass :=
  if a.rank ≤ b.rank then b else a

/-- Crossing into Rung 2 (`commutatorDefect`) or higher raises a seam alert. -/
def ObstructionClass.isSeamAlert (c : ObstructionClass) : Bool :=
  decide (2 ≤ c.rank)

theorem ObstructionClass.rank_injective {a b : ObstructionClass}
    (h : a.rank = b.rank) : a = b := by
  cases a <;> cases b <;> simp [ObstructionClass.rank] at h ⊢

theorem obstruction_join_assoc (a b c : ObstructionClass) :
    (a.join b).join c = a.join (b.join c) := by
  cases a <;> cases b <;> cases c <;> decide

theorem obstruction_join_comm (a b : ObstructionClass) :
    a.join b = b.join a := by
  cases a <;> cases b <;> decide

theorem obstruction_join_idem (a : ObstructionClass) :
    a.join a = a := by
  cases a <;> decide

theorem obstruction_join_exactSymmetry_id (a : ObstructionClass) :
    ObstructionClass.exactSymmetry.join a = a := by
  cases a <;> decide

theorem obstruction_join_seamAlert_iff (a b : ObstructionClass) :
    (a.join b).isSeamAlert = (a.isSeamAlert || b.isSeamAlert) := by
  cases a <;> cases b <;> decide

/-- Causal blast radius (light cone) if a goal's property degrades. -/
inductive BlastRadius where
  | zero
  | localCoordOrBand
  | singleQueryToken
  | crossSlotOrHead
  | globalTrunkOrTime
  deriving DecidableEq, Repr

def BlastRadius.rank : BlastRadius → Nat
  | .zero => 0
  | .localCoordOrBand => 1
  | .singleQueryToken => 2
  | .crossSlotOrHead => 3
  | .globalTrunkOrTime => 4

def BlastRadius.join (a b : BlastRadius) : BlastRadius :=
  if a.rank ≤ b.rank then b else a

theorem blast_join_assoc (a b c : BlastRadius) :
    (a.join b).join c = a.join (b.join c) := by
  cases a <;> cases b <;> cases c <;> decide

theorem blast_join_comm (a b : BlastRadius) :
    a.join b = b.join a := by
  cases a <;> cases b <;> decide

theorem blast_join_idem (a : BlastRadius) :
    a.join a = a := by
  cases a <;> decide

theorem blast_join_zero_id (a : BlastRadius) :
    BlastRadius.zero.join a = a := by
  cases a <;> decide

/-! ## 3. Goal Specification, Deduction Calculus, and Headroom -/

/-- Typed specification of a single verification goal. -/
structure GoalSpec where
  direction : Direction
  threshold : ℝ
  severity : Severity
  scope : EvalScope
  obstruction : ObstructionClass
  blast : BlastRadius

/-- Exact pass predicate for an observed scalar value `x`. -/
def passes (g : GoalSpec) (x : ℝ) : Prop :=
  match g.direction with
  | .atLeast => g.threshold ≤ x
  | .atMost => x ≤ g.threshold
  | .exactZero => x = 0

/-- Exact nonnegative deduction (shortfall against the goal threshold). -/
noncomputable def deduction (g : GoalSpec) (x : ℝ) : ℝ :=
  match g.direction with
  | .atLeast => max 0 (g.threshold - x)
  | .atMost => max 0 (x - g.threshold)
  | .exactZero => |x|

/-- Exact nonnegative headroom past the goal threshold. -/
noncomputable def headroom (g : GoalSpec) (x : ℝ) : ℝ :=
  match g.direction with
  | .atLeast => max 0 (x - g.threshold)
  | .atMost => max 0 (g.threshold - x)
  | .exactZero => 0

theorem deduction_nonneg (g : GoalSpec) (x : ℝ) : 0 ≤ deduction g x := by
  cases h : g.direction <;> simp [deduction, h]

theorem headroom_nonneg (g : GoalSpec) (x : ℝ) : 0 ≤ headroom g x := by
  cases h : g.direction <;> simp [headroom, h]

theorem deduction_eq_zero_iff_pass (g : GoalSpec) (x : ℝ) :
    deduction g x = 0 ↔ passes g x := by
  cases h : g.direction <;> simp [deduction, passes, h]

theorem deduction_monotone_atLeast (g : GoalSpec) (hd : g.direction = .atLeast)
    {x y : ℝ} (hxy : x ≤ y) : deduction g y ≤ deduction g x := by
  simp only [deduction, hd]
  exact max_le_max_left 0 (by linarith)

theorem deduction_monotone_atMost (g : GoalSpec) (hd : g.direction = .atMost)
    {x y : ℝ} (hxy : x ≤ y) : deduction g x ≤ deduction g y := by
  simp only [deduction, hd]
  exact max_le_max_left 0 (by linarith)

theorem deduction_mul_headroom_eq_zero (g : GoalSpec) (x : ℝ) :
    deduction g x * headroom g x = 0 := by
  cases h : g.direction
  · simp [deduction, headroom, h]
    by_cases hle : g.threshold ≤ x
    · left; linarith
    · right; linarith
  · simp [deduction, headroom, h]
    by_cases hle : x ≤ g.threshold
    · left; linarith
    · right; linarith
  · simp [deduction, headroom, h]

/-! ## 4. Scope-Aware Scorecard Verdict Algebra (No-Masking Theorems) -/

/-- `veto` rows never downgrade; `gate` rows downgrade to `track` when out of scope. -/
def effectiveSeverity (g : GoalSpec) (runScope : EvalScope) : Severity :=
  match g.severity with
  | .veto => .veto
  | .gate => if g.scope.activeAt runScope then .gate else .track
  | .track => .track

/-- An evaluated goal row pairing specification with observed measurement `measured`. -/
structure EvalRow where
  spec : GoalSpec
  measured : ℝ

/-- Overall scorecard verdict: `blocked` > `gap` > `pass`. -/
inductive ScorecardVerdict where
  | pass
  | gap
  | blocked
  deriving DecidableEq, Repr

/-- Exact non-compensating scorecard evaluation over a list of rows. -/
noncomputable def evalVerdict (runScope : EvalScope) (rows : List EvalRow) : ScorecardVerdict :=
  letI := Classical.propDecidable
  if rows.any (fun r => effectiveSeverity r.spec runScope == .veto && decide (0 < deduction r.spec r.measured)) then
    .blocked
  else if rows.any (fun r => effectiveSeverity r.spec runScope == .gate && decide (0 < deduction r.spec r.measured)) then
    .gap
  else
    .pass

private def hasVetoFail (runScope : EvalScope) (rows : List EvalRow) : Prop :=
  ∃ r ∈ rows, effectiveSeverity r.spec runScope = .veto ∧ 0 < deduction r.spec r.measured

private def hasGateFail (runScope : EvalScope) (rows : List EvalRow) : Prop :=
  ∃ r ∈ rows, effectiveSeverity r.spec runScope = .gate ∧ 0 < deduction r.spec r.measured

private theorem any_veto_eq_true_iff (runScope : EvalScope) (rows : List EvalRow) :
    letI := Classical.propDecidable
    (rows.any (fun r => effectiveSeverity r.spec runScope == .veto &&
        decide (0 < deduction r.spec r.measured)) = true) ↔
      hasVetoFail runScope rows := by
  letI := Classical.propDecidable
  simp [List.any_eq_true, hasVetoFail]

private theorem any_gate_eq_true_iff (runScope : EvalScope) (rows : List EvalRow) :
    letI := Classical.propDecidable
    (rows.any (fun r => effectiveSeverity r.spec runScope == .gate &&
        decide (0 < deduction r.spec r.measured)) = true) ↔
      hasGateFail runScope rows := by
  letI := Classical.propDecidable
  simp [List.any_eq_true, hasGateFail]

/-- **No-masking veto dominance:** any failing `veto` row forces `blocked`,
regardless of headroom on all other rows. -/
theorem veto_dominates_scorecard (runScope : EvalScope) (rows : List EvalRow)
    {r : EvalRow} (hmem : r ∈ rows)
    (hsev : r.spec.severity = .veto)
    (hfail : ¬ passes r.spec r.measured) :
    evalVerdict runScope rows = .blocked := by
  have hpos : 0 < deduction r.spec r.measured :=
    lt_of_le_of_ne (deduction_nonneg r.spec r.measured) (by
      intro h0
      exact hfail ((deduction_eq_zero_iff_pass r.spec r.measured).mp h0.symm))
  have hv : hasVetoFail runScope rows := ⟨r, hmem, by simp [effectiveSeverity, hsev], hpos⟩
  have hany := (any_veto_eq_true_iff runScope rows).mpr hv
  simp [evalVerdict, hany]

/-- **No-compensation across gates:** any failing in-scope `gate` row prevents `pass`. -/
theorem gate_deficit_prevents_pass (runScope : EvalScope) (rows : List EvalRow)
    {r : EvalRow} (hmem : r ∈ rows)
    (hsev : effectiveSeverity r.spec runScope = .gate)
    (hfail : ¬ passes r.spec r.measured) :
    evalVerdict runScope rows ≠ .pass := by
  have hpos : 0 < deduction r.spec r.measured :=
    lt_of_le_of_ne (deduction_nonneg r.spec r.measured) (by
      intro h0
      exact hfail ((deduction_eq_zero_iff_pass r.spec r.measured).mp h0.symm))
  have hg : hasGateFail runScope rows := ⟨r, hmem, hsev, hpos⟩
  have hgv := (any_gate_eq_true_iff runScope rows).mpr hg
  letI := Classical.propDecidable
  unfold evalVerdict
  split_ifs with hv
  · simp
  · simp

/-- Exact characterization of `pass`: every active `veto`/`gate` row has zero deduction. -/
theorem pass_iff_all_active_zero_deduction (runScope : EvalScope) (rows : List EvalRow) :
    evalVerdict runScope rows = .pass ↔
      ∀ r ∈ rows, effectiveSeverity r.spec runScope ≠ .track → deduction r.spec r.measured = 0 := by
  letI := Classical.propDecidable
  constructor
  · intro hp r hmem hne
    have hnv : ¬ hasVetoFail runScope rows := by
      intro hv
      have hany := (any_veto_eq_true_iff runScope rows).mpr hv
      simp [evalVerdict, hany] at hp
    have hng : ¬ hasGateFail runScope rows := by
      intro hg
      have hany := (any_gate_eq_true_iff runScope rows).mpr hg
      simp only [evalVerdict, hany, if_true] at hp
      split_ifs at hp
    have hnn : 0 ≤ deduction r.spec r.measured := deduction_nonneg r.spec r.measured
    by_contra hnz
    have hpos : 0 < deduction r.spec r.measured := lt_of_le_of_ne hnn (Ne.symm hnz)
    cases hsev : effectiveSeverity r.spec runScope
    · exact hnv ⟨r, hmem, hsev, hpos⟩
    · exact hng ⟨r, hmem, hsev, hpos⟩
    · exact hne hsev
  · intro hall
    have hnv : ¬ hasVetoFail runScope rows := by
      rintro ⟨r, hmem, hsev, hpos⟩
      have hz := hall r hmem (by simp [hsev])
      linarith
    have hng : ¬ hasGateFail runScope rows := by
      rintro ⟨r, hmem, hsev, hpos⟩
      have hz := hall r hmem (by simp [hsev])
      linarith
    have hv_false :
        rows.any (fun r => effectiveSeverity r.spec runScope == .veto &&
          decide (0 < deduction r.spec r.measured)) = false := by
      cases h : rows.any (fun r => effectiveSeverity r.spec runScope == .veto &&
          decide (0 < deduction r.spec r.measured))
      · rfl
      · exact absurd ((any_veto_eq_true_iff runScope rows).mp h) hnv
    have hg_false :
        rows.any (fun r => effectiveSeverity r.spec runScope == .gate &&
          decide (0 < deduction r.spec r.measured)) = false := by
      cases h : rows.any (fun r => effectiveSeverity r.spec runScope == .gate &&
          decide (0 < deduction r.spec r.measured))
      · rfl
      · exact absurd ((any_gate_eq_true_iff runScope rows).mp h) hng
    simp [evalVerdict, hv_false, hg_false]

/-- Appending a `track`-only row preserves the scorecard verdict identically. -/
theorem track_only_preserves_verdict (runScope : EvalScope) (rows : List EvalRow)
    (r : EvalRow) (htrack : effectiveSeverity r.spec runScope = .track) :
    evalVerdict runScope (r :: rows) = evalVerdict runScope rows := by
  letI := Classical.propDecidable
  simp [evalVerdict, List.any_cons, htrack]

/-- A `blocked` verdict on a sub-list persists under list concatenation. -/
theorem scorecard_append_blocked (runScope : EvalScope) (xs ys : List EvalRow)
    (h : evalVerdict runScope xs = .blocked) :
    evalVerdict runScope (xs ++ ys) = .blocked := by
  letI := Classical.propDecidable
  have hx :
      xs.any (fun r => effectiveSeverity r.spec runScope == .veto &&
        decide (0 < deduction r.spec r.measured)) = true := by
    unfold evalVerdict at h
    split_ifs at h with hv hg
    · exact hv
  simp [evalVerdict, List.any_append, hx]

/-! ## 5. Bridges to Existing Certified Modules (`CM-30`, `CM-50`, `CM-51`) -/

/-- **Bridge (`CM-50` → `INV-2`):** Under `FirewallDominance.firewall_no_tombstone_leakage`,
the count of leaked tombstones in `effectiveActive` and `effectiveConflicts` is zero,
so the `exactZero` `VETO` goal has `deduction = 0`. -/
theorem cm50_implies_inv_zero_stale
    {CardId SlotId ScopeId ClaimId : Type*}
    [DecidableEq CardId] [DecidableEq SlotId] [DecidableEq ScopeId] [DecidableEq ClaimId]
    (R_lex R_sem : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (g : GoalSpec) (hd : g.direction = .exactZero) :
    let U := R_lex ∪ R_sem
    let leaked :=
      (R_lex.filter (fun c =>
        isSuperseded R_lex c ∧
        (c ∈ effectiveActive (finalizeStamp U) (·.tier) (·.scopes) U ∨
         c ∈ effectiveConflicts (finalizeStamp U) (·.tier) (·.scopes) U))).card
    deduction g (leaked : ℝ) = 0 := by
  intro U leaked
  have hempty :
      R_lex.filter (fun c =>
        isSuperseded R_lex c ∧
        (c ∈ effectiveActive (finalizeStamp U) (·.tier) (·.scopes) U ∨
         c ∈ effectiveConflicts (finalizeStamp U) (·.tier) (·.scopes) U)) = ∅ := by
    rw [Finset.filter_eq_empty_iff]
    intro c _ ⟨htomb, hmem⟩
    have ⟨hna, hnc⟩ := firewall_no_tombstone_leakage R_lex R_sem c htomb
    cases hmem with
    | inl ha => exact hna ha
    | inr hc => exact hnc hc
  have hzero : leaked = 0 := by
    dsimp [leaked]
    rw [hempty]
    simp
  simp [deduction, hd, hzero]

/-- **Bridge (`CM-51` → `MP2-1`):** Under `FirewallDominance.conformal_fpr_le_alpha`,
the exchangeable conformal index FPR achieves `deduction = 0` on an `atMost α` gate. -/
theorem cm51_implies_conformal_fpr_gate
    {m : ℕ} (s : Fin (m + 1) → ℝ) {α : ℝ} (hα : 0 ≤ α)
    (g : GoalSpec) (hd : g.direction = .atMost) (ht : g.threshold = α) :
    deduction g (conformalIndexFPR s α) = 0 := by
  rw [deduction_eq_zero_iff_pass]
  simp only [passes, hd, ht]
  exact conformal_fpr_le_alpha s hα

/-- **Bridge (`CM-30` → greedy stability):** Under
`PentagonatorExpert.greedy_token_margin_preserved`, a logit perturbation strictly
bounded by `m / 2` preserves the greedy argmax token and gives `deduction = 0`
on the `exactZero` flip-count goal. -/
theorem cm30_implies_greedy_stability_gate
    {E : ℕ} (z z_hat : Fin E → ℝ) (t : Fin E)
    {m ε : ℝ}
    (hmargin : ∀ j, j ≠ t → z j + m ≤ z t)
    (hε : ∀ j, |z_hat j - z j| ≤ ε)
    (hlt : 2 * ε < m)
    (g : GoalSpec) (hd : g.direction = .exactZero) :
    let flips := (Finset.univ.filter (fun j : Fin E => j ≠ t ∧ z_hat t ≤ z_hat j)).card
    deduction g (flips : ℝ) = 0 := by
  intro flips
  have hpres := greedy_token_margin_preserved z z_hat t hmargin hε hlt
  have hempty : Finset.univ.filter (fun j : Fin E => j ≠ t ∧ z_hat t ≤ z_hat j) = ∅ := by
    rw [Finset.filter_eq_empty_iff]
    intro j _ ⟨hj, hge⟩
    exact not_lt_of_ge hge (hpres j hj)
  have hzero : flips = 0 := by
    dsimp [flips]
    rw [hempty]
    simp
  simp [deduction, hd, hzero]

end LaserCortex.ConditionalMemory.GoalAlignment
