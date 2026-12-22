import Mathlib
import LaserCortex.ConditionalMemory.FirewallDominance

/-!
# SupersessionCycleWIP — Circular-dependency contingency scaffold

> **UPSTREAM WIP ONLY — DO NOT SNAPSHOT TO `engram-lse/certs/`.**
> **DO NOT IMPORT IN `AxiomAudit.lean` OR `LaserCortex.lean`.**

This file records the formal contingency for circular `supersedes` dependencies
in cross-cartridge card merges:
- `MultiCartridgeRouter.mount` (`pleio/platonic_wta.py:1946-1948`) calls
  `self._validate_mounted_dag` at line 1947.
- `_validate_mounted_dag` (`pleio/platonic_wta.py:1868-1907`) invokes
  `_validate_supersession_dag` at line 1902 (with `external_tombstones` union
  immediately after).
- The 3-color DFS cycle check runs inside `_validate_supersession_dag` at
  `pleio/platonic_wta.py:780-801` (after local edge checks at lines 747-778).

1. **Already proved (zero `sorry`):**
   - `cycle_mutual_annihilation`: in the Stage-1 `Finset` model, every card
     belonging to a closed supersession cycle is marked `.superseded` and is
     dropped by Stage-2 `effectiveActive`/`effectiveConflicts`
     (`resolveScoped_drops_nonlive`).
   - `tier_monotone_cycle_constant_tier`: tier monotonicity forces every card
     on a directed cycle to share the same tier (so a lower-tier cartridge
     cannot form a cycle with a higher-tier charter).
   - `time_monotone_cycle_constant_ts`: timestamp monotonicity forces every card
     on a directed cycle to share the same timestamp (identifying
     cross-publisher equal-timestamp same-tier cycles as the minimal case
     surviving local edge checks in `_validate_supersession_dag`).
   - `naive_cycle_quarantine_breaks_tombstone_monotone`: explicit 3-card
     counterexample showing that removing a closed cycle `{d, e}` without
     freezing its outgoing edges drops the tombstone on external victim `v`.
   - `sticky_cycle_quarantine_preserves_tombstone` and
     `sticky_cycle_quarantine_empty`: freezing outgoing edges of `C` into
     `baseSuperseded` on `S \ C` eliminates `C` (under `by_id` uniqueness)
     while preserving `isSuperseded` for every victim `v ∈ S \ C`.
     (Dangling outgoing edges from `S \ C` into dropped `C` remain safe in
     Stage 1 and are permitted at runtime by `allow_external_supersession=True`
     at `pleio/platonic_wta.py:1905`; full acyclicity requires `C` to hit every
     directed cycle in `S`.)
2. **Scaffolded with `sorry` (genuinely open runtime equivalence):**
   - `dfs_validate_supersession_dag_iff_acyclic`: equivalence between the
     3-color DFS loop in `_validate_supersession_dag` (`pleio/platonic_wta.py:740-801`)
     and `IsAcyclicSupersession`.
-/

namespace LaserCortex.ConditionalMemory.SupersessionCycleWIP

open LaserCortex.ConditionalMemory.FirewallDominance

section Cycles

variable {CardId SlotId ScopeId ClaimId : Type*}
  [DecidableEq CardId] [DecidableEq SlotId] [DecidableEq ScopeId] [DecidableEq ClaimId]

/-- A nonempty subset `C ⊆ S` where every card is superseded by some card in `C`. -/
def HasClosedSupersessionCycle
    (S C : Finset (AbstractCard CardId SlotId ScopeId ClaimId)) : Prop :=
  C ⊆ S ∧ C.Nonempty ∧ ∀ c ∈ C, ∃ d ∈ C, c.id ∈ d.supersedes

/-- A directed cycle of length `k > 0` in the `supersedes` relation over `S`. -/
def HasDirectedSupersessionCycle {k : ℕ} (hk : 0 < k)
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (f : Fin k → AbstractCard CardId SlotId ScopeId ClaimId) : Prop :=
  (∀ i : Fin k, f i ∈ S) ∧
    ∀ i : Fin k, (f i).id ∈ (f ⟨(i.val + 1) % k, Nat.mod_lt _ hk⟩).supersedes

/-- Acyclicity of the `supersedes` relation over `S`. -/
def IsAcyclicSupersession
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId)) : Prop :=
  ∀ (k : ℕ) (hk : 0 < k) (f : Fin k → AbstractCard CardId SlotId ScopeId ClaimId),
    ¬ HasDirectedSupersessionCycle hk S f

/-- Local tier monotonicity matching `pleio/platonic_wta.py:759`. -/
def TierMonotoneSupersession
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId)) : Prop :=
  ∀ c ∈ S, ∀ d ∈ S, c.id ∈ d.supersedes → c.tier ≤ d.tier

/-- Local timestamp monotonicity matching `pleio/platonic_wta.py:763`. -/
def TimeMonotoneSupersession (ts : CardId → ℕ)
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId)) : Prop :=
  ∀ c ∈ S, ∀ d ∈ S, c.id ∈ d.supersedes → ts c.id ≤ ts d.id

/-- In the Stage-1 `Finset` model, every card in a closed supersession cycle is
mutually annihilated (marked `.superseded`) and dropped by Stage-2
`effectiveActive` / `effectiveConflicts`. -/
theorem cycle_mutual_annihilation
    (S C : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (hcyc : HasClosedSupersessionCycle S C) :
    ∀ c ∈ C,
      finalizeStamp S c = .superseded ∧
        c ∉ effectiveActive (finalizeStamp S) (·.tier) (·.scopes) S ∧
        c ∉ effectiveConflicts (finalizeStamp S) (·.tier) (·.scopes) S := by
  intro c hc
  rcases hcyc with ⟨hsub, _, hclosed⟩
  rcases hclosed c hc with ⟨d, hd, hsup⟩
  have hsup_S : isSuperseded S c := Or.inr ⟨d, hsub hd, hsup⟩
  have hstamp : finalizeStamp S c = .superseded := by
    simp [finalizeStamp, hsup_S]
  have hdrop := resolveScoped_drops_nonlive (finalizeStamp S) (·.tier) (·.scopes) S c (Or.inl hstamp)
  exact ⟨hstamp, hdrop.1, hdrop.2⟩

private theorem monotone_along_cycle {k : ℕ} (hk : 0 < k) (g : Fin k → ℕ)
    (hstep : ∀ i : Fin k, g i ≤ g ⟨(i.val + 1) % k, Nat.mod_lt _ hk⟩) :
    ∀ i : Fin k, g i = g ⟨0, hk⟩ := by
  have hreach : ∀ (n : ℕ) (j : Fin k), g j ≤ g ⟨(j.val + n) % k, Nat.mod_lt _ hk⟩ := by
    intro n
    induction n with
    | zero =>
        intro j
        have hj : (j.val + 0) % k = j.val := by
          simpa using Nat.mod_eq_of_lt j.isLt
        have : (⟨(j.val + 0) % k, Nat.mod_lt _ hk⟩ : Fin k) = j := Fin.ext hj
        rw [this]
    | succ n ih =>
        intro j
        have h1 := ih j
        let mid : Fin k := ⟨(j.val + n) % k, Nat.mod_lt _ hk⟩
        have h2 := hstep mid
        have hmod : (mid.val + 1) % k = (j.val + (n + 1)) % k := by
          dsimp [mid]
          rw [Nat.mod_add_mod, Nat.add_assoc]
        have hfin : (⟨(mid.val + 1) % k, Nat.mod_lt _ hk⟩ : Fin k) =
            ⟨(j.val + (n + 1)) % k, Nat.mod_lt _ hk⟩ := Fin.ext hmod
        rw [hfin] at h2
        exact le_trans h1 h2
  intro i
  have h_up : g ⟨0, hk⟩ ≤ g i := by
    have h := hreach i.val ⟨0, hk⟩
    have hfin : (⟨((0 : ℕ) + i.val) % k, Nat.mod_lt _ hk⟩ : Fin k) = i :=
      Fin.ext (by simpa using Nat.mod_eq_of_lt i.isLt)
    rw [hfin] at h
    exact h
  have h_dn : g i ≤ g ⟨0, hk⟩ := by
    have h := hreach (k - i.val) i
    have hsum : i.val + (k - i.val) = k := Nat.add_sub_cancel' (le_of_lt i.isLt)
    have hfin : (⟨(i.val + (k - i.val)) % k, Nat.mod_lt _ hk⟩ : Fin k) = ⟨0, hk⟩ :=
      Fin.ext (by dsimp only; rw [hsum, Nat.mod_self])
    rw [hfin] at h
    exact h
  exact le_antisymm h_dn h_up

omit [DecidableEq CardId] [DecidableEq SlotId] [DecidableEq ScopeId] [DecidableEq ClaimId] in
/-- Tier monotonicity forbids cross-tier supersession cycles: every card on a
directed cycle must share the exact same tier. -/
theorem tier_monotone_cycle_constant_tier {k : ℕ} (hk : 0 < k)
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (f : Fin k → AbstractCard CardId SlotId ScopeId ClaimId)
    (hmono : TierMonotoneSupersession S)
    (hcyc : HasDirectedSupersessionCycle hk S f) :
    ∀ i : Fin k, (f i).tier = (f ⟨0, hk⟩).tier :=
  monotone_along_cycle hk (fun i => (f i).tier) (fun i =>
    hmono (f i) (hcyc.1 i)
      (f ⟨(i.val + 1) % k, Nat.mod_lt _ hk⟩)
      (hcyc.1 ⟨(i.val + 1) % k, Nat.mod_lt _ hk⟩)
      (hcyc.2 i))

omit [DecidableEq CardId] [DecidableEq SlotId] [DecidableEq ScopeId] [DecidableEq ClaimId] in
/-- Timestamp monotonicity forces every card on a directed cycle to share the
same timestamp, isolating cross-publisher equal-timestamp same-tier cycles as
the minimal edge case permitted by the local edge checks in
`pleio/platonic_wta.py:759-775`. -/
theorem time_monotone_cycle_constant_ts {k : ℕ} (hk : 0 < k)
    (ts : CardId → ℕ)
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (f : Fin k → AbstractCard CardId SlotId ScopeId ClaimId)
    (hmono : TimeMonotoneSupersession ts S)
    (hcyc : HasDirectedSupersessionCycle hk S f) :
    ∀ i : Fin k, ts (f i).id = ts (f ⟨0, hk⟩).id :=
  monotone_along_cycle hk (fun i => ts (f i).id) (fun i =>
    hmono (f i) (hcyc.1 i)
      (f ⟨(i.val + 1) % k, Nat.mod_lt _ hk⟩)
      (hcyc.1 ⟨(i.val + 1) % k, Nat.mod_lt _ hk⟩)
      (hcyc.2 i))

/-- **Impossibility of naive subset-dropping cycle quarantine (zero `sorry`).**
If `A = {d, v}` (where `d` supersedes external `e` and victim `v`) and `B = {e}`
(where `e` supersedes `d`), both `A` and `B` are acyclic and `v` is superseded
in `A`, yet ANY subset-dropping quarantine that removes the whole closed cycle
`{d, e}` drops `v`'s tombstone and restores `finalizeStamp _ v = .fact`. -/
theorem naive_cycle_quarantine_breaks_tombstone_monotone :
    let d : AbstractCard ℕ ℕ ℕ ℕ := ⟨0, 2, false, false, none, 0, ∅, {1, 2}⟩
    let e : AbstractCard ℕ ℕ ℕ ℕ := ⟨1, 2, false, false, none, 1, ∅, {0}⟩
    let v : AbstractCard ℕ ℕ ℕ ℕ := ⟨2, 2, false, false, none, 2, ∅, ∅⟩
    let A : Finset (AbstractCard ℕ ℕ ℕ ℕ) := {d, v}
    let B : Finset (AbstractCard ℕ ℕ ℕ ℕ) := {e}
    IsAcyclicSupersession A ∧
    IsAcyclicSupersession B ∧
    isSuperseded A v ∧
    HasClosedSupersessionCycle (A ∪ B) {d, e} ∧
    ∀ (quarantine : Finset (AbstractCard ℕ ℕ ℕ ℕ) → Finset (AbstractCard ℕ ℕ ℕ ℕ)),
      quarantine (A ∪ B) ⊆ A ∪ B →
      d ∉ quarantine (A ∪ B) →
      e ∉ quarantine (A ∪ B) →
      ¬ isSuperseded (quarantine (A ∪ B)) v ∧ finalizeStamp (quarantine (A ∪ B)) v = .fact := by
  intro d e v A B
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · intro k hk f ⟨hmem, hstep⟩
    have h0 := hstep ⟨0, hk⟩
    have h1 := hstep ⟨(0 + 1) % k, Nat.mod_lt _ hk⟩
    have hmid_in : f ⟨(0 + 1) % k, Nat.mod_lt _ hk⟩ = d ∨ f ⟨(0 + 1) % k, Nat.mod_lt _ hk⟩ = v := by
      simpa [A] using hmem ⟨(0 + 1) % k, Nat.mod_lt _ hk⟩
    have h0_in : f ⟨0, hk⟩ = d ∨ f ⟨0, hk⟩ = v := by
      simpa [A] using hmem ⟨0, hk⟩
    rcases hmid_in with hmd | hmv
    · rw [hmd] at h0
      rcases h0_in with hfd | hfv
      · rw [hfd] at h0; simp [d] at h0
      · rw [hfv] at h0
        -- f 1 = d, so f 2 must supersede d; impossible since neither d nor v has 0 in supersedes.
        have h2_in : f ⟨((0 + 1) % k + 1) % k, Nat.mod_lt _ hk⟩ = d ∨
            f ⟨((0 + 1) % k + 1) % k, Nat.mod_lt _ hk⟩ = v := by
          simpa [A] using hmem ⟨((0 + 1) % k + 1) % k, Nat.mod_lt _ hk⟩
        rw [hmd] at h1
        rcases h2_in with h2d | h2v
        · rw [h2d] at h1; simp [d] at h1
        · rw [h2v] at h1; simp [d, v] at h1
    · rw [hmv] at h0; simp [v] at h0
  · intro k hk f ⟨hmem, hstep⟩
    have h0 := hstep ⟨0, hk⟩
    have h0_eq : f ⟨0, hk⟩ = e := by simpa [B] using hmem ⟨0, hk⟩
    have h1_eq : f ⟨(0 + 1) % k, Nat.mod_lt _ hk⟩ = e := by
      simpa [B] using hmem ⟨(0 + 1) % k, Nat.mod_lt _ hk⟩
    rw [h0_eq, h1_eq] at h0; simp [e] at h0
  · exact Or.inr ⟨d, by simp [A], by simp [d, v]⟩
  · refine ⟨?_, ⟨d, by simp⟩, ?_⟩
    · intro x hx
      simp only [Finset.mem_insert, Finset.mem_singleton] at hx
      rcases hx with rfl | rfl <;> simp [A, B]
    · intro c hc
      simp only [Finset.mem_insert, Finset.mem_singleton] at hc
      rcases hc with rfl | rfl
      · exact ⟨e, by simp, by simp [d, e]⟩
      · exact ⟨d, by simp, by simp [d, e]⟩
  · intro quarantine hsub hd_out he_out
    have hnot : ¬ isSuperseded (quarantine (A ∪ B)) v := by
      rintro (hb | ⟨x, hx, hsup⟩)
      · simp [v] at hb
      · have hxAB : x ∈ A ∪ B := hsub hx
        simp only [A, B, Finset.mem_union, Finset.mem_insert, Finset.mem_singleton] at hxAB
        rcases hxAB with (rfl | rfl) | rfl
        · exact hd_out hx
        · simp [v] at hsup
        · exact he_out hx
    exact ⟨hnot, by simp [finalizeStamp, hnot, v]⟩

/-- Freeze outgoing `supersedes` edges from `C` into intrinsic `baseSuperseded`. -/
def freezeFrom
    (C : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (x : AbstractCard CardId SlotId ScopeId ClaimId) :
    AbstractCard CardId SlotId ScopeId ClaimId :=
  { x with baseSuperseded := x.baseSuperseded || decide (∃ d ∈ C, x.id ∈ d.supersedes) }

/-- Sticky cycle quarantine: drop `C` from `S` after freezing its outgoing edges
into `baseSuperseded` on `S \ C`. -/
def quarantineSticky
    (S C : Finset (AbstractCard CardId SlotId ScopeId ClaimId)) :
    Finset (AbstractCard CardId SlotId ScopeId ClaimId) :=
  (S \ C).image (freezeFrom C)

/-- On an empty cycle set, `quarantineSticky` is the exact identity. -/
theorem sticky_cycle_quarantine_empty
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId)) :
    quarantineSticky S ∅ = S := by
  unfold quarantineSticky
  simp only [Finset.sdiff_empty]
  have hid : freezeFrom (∅ : Finset (AbstractCard CardId SlotId ScopeId ClaimId)) = id := by
    funext x
    cases x
    simp [freezeFrom]
  simp [hid]

/-- Under `by_id` uniqueness, `quarantineSticky S C` drops every `d ∈ C` while
preserving `isSuperseded` for every victim `v ∈ S \ C`. -/
theorem sticky_cycle_quarantine_preserves_tombstone
    (S C : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (huniq : ∀ a ∈ S, ∀ b ∈ S, a.id = b.id → a = b)
    (hC : C ⊆ S) :
    (∀ d ∈ C, d ∉ quarantineSticky S C) ∧
    (∀ v ∈ S \ C, isSuperseded S v → isSuperseded (quarantineSticky S C) (freezeFrom C v)) := by
  constructor
  · intro d hd hmem
    unfold quarantineSticky at hmem
    rcases Finset.mem_image.mp hmem with ⟨x, hx, heq⟩
    have hxS : x ∈ S := (Finset.mem_sdiff.mp hx).1
    have hx_notC : x ∉ C := (Finset.mem_sdiff.mp hx).2
    have hid : x.id = d.id := by
      have := congrArg (·.id) heq
      simpa [freezeFrom] using this
    exact hx_notC (huniq x hxS d (hC hd) hid ▸ hd)
  · intro v _ hv
    rcases hv with hb | ⟨d, hdS, hsup⟩
    · exact Or.inl (by simp [freezeFrom, hb])
    · by_cases hdC : d ∈ C
      · refine Or.inl ?_
        simp only [freezeFrom, Bool.or_eq_true, decide_eq_true_eq]
        exact Or.inr ⟨d, hdC, hsup⟩
      · refine Or.inr ⟨freezeFrom C d, ?_, ?_⟩
        · exact Finset.mem_image.mpr ⟨d, Finset.mem_sdiff.mpr ⟨hdS, hdC⟩, rfl⟩
        · simpa [freezeFrom] using hsup

/-- **OPEN RUNTIME EQUIVALENCE (scaffolded with `sorry`):**
Formal equivalence between the 3-color DFS loop in `_validate_supersession_dag`
(`pleio/platonic_wta.py:780-801`, under the local edge checks at lines 747-778,
called by `_validate_mounted_dag` at line 1902 before `external_tombstones`
union and invoked by `MultiCartridgeRouter.mount` at line 1947) and
`IsAcyclicSupersession`. -/
theorem dfs_validate_supersession_dag_iff_acyclic
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (dfsAccepts : Finset (AbstractCard CardId SlotId ScopeId ClaimId) → Bool)
    (hspec : ∀ T, dfsAccepts T = true ↔
      ¬ ∃ (k : ℕ) (hk : 0 < k) (f : Fin k → AbstractCard CardId SlotId ScopeId ClaimId),
        HasDirectedSupersessionCycle hk T f) :
    dfsAccepts S = true ↔ IsAcyclicSupersession S := by
  sorry

end Cycles

end LaserCortex.ConditionalMemory.SupersessionCycleWIP
