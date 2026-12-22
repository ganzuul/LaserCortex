import Mathlib
import LaserCortex.ConditionalMemory.FirewallDominance

/-!
# SupersessionCycleWIP — Circular-dependency contingency scaffold

> **UPSTREAM WIP ONLY — DO NOT SNAPSHOT TO `engram-lse/certs/`.**
> **DO NOT IMPORT IN `AxiomAudit.lean` OR `LaserCortex.lean`.**

This file records the formal contingency for circular `supersedes` dependencies
in cross-cartridge card merges (`pleio/platonic_wta.py:740-802` and
`MultiCartridgeRouter.mount` at `pleio/platonic_wta.py:1940-1942`):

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
2. **Scaffolded with `sorry` (open policy/monotonicity tradeoff):**
   - `cross_cartridge_cycle_quarantine_vs_tombstone_monotone`: captures the
     tension between transactional mount-time DFS rejection (current runtime)
     and retroactive cycle quarantine (dropping cyclic cards from `S`, which
     can affect `tombstone_monotone` for external victim cards targeted by a
     cyclic poison pill).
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

/-- **OPEN CONTINGENCY (scaffolded with `sorry`):**

`MultiCartridgeRouter.mount` (`pleio/platonic_wta.py:1940-1942`) currently
enforces global acyclicity transactionally at mount time by calling
`_validate_supersession_dag`, which rejects any cycle with `PlatonicWtaError`.

An alternative cross-cartridge contingency is **retroactive cycle quarantine**
(removing cyclic cards `C` from `S` before evaluating `finalizeStamp`). Because
removing a cyclic card `d ∈ C` also removes its outgoing `supersedes` edge to
any external victim card `v ∉ C`, naive quarantine can violate
`tombstone_monotone` unless outgoing edges from `C` are preserved as tombstones.

This placeholder records the open theorem characterizing a monotone quarantine
operator `quarantine : Finset → Finset` that preserves acyclicity AND agrees
with `finalizeStamp` on all acyclic inputs (`IsAcyclicSupersession S`). -/
theorem cross_cartridge_cycle_quarantine_vs_tombstone_monotone
    (A B : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (quarantine : Finset (AbstractCard CardId SlotId ScopeId ClaimId) →
      Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (hacyc_id : ∀ S, IsAcyclicSupersession S → quarantine S = S)
    (hacyc_out : ∀ S, IsAcyclicSupersession (quarantine S))
    (v : AbstractCard CardId SlotId ScopeId ClaimId)
    (hv_sup : isSuperseded A v) :
    isSuperseded (quarantine (A ∪ B)) v := by
  sorry

end Cycles

end LaserCortex.ConditionalMemory.SupersessionCycleWIP
