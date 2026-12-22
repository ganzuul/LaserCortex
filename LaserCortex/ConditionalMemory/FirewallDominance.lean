import Mathlib

/-!
# FirewallDominance — Card-DAG tombstones, scoped veto firewall, split-conformal & Channel I-Diff envelopes

Lean-first formalization of the discrete safety firewall in
`pleio/platonic_wta.py` (`_finalize_card_dag`, `merge_card_sets`,
`resolve_scoped_verdicts`, `ConformalNullCalibrator`) together with tight
certified envelopes for the planned `Channel I-Diff` semantic router
(`docs/platonic-diffusion-engrams-v2/Neon_on_v2.md`):

1. **Card-DAG monotone tombstones & slot tier precedence (`CM-49`):**
   `tombstone_monotone`, `tombstone_finalize_sticky`,
   `slot_lower_tier_overridden`, `same_claim_top_tier_not_conflict`,
   `missing_slot_not_overridden`, `finalizeStamp_union_comm`,
   `finalizeStamp_union_assoc`, `finalizeStamp_union_idem`.
2. **Oriented scoped tropical-max join-semilattice & end-to-end firewall
   dominance (`CM-50`):**
   `scopeJoin_assoc`, `scopeJoin_comm`, `scopeJoin_idem`,
   `scopeStateOf_union`, `resolveScoped_drops_nonlive`,
   `firewall_no_tombstone_leakage`, `top_tier_conflict_annihilates_active`,
   `higher_active_dominates_conflict`, `empty_scope_conflict_never_dominated`,
   `verdict_partition`, `abstention_zero_injection`, and negative control
   `lower_tier_active_not_annihilated_by_dominated_conflict`.
3. **Exact two-sided split-conformal coverage & FPR bounds (`CM-51`):**
   `conformal_fpr_le_alpha`, `conformal_coverage_ge`,
   `conformal_fpr_exact_injective`, `conformal_coverage_upper_injective`,
   `conformal_min_needed_iff`, `conformal_underpowered_never_accepts`,
   `conformal_perm_fpr_eq_index_fpr`.
4. **Tight epistemic dispersion envelope (`CM-52`):**
   `semDispersion_eq_centroid`, `semDispersion_eq_pairwise_sq`,
   `semDispersion_bounds`, `semDispersion_eq_zero_iff`
   (tightening `Neon_on_v2.md` §2.2's `[0, 2]` to `[0, M / (M - 1)]`, i.e.
   `[0, 4/3]` at `M = 4`).
5. **Top-1 margin preservation & discrete Euler ODE Gronwall bound (`CM-53`):**
   `top1_margin_preserved`, `discrete_gronwall_euler`, `euler_ode_exp_bound`.
6. **Zone-3 simplex convex-hull containment (`CM-54`):**
   `simplex_norm_bound`, `simplex_linear_kernel_preserved`.

All theorems are proved cleanly over exact reals / finite sets with zero
sorries and zero compiler-trust axioms (standard three axioms only:
`propext`, `Classical.choice`, `Quot.sound`).

## Honest boundaries (Hypothesized / Not formalized)

- **Stage-1 partiality:** `_finalize_card_dag` / `merge_card_sets` assume
  valid, hash-consistent card sets. Runtime `PlatonicWtaError` rejections
  (duplicate `card_id` with conflicting `sha256`, cycles, lower-tier
  supersession, temporal/revision inversions, unknown tiers) as well as JSON
  normalization and SHA-256 verification remain outside this module.
- **Stage-2 deduplication & cross-slot scope:** `resolveScoped` models
  deduplicated sets (`Finset`), matching `verdict` and ID-sets in
  `pleio/platonic_wta.py:1756-1844`. As shown by
  `lower_tier_active_not_annihilated_by_dominated_conflict`, Stage-1 slot
  precedence prevents a dominated `T2` conflict from unmasking a `T0` active
  card only when all three share the same `slotKey`; cross-slot `entity:` /
  `alias:` couplings remain an explicit architectural boundary.
- **Split-conformal sign & runtime edges:** `conformalPValue` matches
  `ConformalNullCalibrator.p_value` (`(1 + #{null >= score}) / (m + 1)`),
  where higher score means stronger evidence (the inverse sign of
  `Neon_on_v2.md` §2.3's nonconformity score). It certifies null abstention
  / specificity under finite exchangeability, not positive-query recall;
  empirical exchangeability, FP64 `np.searchsorted`, and non-finite `1.0`
  fallback remain outside this module.
- **ODE Gronwall scope:** `discrete_gronwall_euler` and `euler_ode_exp_bound`
  certify the abstract Gronwall recurrence only; the velocity network's
  Lipschitz constant `L`, local error `ε`, and post-integration unit-sphere
  projection remain empirical.
- **Zone-3 guard scope:** `abstention_zero_injection` certifies the pure
  specification guard (`if verdict = active ∧ conformalOk = true then x + Δ else x`),
  not unbuilt PyTorch Zone-3 runtime code.

Register: `engram-lse/docs/CLAIMS.md` (`CM-49`–`CM-54`).
-/

namespace LaserCortex.ConditionalMemory.FirewallDominance

open scoped BigOperators

/-! ### 1. Card-DAG Monotone Tombstones & Slot Tier Precedence (`CM-49`) -/

inductive CardStamp where
  | fact
  | open_
  | conflict
  | overridden
  | superseded
  deriving DecidableEq, Repr

def stampRank : CardStamp → ℕ
  | .fact       => 0
  | .open_      => 1
  | .conflict   => 2
  | .overridden => 3
  | .superseded => 4

structure AbstractCard (CardId SlotId ScopeId ClaimId : Type*) where
  id             : CardId
  tier           : ℕ
  baseSuperseded : Bool
  isOpen         : Bool
  slotKey        : Option SlotId
  claim          : ClaimId
  scopes         : Finset ScopeId
  supersedes     : Finset CardId
  deriving DecidableEq

section CardDAG

variable {CardId SlotId ScopeId ClaimId : Type*}
  [DecidableEq CardId] [DecidableEq SlotId] [DecidableEq ScopeId] [DecidableEq ClaimId]

/-- A card is superseded iff it carries a sticky intrinsic tombstone or is
targeted by a `supersedes` edge in `S`. -/
def isSuperseded
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c : AbstractCard CardId SlotId ScopeId ClaimId) : Prop :=
  c.baseSuperseded = true ∨ ∃ d ∈ S, c.id ∈ d.supersedes

instance instDecidableIsSuperseded
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c : AbstractCard CardId SlotId ScopeId ClaimId) : Decidable (isSuperseded S c) :=
  inferInstanceAs (Decidable (c.baseSuperseded = true ∨ ∃ d ∈ S, c.id ∈ d.supersedes))

/-- Non-superseded cards in `S` sharing slot `s`. -/
def slotPeers
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (s : SlotId) : Finset (AbstractCard CardId SlotId ScopeId ClaimId) :=
  S.filter (fun d => ¬ isSuperseded S d ∧ d.slotKey = some s)

/-- Canonical Stage-1 stamp matching `_finalize_card_dag(..., recompute_derived_stamps=True)`. -/
def finalizeStamp
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c : AbstractCard CardId SlotId ScopeId ClaimId) : CardStamp :=
  if isSuperseded S c then
    .superseded
  else
    match c.slotKey with
    | none => if c.isOpen then .open_ else .fact
    | some s =>
        if ∃ d ∈ slotPeers S s, c.tier < d.tier then
          .overridden
        else if ∃ d ∈ slotPeers S s, d.tier = c.tier ∧ d.claim ≠ c.claim then
          .conflict
        else
          if c.isOpen then .open_ else .fact

theorem tombstone_monotone
    (A B : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c : AbstractCard CardId SlotId ScopeId ClaimId)
    (h : isSuperseded A c) : isSuperseded (A ∪ B) c := by
  rcases h with hb | ⟨d, hd, hsup⟩
  · exact Or.inl hb
  · exact Or.inr ⟨d, Finset.mem_union_left B hd, hsup⟩

theorem tombstone_finalize_sticky
    (A B : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c : AbstractCard CardId SlotId ScopeId ClaimId)
    (h : isSuperseded A c) : finalizeStamp (A ∪ B) c = .superseded := by
  simp [finalizeStamp, tombstone_monotone A B c h]

theorem slot_lower_tier_overridden
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c d : AbstractCard CardId SlotId ScopeId ClaimId) (s : SlotId)
    (hc_live : ¬ isSuperseded S c) (hc_slot : c.slotKey = some s)
    (hd_mem : d ∈ S) (hd_live : ¬ isSuperseded S d) (hd_slot : d.slotKey = some s)
    (htier : c.tier < d.tier) : finalizeStamp S c = .overridden := by
  have hd_peer : d ∈ slotPeers S s := Finset.mem_filter.mpr ⟨hd_mem, hd_live, hd_slot⟩
  unfold finalizeStamp
  simp [hc_live, hc_slot, show ∃ x ∈ slotPeers S s, c.tier < x.tier from ⟨d, hd_peer, htier⟩]

theorem same_claim_top_tier_not_conflict
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c : AbstractCard CardId SlotId ScopeId ClaimId) (s : SlotId)
    (hc_live : ¬ isSuperseded S c) (hc_slot : c.slotKey = some s)
    (htop : ∀ d ∈ slotPeers S s, d.tier ≤ c.tier)
    (hclaim : ∀ d ∈ slotPeers S s, d.tier = c.tier → d.claim = c.claim) :
    finalizeStamp S c = (if c.isOpen then .open_ else .fact) := by
  have hno_hi : ¬ ∃ d ∈ slotPeers S s, c.tier < d.tier := by
    rintro ⟨d, hd, hlt⟩; exact not_lt_of_ge (htop d hd) hlt
  have hno_conf : ¬ ∃ d ∈ slotPeers S s, d.tier = c.tier ∧ d.claim ≠ c.claim := by
    rintro ⟨d, hd, heq, hne⟩; exact hne (hclaim d hd heq)
  unfold finalizeStamp
  simp [hc_live, hc_slot, hno_hi, hno_conf]

theorem missing_slot_not_overridden
    (S : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c : AbstractCard CardId SlotId ScopeId ClaimId)
    (hc_live : ¬ isSuperseded S c) (hc_slot : c.slotKey = none) :
    finalizeStamp S c ≠ .overridden ∧ finalizeStamp S c ≠ .conflict := by
  unfold finalizeStamp
  simp only [hc_live, ↓reduceIte, hc_slot]
  cases c.isOpen <;> decide

theorem finalizeStamp_union_comm
    (A B : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c : AbstractCard CardId SlotId ScopeId ClaimId) :
    finalizeStamp (A ∪ B) c = finalizeStamp (B ∪ A) c := by
  rw [Finset.union_comm]

theorem finalizeStamp_union_assoc
    (A B C : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c : AbstractCard CardId SlotId ScopeId ClaimId) :
    finalizeStamp ((A ∪ B) ∪ C) c = finalizeStamp (A ∪ (B ∪ C)) c := by
  rw [Finset.union_assoc]

theorem finalizeStamp_union_idem
    (A : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c : AbstractCard CardId SlotId ScopeId ClaimId) :
    finalizeStamp (A ∪ A) c = finalizeStamp A c := by
  rw [Finset.union_idempotent]

end CardDAG

/-! ### 2. Scoped Tropical-Max Join-Semilattice & Firewall Dominance (`CM-50`) -/

abbrev ScopeState := Option (ℕ × Bool)

/-- Associative, commutative, idempotent tropical-max join over `(tier, has_conflict_at_max)`. -/
def scopeJoin : ScopeState → ScopeState → ScopeState
  | none, b => b
  | a, none => a
  | some (t₁, c₁), some (t₂, c₂) =>
      if t₂ < t₁ then some (t₁, c₁)
      else if t₁ < t₂ then some (t₂, c₂)
      else some (t₁, c₁ || c₂)

theorem scopeJoin_comm (a b : ScopeState) : scopeJoin a b = scopeJoin b a := by
  cases a with
  | none => cases b <;> rfl
  | some p =>
      cases b with
      | none => rfl
      | some q =>
          rcases p with ⟨t₁, c₁⟩; rcases q with ⟨t₂, c₂⟩
          simp only [scopeJoin]
          by_cases h1 : t₂ < t₁
          · have h2 : ¬ t₁ < t₂ := by omega
            simp [h1, h2]
          · by_cases h2 : t₁ < t₂
            · simp [h1, h2]
            · have heq : t₁ = t₂ := by omega
              subst heq
              simp [Bool.or_comm]

theorem scopeJoin_idem (a : ScopeState) : scopeJoin a a = a := by
  cases a with
  | none => rfl
  | some p =>
      rcases p with ⟨t, c⟩
      simp [scopeJoin]

private theorem scopeJoin_none_right (a : ScopeState) : scopeJoin a none = a := by
  cases a <;> rfl

theorem scopeJoin_assoc (a b c : ScopeState) :
    scopeJoin (scopeJoin a b) c = scopeJoin a (scopeJoin b c) := by
  cases a with
  | none => cases b <;> cases c <;> rfl
  | some p =>
      cases b with
      | none => cases c <;> rfl
      | some q =>
          cases c with
          | none => simp [scopeJoin_none_right]
          | some r =>
              rcases p with ⟨t₁, c₁⟩; rcases q with ⟨t₂, c₂⟩; rcases r with ⟨t₃, c₃⟩
              simp only [scopeJoin]
              by_cases h12 : t₂ < t₁ <;> by_cases h21 : t₁ < t₂ <;>
                by_cases h23 : t₃ < t₂ <;> by_cases h32 : t₂ < t₃ <;>
                by_cases h13 : t₃ < t₁ <;> by_cases h31 : t₁ < t₃ <;>
                simp [h12, h21, h23, h32, h13, h31, Bool.or_assoc] <;> omega

def isStage2Eligible : CardStamp → Bool
  | .fact     => true
  | .open_    => true
  | .conflict => true
  | _         => false

inductive FirewallVerdict where
  | active
  | abstainConflict
  | noHit
  deriving DecidableEq, Repr

/-- Pure Zone-3 specification guard: non-active verdict or rejected conformal gate
emits exact zero residual perturbation (`x + 0 = x`). -/
def guardedInject {E : Type*} [Add E] (v : FirewallVerdict) (conformalOk : Bool)
    (x Δ : E) : E :=
  if v = .active ∧ conformalOk = true then x + Δ else x

theorem abstention_zero_injection {E : Type*} [Add E] (v : FirewallVerdict)
    (conformalOk : Bool) (x Δ : E) (h : v ≠ .active ∨ conformalOk = false) :
    guardedInject v conformalOk x Δ = x := by
  unfold guardedInject
  rcases h with hv | hc
  · simp [hv]
  · simp [hc]

section ScopedFirewall

variable {C ScopeId : Type*} [DecidableEq C] [DecidableEq ScopeId]

/-- Stage-2 eligible cards in `R` whose scope contains `s`. -/
def eligibleAt (stampOf : C → CardStamp) (scopesOf : C → Finset ScopeId)
    (R : Finset C) (s : ScopeId) : Finset C :=
  R.filter (fun c => isStage2Eligible (stampOf c) = true ∧ s ∈ scopesOf c)

/-- Tropical-max scope state `(max_tier, has_conflict_at_max)` at scope `s`. -/
def scopeStateOf (stampOf : C → CardStamp) (tierOf : C → ℕ)
    (scopesOf : C → Finset ScopeId) (R : Finset C) (s : ScopeId) : ScopeState :=
  let E := eligibleAt stampOf scopesOf R s
  if h : E.Nonempty then
    let m := E.sup' h tierOf
    some (m, decide (∃ c ∈ E, tierOf c = m ∧ stampOf c = .conflict))
  else
    none

theorem scopeStateOf_union (stampOf : C → CardStamp) (tierOf : C → ℕ)
    (scopesOf : C → Finset ScopeId) (A B : Finset C) (s : ScopeId) :
    scopeStateOf stampOf tierOf scopesOf (A ∪ B) s =
      scopeJoin (scopeStateOf stampOf tierOf scopesOf A s)
        (scopeStateOf stampOf tierOf scopesOf B s) := by
  have hunion : eligibleAt stampOf scopesOf (A ∪ B) s =
      eligibleAt stampOf scopesOf A s ∪ eligibleAt stampOf scopesOf B s := by
    unfold eligibleAt
    exact Finset.filter_union _ A B
  unfold scopeStateOf
  rw [hunion]
  set EA := eligibleAt stampOf scopesOf A s
  set EB := eligibleAt stampOf scopesOf B s
  by_cases hA : EA.Nonempty
  · by_cases hB : EB.Nonempty
    · have hAB : (EA ∪ EB).Nonempty := hA.mono Finset.subset_union_left
      simp only [hA, hB, hAB, ↓reduceDIte, scopeJoin]
      have hsup : (EA ∪ EB).sup' hAB tierOf = max (EA.sup' hA tierOf) (EB.sup' hB tierOf) :=
        Finset.sup'_union hA hB tierOf
      rw [hsup]
      set mA := EA.sup' hA tierOf
      set mB := EB.sup' hB tierOf
      by_cases hlt1 : mB < mA
      · have hmax : max mA mB = mA := max_eq_left (le_of_lt hlt1)
        simp only [hlt1, ↓reduceIte, hmax]
        congr 1; congr 1
        refine decide_eq_decide.mpr ⟨?_, ?_⟩
        · rintro ⟨c, hc, htc, hsc⟩
          rcases Finset.mem_union.mp hc with hcA | hcB
          · exact ⟨c, hcA, htc, hsc⟩
          · have : tierOf c ≤ mB := Finset.le_sup' tierOf hcB
            omega
        · rintro ⟨c, hcA, htc, hsc⟩
          exact ⟨c, Finset.mem_union_left EB hcA, htc, hsc⟩
      · by_cases hlt2 : mA < mB
        · have hmax : max mA mB = mB := max_eq_right (le_of_lt hlt2)
          simp only [hlt1, hlt2, ↓reduceIte, hmax]
          congr 1; congr 1
          refine decide_eq_decide.mpr ⟨?_, ?_⟩
          · rintro ⟨c, hc, htc, hsc⟩
            rcases Finset.mem_union.mp hc with hcA | hcB
            · have : tierOf c ≤ mA := Finset.le_sup' tierOf hcA
              omega
            · exact ⟨c, hcB, htc, hsc⟩
          · rintro ⟨c, hcB, htc, hsc⟩
            exact ⟨c, Finset.mem_union_right EA hcB, htc, hsc⟩
        · have heq : mA = mB := by omega
          have hmax : max mA mB = mA := max_eq_left (by omega)
          simp only [hlt1, hlt2, ↓reduceIte, hmax]
          congr 1; congr 1
          rw [← Bool.decide_or]
          refine decide_eq_decide.mpr ⟨?_, ?_⟩
          · rintro ⟨c, hc, htc, hsc⟩
            rcases Finset.mem_union.mp hc with hcA | hcB
            · exact Or.inl ⟨c, hcA, htc, hsc⟩
            · exact Or.inr ⟨c, hcB, by omega, hsc⟩
          · rintro (⟨c, hcA, htc, hsc⟩ | ⟨c, hcB, htc, hsc⟩)
            · exact ⟨c, Finset.mem_union_left EB hcA, htc, hsc⟩
            · exact ⟨c, Finset.mem_union_right EA hcB, by omega, hsc⟩
    · have hEB_emp : EB = ∅ := Finset.not_nonempty_iff_eq_empty.mp hB
      simp [hA, hB, hEB_emp, scopeJoin]
  · have hEA_emp : EA = ∅ := Finset.not_nonempty_iff_eq_empty.mp hA
    simp [hA, hEA_emp, scopeJoin]

noncomputable def effectiveActive (stampOf : C → CardStamp) (tierOf : C → ℕ)
    (scopesOf : C → Finset ScopeId) (R : Finset C) : Finset C := by
  classical
  exact R.filter (fun c =>
    (stampOf c = .fact ∨ stampOf c = .open_) ∧
    ¬ ∃ s ∈ scopesOf c,
        match scopeStateOf stampOf tierOf scopesOf R s with
        | some (mt, true) => tierOf c ≤ mt
        | _ => false)

noncomputable def effectiveConflicts (stampOf : C → CardStamp) (tierOf : C → ℕ)
    (scopesOf : C → Finset ScopeId) (R : Finset C) : Finset C := by
  classical
  exact R.filter (fun c =>
    stampOf c = .conflict ∧
    ¬ ((scopesOf c).Nonempty ∧
       ∀ s ∈ scopesOf c,
         match scopeStateOf stampOf tierOf scopesOf R s with
         | some (mt, false) => tierOf c < mt
         | _ => false))

noncomputable def firewallVerdict (stampOf : C → CardStamp) (tierOf : C → ℕ)
    (scopesOf : C → Finset ScopeId) (R : Finset C) : FirewallVerdict := by
  classical
  exact if (effectiveActive stampOf tierOf scopesOf R).Nonempty then .active
  else if (effectiveConflicts stampOf tierOf scopesOf R).Nonempty then .abstainConflict
  else .noHit

theorem resolveScoped_drops_nonlive (stampOf : C → CardStamp) (tierOf : C → ℕ)
    (scopesOf : C → Finset ScopeId) (R : Finset C) (c : C)
    (h : stampOf c = .superseded ∨ stampOf c = .overridden) :
    c ∉ effectiveActive stampOf tierOf scopesOf R ∧
    c ∉ effectiveConflicts stampOf tierOf scopesOf R := by
  classical
  unfold effectiveActive effectiveConflicts
  constructor
  · intro hc
    have hst := (Finset.mem_filter.mp hc).2.1
    rcases h with hs | ho <;> rcases hst with hf | ho' <;> simp_all
  · intro hc
    have hst := (Finset.mem_filter.mp hc).2.1
    rcases h with hs | ho <;> simp_all

theorem top_tier_conflict_annihilates_active (stampOf : C → CardStamp) (tierOf : C → ℕ)
    (scopesOf : C → Finset ScopeId) (R : Finset C) (k h : C) (s : ScopeId)
    (hk_mem : k ∈ R) (hk_conf : stampOf k = .conflict) (hsk : s ∈ scopesOf k)
    (hk_max : ∀ x ∈ eligibleAt stampOf scopesOf R s, tierOf x ≤ tierOf k)
    (hsh : s ∈ scopesOf h) :
    h ∉ effectiveActive stampOf tierOf scopesOf R := by
  classical
  have hk_el : k ∈ eligibleAt stampOf scopesOf R s :=
    Finset.mem_filter.mpr ⟨hk_mem, by simp [hk_conf, isStage2Eligible], hsk⟩
  have hne : (eligibleAt stampOf scopesOf R s).Nonempty := ⟨k, hk_el⟩
  have hsup_eq : (eligibleAt stampOf scopesOf R s).sup' hne tierOf = tierOf k :=
    le_antisymm (Finset.sup'_le hne tierOf hk_max) (Finset.le_sup' tierOf hk_el)
  have hstate : scopeStateOf stampOf tierOf scopesOf R s = some (tierOf k, true) := by
    unfold scopeStateOf
    simp only [hne, ↓reduceDIte, hsup_eq]
    congr 1; congr 1
    exact decide_eq_true ⟨k, hk_el, rfl, hk_conf⟩
  intro hh
  unfold effectiveActive at hh
  rcases (Finset.mem_filter.mp hh).2 with ⟨hh_st, hh_not⟩
  have hh_mem : h ∈ R := (Finset.mem_filter.mp hh).1
  have hh_el : h ∈ eligibleAt stampOf scopesOf R s := by
    refine Finset.mem_filter.mpr ⟨hh_mem, ?_, hsh⟩
    rcases hh_st with hf | ho
    · simp [hf, isStage2Eligible]
    · simp [ho, isStage2Eligible]
  apply hh_not
  refine ⟨s, hsh, ?_⟩
  rw [hstate]
  exact hk_max h hh_el

theorem higher_active_dominates_conflict (stampOf : C → CardStamp) (tierOf : C → ℕ)
    (scopesOf : C → Finset ScopeId) (R : Finset C) (k : C)
    (hk_nonempty : (scopesOf k).Nonempty)
    (hdom : ∀ s ∈ scopesOf k, ∃ mt,
      scopeStateOf stampOf tierOf scopesOf R s = some (mt, false) ∧ tierOf k < mt) :
    k ∉ effectiveConflicts stampOf tierOf scopesOf R := by
  classical
  intro hk
  unfold effectiveConflicts at hk
  rcases (Finset.mem_filter.mp hk).2 with ⟨_, hnot⟩
  apply hnot
  refine ⟨hk_nonempty, fun s hs => ?_⟩
  rcases hdom s hs with ⟨mt, hst, hlt⟩
  rw [hst]
  exact hlt

theorem empty_scope_conflict_never_dominated (stampOf : C → CardStamp) (tierOf : C → ℕ)
    (scopesOf : C → Finset ScopeId) (R : Finset C) (k : C)
    (hk_mem : k ∈ R) (hk_conf : stampOf k = .conflict) (hk_emp : scopesOf k = ∅) :
    k ∈ effectiveConflicts stampOf tierOf scopesOf R := by
  classical
  unfold effectiveConflicts
  refine Finset.mem_filter.mpr ⟨hk_mem, hk_conf, ?_⟩
  simp [hk_emp]

theorem verdict_partition (stampOf : C → CardStamp) (tierOf : C → ℕ)
    (scopesOf : C → Finset ScopeId) (R : Finset C) :
    (firewallVerdict stampOf tierOf scopesOf R = .active ↔
      (effectiveActive stampOf tierOf scopesOf R).Nonempty) ∧
    (firewallVerdict stampOf tierOf scopesOf R = .abstainConflict ↔
      ¬ (effectiveActive stampOf tierOf scopesOf R).Nonempty ∧
      (effectiveConflicts stampOf tierOf scopesOf R).Nonempty) ∧
    (firewallVerdict stampOf tierOf scopesOf R = .noHit ↔
      ¬ (effectiveActive stampOf tierOf scopesOf R).Nonempty ∧
      ¬ (effectiveConflicts stampOf tierOf scopesOf R).Nonempty) := by
  unfold firewallVerdict
  by_cases ha : (effectiveActive stampOf tierOf scopesOf R).Nonempty
  · simp [ha]
  · by_cases hc : (effectiveConflicts stampOf tierOf scopesOf R).Nonempty
    · simp [ha, hc]
    · simp [ha, hc]

end ScopedFirewall

/-- **End-to-end firewall dominance (Stage 1 + Stage 2):** for *any* lexical
card set `R_lex` and *any* arbitrary/adversarial semantic router candidate set
`R_sem`, composing `finalizeStamp` with `effectiveActive`/`effectiveConflicts`
over `R_lex ∪ R_sem` leaks **zero** tombstoned cards. -/
theorem firewall_no_tombstone_leakage
    {CardId SlotId ScopeId ClaimId : Type*}
    [DecidableEq CardId] [DecidableEq SlotId] [DecidableEq ScopeId] [DecidableEq ClaimId]
    (R_lex R_sem : Finset (AbstractCard CardId SlotId ScopeId ClaimId))
    (c : AbstractCard CardId SlotId ScopeId ClaimId)
    (hc_tomb : isSuperseded R_lex c) :
    let U := R_lex ∪ R_sem
    c ∉ effectiveActive (finalizeStamp U) (·.tier) (·.scopes) U ∧
    c ∉ effectiveConflicts (finalizeStamp U) (·.tier) (·.scopes) U := by
  intro U
  exact resolveScoped_drops_nonlive (finalizeStamp U) (·.tier) (·.scopes) U c
    (Or.inl (tombstone_finalize_sticky R_lex R_sem c hc_tomb))

/-- **Negative control (cross-slot `entity:`/`alias:` boundary):** in Stage 2
(`resolve_scoped_verdicts`), a `T4` active card dominates a `T2` conflict card
on scope `0`, so a `T0` active card sharing scope `0` is **not** annihilated at
Stage 2. Stage-1 slot-level `overridden` eliminates `T0` only when all three
share the same `slotKey` (never across different or missing `slotKey`s). -/
theorem lower_tier_active_not_annihilated_by_dominated_conflict :
    let cT4 : AbstractCard ℕ ℕ ℕ ℕ := ⟨0, 4, false, false, some 0, 0, {0}, ∅⟩
    let cT2 : AbstractCard ℕ ℕ ℕ ℕ := ⟨1, 2, false, false, some 1, 1, {0}, ∅⟩
    let cT0 : AbstractCard ℕ ℕ ℕ ℕ := ⟨2, 0, false, false, some 2, 2, {0}, ∅⟩
    let R : Finset (AbstractCard ℕ ℕ ℕ ℕ) := {cT4, cT2, cT0}
    let stOf : AbstractCard ℕ ℕ ℕ ℕ → CardStamp := fun c => if c.id = 1 then .conflict else .fact
    cT2 ∉ effectiveConflicts stOf (·.tier) (·.scopes) R ∧
    cT0 ∈ effectiveActive stOf (·.tier) (·.scopes) R := by
  intro cT4 cT2 cT0 R stOf
  have hE : eligibleAt stOf (·.scopes) R 0 = R := by
    ext x
    simp only [eligibleAt, Finset.mem_filter, and_iff_left_iff_imp]
    intro hx
    simp only [R, Finset.mem_insert, Finset.mem_singleton] at hx
    rcases hx with rfl | rfl | rfl <;> simp [stOf, isStage2Eligible, cT4, cT2, cT0]
  have hstate : scopeStateOf stOf (·.tier) (·.scopes) R 0 = some (4, false) := by
    unfold scopeStateOf
    rw [hE]
    have hne : R.Nonempty := ⟨cT4, by simp [R]⟩
    simp only [hne, ↓reduceDIte]
    have hsup : R.sup' hne (·.tier) = 4 := by
      refine le_antisymm ?_ (Finset.le_sup' (·.tier) (by simp [R] : cT4 ∈ R))
      refine Finset.sup'_le hne _ fun x hx => ?_
      simp only [R, Finset.mem_insert, Finset.mem_singleton] at hx
      rcases hx with rfl | rfl | rfl <;> simp [cT4, cT2, cT0]
    rw [hsup]
    have hno : ¬ ∃ c ∈ R, c.tier = 4 ∧ stOf c = .conflict := by
      rintro ⟨x, hx, ht, hs⟩
      simp only [R, Finset.mem_insert, Finset.mem_singleton] at hx
      rcases hx with rfl | rfl | rfl <;> simp [stOf, cT4, cT2, cT0] at ht hs
    rw [decide_eq_false hno]
  constructor
  · refine higher_active_dominates_conflict stOf (·.tier) (·.scopes) R cT2 ⟨0, by simp [cT2]⟩ ?_
    intro s hs
    simp only [cT2, Finset.mem_singleton] at hs
    subst hs
    exact ⟨4, hstate, by simp [cT2]⟩
  · classical
    unfold effectiveActive
    refine Finset.mem_filter.mpr ⟨by simp [R], Or.inl (by simp [stOf, cT0]), ?_⟩
    rintro ⟨s, hs, hbad⟩
    simp only [cT0, Finset.mem_singleton] at hs
    subst hs
    rw [hstate] at hbad
    simp at hbad

/-! ### 3. Exact Two-Sided Split-Conformal Coverage & FPR Bounds (`CM-51`) -/

/-- Exact finite-sample split-conformal p-value matching `ConformalNullCalibrator.p_value`:
`(1 + #{null >= score}) / (m + 1)`. -/
noncomputable def conformalPValue {m : ℕ} (s : Fin (m + 1) → ℝ) (i : Fin (m + 1)) : ℝ :=
  ((Finset.univ.filter (fun j : Fin (m + 1) => s i ≤ s j)).card : ℝ) / ((m + 1 : ℕ) : ℝ)

/-- Index-average false-positive rate `#{i | p(s, i) ≤ α} / (m + 1)`. -/
noncomputable def conformalIndexFPR {m : ℕ} (s : Fin (m + 1) → ℝ) (α : ℝ) : ℝ :=
  ((Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α)).card : ℝ) / ((m + 1 : ℕ) : ℝ)

/-- Index-average null abstention / coverage rate `#{i | α < p(s, i)} / (m + 1)`. -/
noncomputable def conformalNullCoverage {m : ℕ} (s : Fin (m + 1) → ℝ) (α : ℝ) : ℝ :=
  ((Finset.univ.filter (fun i : Fin (m + 1) => α < conformalPValue s i)).card : ℝ) / ((m + 1 : ℕ) : ℝ)

theorem conformal_fpr_le_alpha {m : ℕ} (s : Fin (m + 1) → ℝ) {α : ℝ} (hα : 0 ≤ α) :
    conformalIndexFPR s α ≤ α := by
  unfold conformalIndexFPR
  set A := Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α)
  have hm_pos : (0 : ℝ) < ((m + 1 : ℕ) : ℝ) := by positivity
  by_cases hne : A.Nonempty
  · obtain ⟨i₀, hi₀_mem, hi₀_min⟩ := Finset.exists_min_image A s hne
    have hsub : A ⊆ Finset.univ.filter (fun j : Fin (m + 1) => s i₀ ≤ s j) := fun j hj =>
      Finset.mem_filter.mpr ⟨Finset.mem_univ j, hi₀_min j hj⟩
    have hcard : (A.card : ℝ) ≤ ((Finset.univ.filter (fun j : Fin (m + 1) => s i₀ ≤ s j)).card : ℝ) := by
      exact_mod_cast Finset.card_le_card hsub
    have hp_le : conformalPValue s i₀ ≤ α := (Finset.mem_filter.mp hi₀_mem).2
    exact le_trans (div_le_div_of_nonneg_right hcard (le_of_lt hm_pos)) hp_le
  · have hemp : A = ∅ := Finset.not_nonempty_iff_eq_empty.mp hne
    simp [hemp, hα]

theorem conformal_fpr_add_coverage {m : ℕ} (s : Fin (m + 1) → ℝ) (α : ℝ) :
    conformalIndexFPR s α + conformalNullCoverage s α = 1 := by
  unfold conformalIndexFPR conformalNullCoverage
  have hm_ne : ((m + 1 : ℕ) : ℝ) ≠ 0 := by positivity
  have hcomp : Finset.univ.filter (fun i : Fin (m + 1) => α < conformalPValue s i) =
      (Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α))ᶜ := by
    ext i; simp [not_le]
  rw [hcomp, ← add_div]
  have hsum : (Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α)).card +
      (Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α))ᶜ.card = m + 1 := by
    have := Finset.card_add_card_compl
      (Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α))
    simpa [Fintype.card_fin] using this
  have hsum_r : ((Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α)).card : ℝ) +
      ((Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α))ᶜ.card : ℝ) =
      ((m + 1 : ℕ) : ℝ) := by exact_mod_cast hsum
  rw [hsum_r, div_self hm_ne]

theorem conformal_coverage_ge {m : ℕ} (s : Fin (m + 1) → ℝ) {α : ℝ} (hα : 0 ≤ α) :
    1 - α ≤ conformalNullCoverage s α := by
  have h1 := conformal_fpr_le_alpha s hα
  have h2 := conformal_fpr_add_coverage s α
  linarith

theorem conformal_fpr_exact_injective {m : ℕ} (s : Fin (m + 1) → ℝ)
    (hinj : Function.Injective s) {α : ℝ} (hα0 : 0 ≤ α) (hα1 : α ≤ 1) :
    conformalIndexFPR s α = (Nat.floor (α * ((m + 1 : ℕ) : ℝ)) : ℝ) / ((m + 1 : ℕ) : ℝ) ∧
    α - 1 / ((m + 1 : ℕ) : ℝ) < conformalIndexFPR s α ∧
    conformalIndexFPR s α ≤ α := by
  have hm_pos : (0 : ℝ) < ((m + 1 : ℕ) : ℝ) := by positivity
  set k := Nat.floor (α * ((m + 1 : ℕ) : ℝ))
  have hk_le : k ≤ m + 1 := Nat.floor_le_of_le (by nlinarith)
  -- Order the distinct values strictly ascending via the image Finset
  set S : Finset ℝ := Finset.univ.image s
  have hScard : S.card = m + 1 := by
    rw [Finset.card_image_of_injective _ hinj, Finset.card_fin]
  let e : Fin (m + 1) ↪o ℝ := S.orderEmbOfFin hScard
  have hcard_eq : (Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α)).card = k := by
    -- Biject indices i with ranks r ∈ Fin (m+1) where e r = s i
    have hbij : (Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α)).card =
        (Finset.univ.filter (fun r : Fin (m + 1) => m + 1 - r.val ≤ k)).card := by
      refine Finset.card_bij
        (fun i _ => (Finset.orderIsoOfFin S hScard).symm ⟨s i, Finset.mem_image_of_mem s (Finset.mem_univ i)⟩)
        ?_ ?_ ?_
      · intro i hi
        set r := (Finset.orderIsoOfFin S hScard).symm ⟨s i, Finset.mem_image_of_mem s (Finset.mem_univ i)⟩
        have her : e r = s i := by
          have := (Finset.orderIsoOfFin S hScard).apply_symm_apply
            ⟨s i, Finset.mem_image_of_mem s (Finset.mem_univ i)⟩
          exact congrArg Subtype.val this
        have hcount : (Finset.univ.filter (fun j : Fin (m + 1) => s i ≤ s j)).card = m + 1 - r.val := by
          have hb : (Finset.univ.filter (fun j : Fin (m + 1) => s i ≤ s j)).card =
              (Finset.univ.filter (fun q : Fin (m + 1) => r ≤ q)).card := by
            refine Finset.card_bij
              (fun j _ => (Finset.orderIsoOfFin S hScard).symm ⟨s j, Finset.mem_image_of_mem s (Finset.mem_univ j)⟩)
              ?_ ?_ ?_
            · intro j hj
              have hle : s i ≤ s j := (Finset.mem_filter.mp hj).2
              refine Finset.mem_filter.mpr ⟨Finset.mem_univ _, ?_⟩
              have hej : e ((Finset.orderIsoOfFin S hScard).symm ⟨s j, Finset.mem_image_of_mem s (Finset.mem_univ j)⟩) = s j :=
                congrArg Subtype.val ((Finset.orderIsoOfFin S hScard).apply_symm_apply _)
              exact e.le_iff_le.mp (by rw [her, hej]; exact hle)
            · intro j₁ _ j₂ _ h
              have := congrArg (fun x => (Finset.orderIsoOfFin S hScard x).val) h
              simp only [OrderIso.apply_symm_apply] at this
              exact hinj this
            · intro q hq
              have hrq : r ≤ q := (Finset.mem_filter.mp hq).2
              have hqS : e q ∈ S := Finset.orderEmbOfFin_mem S hScard q
              rcases Finset.mem_image.mp hqS with ⟨j, _, hj⟩
              refine ⟨j, Finset.mem_filter.mpr ⟨Finset.mem_univ j, ?_⟩, ?_⟩
              · rw [hj, ← her]
                exact e.le_iff_le.mpr hrq
              · apply (Finset.orderIsoOfFin S hScard).injective
                apply Subtype.ext
                simp [hj, e]
          rw [hb]
          have hfin : (Finset.univ.filter (fun q : Fin (m + 1) => r ≤ q)) = Finset.Ici r := by
            ext q; simp
          rw [hfin, Fin.card_Ici]
        have hp : conformalPValue s i ≤ α := (Finset.mem_filter.mp hi).2
        unfold conformalPValue at hp
        rw [hcount, div_le_iff₀ hm_pos] at hp
        exact Finset.mem_filter.mpr ⟨Finset.mem_univ r, (Nat.le_floor_iff (by nlinarith)).mpr hp⟩
      · intro i₁ _ i₂ _ h
        have := congrArg (fun x => (Finset.orderIsoOfFin S hScard x).val) h
        simp only [OrderIso.apply_symm_apply] at this
        exact hinj this
      · intro r hr
        have hrS : e r ∈ S := Finset.orderEmbOfFin_mem S hScard r
        rcases Finset.mem_image.mp hrS with ⟨i, _, hi⟩
        have hcount : (Finset.univ.filter (fun j : Fin (m + 1) => s i ≤ s j)).card = m + 1 - r.val := by
          have hb : (Finset.univ.filter (fun j : Fin (m + 1) => s i ≤ s j)).card =
              (Finset.univ.filter (fun q : Fin (m + 1) => r ≤ q)).card := by
            refine Finset.card_bij
              (fun j _ => (Finset.orderIsoOfFin S hScard).symm ⟨s j, Finset.mem_image_of_mem s (Finset.mem_univ j)⟩)
              ?_ ?_ ?_
            · intro j hj
              have hle : s i ≤ s j := (Finset.mem_filter.mp hj).2
              refine Finset.mem_filter.mpr ⟨Finset.mem_univ _, ?_⟩
              have hej : e ((Finset.orderIsoOfFin S hScard).symm ⟨s j, Finset.mem_image_of_mem s (Finset.mem_univ j)⟩) = s j :=
                congrArg Subtype.val ((Finset.orderIsoOfFin S hScard).apply_symm_apply _)
              exact e.le_iff_le.mp (by rw [hi.symm, hej]; exact hle)
            · intro j₁ _ j₂ _ h
              have := congrArg (fun x => (Finset.orderIsoOfFin S hScard x).val) h
              simp only [OrderIso.apply_symm_apply] at this
              exact hinj this
            · intro q hq
              have hrq : r ≤ q := (Finset.mem_filter.mp hq).2
              have hqS : e q ∈ S := Finset.orderEmbOfFin_mem S hScard q
              rcases Finset.mem_image.mp hqS with ⟨j, _, hj⟩
              refine ⟨j, Finset.mem_filter.mpr ⟨Finset.mem_univ j, ?_⟩, ?_⟩
              · rw [hi, hj]; exact e.le_iff_le.mpr hrq
              · apply (Finset.orderIsoOfFin S hScard).injective
                apply Subtype.ext
                simp [hj, e]
          rw [hb]
          have hfin : (Finset.univ.filter (fun q : Fin (m + 1) => r ≤ q)) = Finset.Ici r := by
            ext q; simp
          rw [hfin, Fin.card_Ici]
        have hle_k : m + 1 - r.val ≤ k := (Finset.mem_filter.mp hr).2
        refine ⟨i, ?_, ?_⟩
        · refine Finset.mem_filter.mpr ⟨Finset.mem_univ i, ?_⟩
          unfold conformalPValue
          rw [hcount, div_le_iff₀ hm_pos]
          exact (Nat.le_floor_iff (by nlinarith)).mp hle_k
        · apply (Finset.orderIsoOfFin S hScard).injective
          apply Subtype.ext
          simp [hi, e]
    rw [hbij]
    have hbij2 : (Finset.univ.filter (fun r : Fin (m + 1) => m + 1 - r.val ≤ k)).card =
        (Finset.range k).card := by
      refine Finset.card_bij (fun r _ => m - r.val) ?_ ?_ ?_
      · intro r hr
        have hle : m + 1 - r.val ≤ k := (Finset.mem_filter.mp hr).2
        exact Finset.mem_range.mpr (by omega)
      · intro r₁ _ r₂ _ h
        exact Fin.ext (by omega)
      · intro t ht
        have hlt : t < k := Finset.mem_range.mp ht
        refine ⟨⟨m - t, by omega⟩, Finset.mem_filter.mpr ⟨Finset.mem_univ _, by dsimp; omega⟩, by dsimp; omega⟩
    rw [hbij2, Finset.card_range]
  have heq : conformalIndexFPR s α = (k : ℝ) / ((m + 1 : ℕ) : ℝ) := by
    unfold conformalIndexFPR; rw [hcard_eq]
  refine ⟨heq, ?_, ?_⟩
  · rw [heq, sub_lt_iff_lt_add, ← add_div]
    rw [lt_div_iff₀ hm_pos]
    have hfl := Nat.lt_floor_add_one (α * ((m + 1 : ℕ) : ℝ))
    linarith
  · exact conformal_fpr_le_alpha s hα0

theorem conformal_coverage_upper_injective {m : ℕ} (s : Fin (m + 1) → ℝ)
    (hinj : Function.Injective s) {α : ℝ} (hα0 : 0 ≤ α) (hα1 : α ≤ 1) :
    1 - α ≤ conformalNullCoverage s α ∧
    conformalNullCoverage s α < 1 - α + 1 / ((m + 1 : ℕ) : ℝ) := by
  have ⟨_, hlo, hhi⟩ := conformal_fpr_exact_injective s hinj hα0 hα1
  have hsum := conformal_fpr_add_coverage s α
  exact ⟨by linarith, by linarith⟩

/-- Exact characterization of `ConformalNullCalibrator`'s fail-closed cohort size
`min_needed = max 1 (ceil(1/α) - 1)` in `pleio/platonic_wta.py:1368`. -/
theorem conformal_min_needed_iff {m : ℕ} {α : ℝ} (hα0 : 0 < α) (hα1 : α < 1) :
    m < max 1 (Nat.ceil α⁻¹ - 1) ↔ ((m + 1 : ℕ) : ℝ) * α < 1 := by
  have hceil_ge2 : 2 ≤ Nat.ceil α⁻¹ := by
    have h1 : (1 : ℝ) < α⁻¹ := (one_lt_inv₀ hα0).mpr hα1
    have h2 : 1 < Nat.ceil α⁻¹ := Nat.lt_ceil.mpr (by simpa using h1)
    omega
  rw [max_eq_right (by omega : 1 ≤ Nat.ceil α⁻¹ - 1)]
  have hiff : m < Nat.ceil α⁻¹ - 1 ↔ m + 1 < Nat.ceil α⁻¹ := by omega
  rw [hiff, Nat.lt_ceil]
  constructor
  · intro h
    have hlt : ((m + 1 : ℕ) : ℝ) < α⁻¹ := h
    have : ((m + 1 : ℕ) : ℝ) * α < α⁻¹ * α := mul_lt_mul_of_pos_right hlt hα0
    rwa [inv_mul_cancel₀ (ne_of_gt hα0)] at this
  · intro h
    have : ((m + 1 : ℕ) : ℝ) < 1 / α := (lt_div_iff₀ hα0).mpr h
    rwa [one_div] at this

theorem conformal_underpowered_never_accepts {m : ℕ} (s : Fin (m + 1) → ℝ) {α : ℝ}
    (h : ((m + 1 : ℕ) : ℝ) * α < 1) (i : Fin (m + 1)) :
    ¬ (conformalPValue s i ≤ α) := by
  unfold conformalPValue
  have hm_pos : (0 : ℝ) < ((m + 1 : ℕ) : ℝ) := by positivity
  have hcard_nat : 1 ≤ (Finset.univ.filter (fun j : Fin (m + 1) => s i ≤ s j)).card :=
    Finset.card_pos.mpr ⟨i, Finset.mem_filter.mpr ⟨Finset.mem_univ i, le_refl _⟩⟩
  have hcard : (1 : ℝ) ≤ ((Finset.univ.filter (fun j : Fin (m + 1) => s i ≤ s j)).card : ℝ) := by
    exact_mod_cast hcard_nat
  rw [div_le_iff₀ hm_pos]
  linarith

private theorem conformalPValue_comp_perm {m : ℕ} (s : Fin (m + 1) → ℝ)
    (π : Equiv.Perm (Fin (m + 1))) (t : Fin (m + 1)) :
    conformalPValue (s ∘ π) t = conformalPValue s (π t) := by
  unfold conformalPValue
  congr 1; congr 1
  refine Finset.card_bij (fun j _ => π j) ?_ ?_ ?_
  · intro j hj
    exact Finset.mem_filter.mpr ⟨Finset.mem_univ _, (Finset.mem_filter.mp hj).2⟩
  · intro j₁ _ j₂ _ h; exact π.injective h
  · intro k hk
    refine ⟨π.symm k, Finset.mem_filter.mpr ⟨Finset.mem_univ _, ?_⟩, π.apply_symm_apply k⟩
    simp [(Finset.mem_filter.mp hk).2]

/-- **Finite exchangeability lifting:** the FPR under a uniformly random
permutation `π ∈ Equiv.Perm (Fin (m + 1))` equals `conformalIndexFPR s α` exactly. -/
theorem conformal_perm_fpr_eq_index_fpr {m : ℕ} (s : Fin (m + 1) → ℝ) (α : ℝ) :
    ((Finset.univ.filter (fun π : Equiv.Perm (Fin (m + 1)) =>
        conformalPValue (s ∘ π) (Fin.last m) ≤ α)).card : ℝ) /
      (Fintype.card (Equiv.Perm (Fin (m + 1))) : ℝ) =
    conformalIndexFPR s α := by
  set t := Fin.last m
  let fiber : Fin (m + 1) → Finset (Equiv.Perm (Fin (m + 1))) :=
    fun i => Finset.univ.filter (fun π => π t = i)
  have hfiber_eq : ∀ i₁ i₂ : Fin (m + 1), (fiber i₁).card = (fiber i₂).card := by
    intro i₁ i₂
    refine Finset.card_bij (fun π _ => Equiv.swap i₁ i₂ * π) ?_ ?_ ?_
    · intro π hπ
      have hval : π t = i₁ := (Finset.mem_filter.mp hπ).2
      exact Finset.mem_filter.mpr ⟨Finset.mem_univ _, by simp [Equiv.Perm.mul_apply, hval]⟩
    · intro π₁ _ π₂ _ h
      exact mul_left_cancel h
    · intro π hπ
      have hval : π t = i₂ := (Finset.mem_filter.mp hπ).2
      refine ⟨Equiv.swap i₁ i₂ * π,
        Finset.mem_filter.mpr ⟨Finset.mem_univ _, by simp [Equiv.Perm.mul_apply, hval]⟩,
        by simp [← mul_assoc]⟩
  set F := (fiber 0).card
  have hF_pos : 0 < F := Finset.card_pos.mpr ⟨Equiv.swap t 0,
    Finset.mem_filter.mpr ⟨Finset.mem_univ _, by simp⟩⟩
  have hF_eq : ∀ i : Fin (m + 1), (fiber i).card = F := fun i => hfiber_eq i 0
  have htotal : Fintype.card (Equiv.Perm (Fin (m + 1))) = (m + 1) * F := by
    have hdisj : Set.PairwiseDisjoint (Finset.univ : Finset (Fin (m + 1))) fiber := by
      intro i₁ _ i₂ _ hne
      show Disjoint (fiber i₁) (fiber i₂)
      rw [Finset.disjoint_left]
      intro π h1 h2
      have e1 := (Finset.mem_filter.mp h1).2
      have e2 := (Finset.mem_filter.mp h2).2
      exact hne (e1.symm.trans e2)
    have hunion : Finset.univ.biUnion fiber = Finset.univ := by
      ext π; simp [fiber]
    calc Fintype.card (Equiv.Perm (Fin (m + 1)))
        = (Finset.univ : Finset (Equiv.Perm (Fin (m + 1)))).card := rfl
      _ = (Finset.univ.biUnion fiber).card := by rw [hunion]
      _ = ∑ i : Fin (m + 1), (fiber i).card := Finset.card_biUnion hdisj
      _ = ∑ _i : Fin (m + 1), F := Finset.sum_congr rfl fun i _ => hF_eq i
      _ = (m + 1) * F := by simp [Fintype.card_fin]
  have hnum : (Finset.univ.filter (fun π : Equiv.Perm (Fin (m + 1)) =>
      conformalPValue (s ∘ π) t ≤ α)).card =
      (Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α)).card * F := by
    set G := Finset.univ.filter (fun i : Fin (m + 1) => conformalPValue s i ≤ α)
    have hdisj : Set.PairwiseDisjoint G fiber := by
      intro i₁ _ i₂ _ hne
      show Disjoint (fiber i₁) (fiber i₂)
      rw [Finset.disjoint_left]
      intro π h1 h2
      exact hne ((Finset.mem_filter.mp h1).2.symm.trans (Finset.mem_filter.mp h2).2)
    have hunion : G.biUnion fiber =
        Finset.univ.filter (fun π : Equiv.Perm (Fin (m + 1)) => conformalPValue (s ∘ π) t ≤ α) := by
      ext π
      simp only [Finset.mem_biUnion, Finset.mem_filter, Finset.mem_univ, true_and, fiber, G,
        conformalPValue_comp_perm]
      constructor
      · rintro ⟨i, hi, hπ⟩; rwa [hπ]
      · intro h; exact ⟨π t, h, rfl⟩
    rw [← hunion, Finset.card_biUnion hdisj]
    calc ∑ i ∈ G, (fiber i).card
        = ∑ _i ∈ G, F := Finset.sum_congr rfl fun i _ => hF_eq i
      _ = G.card * F := by simp
  rw [hnum, htotal]
  unfold conformalIndexFPR
  push_cast
  have hF_ne : (F : ℝ) ≠ 0 := by positivity
  rw [mul_div_mul_right _ _ hF_ne]

/-! ### 4. Tight Epistemic Dispersion Envelope (`CM-52`, `Neon_on_v2.md` §2.2) -/

/-- Epistemic dispersion across `M` unit vectors:
`σ_sem = 1 - (∑_{m ≠ m'} ⟨z_m, z_{m'}⟩) / (M (M - 1))`. -/
noncomputable def semDispersion {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (M : ℕ) (z : Fin M → E) : ℝ :=
  1 - (∑ m : Fin M, ∑ m' ∈ Finset.univ.erase m, @inner ℝ E _ (z m) (z m')) /
    ((M : ℝ) * ((M : ℝ) - 1))

private theorem sum_inner_offdiag {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (M : ℕ) (z : Fin M → E) (hunit : ∀ m : Fin M, ‖z m‖ = 1) :
    ∑ m : Fin M, ∑ m' ∈ Finset.univ.erase m, @inner ℝ E _ (z m) (z m') =
      ‖∑ m : Fin M, z m‖ ^ 2 - (M : ℝ) := by
  have htot : ‖∑ m : Fin M, z m‖ ^ 2 = ∑ m : Fin M, ∑ m' : Fin M, @inner ℝ E _ (z m) (z m') := by
    rw [← real_inner_self_eq_norm_sq, sum_inner]
    refine Finset.sum_congr rfl fun m _ => inner_sum _ _ _
  have hsplit : ∑ m : Fin M, ∑ m' : Fin M, @inner ℝ E _ (z m) (z m') =
      (M : ℝ) + ∑ m : Fin M, ∑ m' ∈ Finset.univ.erase m, @inner ℝ E _ (z m) (z m') := by
    have hrow : ∀ m : Fin M, ∑ m' : Fin M, @inner ℝ E _ (z m) (z m') =
        1 + ∑ m' ∈ Finset.univ.erase m, @inner ℝ E _ (z m) (z m') := by
      intro m
      rw [← Finset.add_sum_erase Finset.univ _ (Finset.mem_univ m),
        real_inner_self_eq_norm_sq, hunit m, one_pow]
    simp_rw [hrow]
    rw [Finset.sum_add_distrib]
    simp [Fintype.card_fin]
  linarith

theorem semDispersion_eq_centroid {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (M : ℕ) (hM : 2 ≤ M) (z : Fin M → E) (hunit : ∀ m : Fin M, ‖z m‖ = 1) :
    semDispersion M z = ((M : ℝ) / ((M : ℝ) - 1)) * (1 - ‖(M : ℝ)⁻¹ • ∑ m : Fin M, z m‖ ^ 2) := by
  have hMr : (2 : ℝ) ≤ (M : ℝ) := by exact_mod_cast hM
  have hM_ne : (M : ℝ) ≠ 0 := by linarith
  have hM1_ne : (M : ℝ) - 1 ≠ 0 := by linarith
  unfold semDispersion
  rw [sum_inner_offdiag M z hunit, norm_smul, Real.norm_eq_abs, abs_inv,
    abs_of_pos (by linarith : (0 : ℝ) < (M : ℝ)), mul_pow, inv_pow]
  field_simp [hM_ne, hM1_ne]
  ring

theorem semDispersion_eq_pairwise_sq {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (M : ℕ) (hM : 2 ≤ M) (z : Fin M → E) (hunit : ∀ m : Fin M, ‖z m‖ = 1) :
    ∑ m₁ : Fin M, ∑ m₂ : Fin M, ‖z m₁ - z m₂‖ ^ 2 =
      2 * (M : ℝ) * ((M : ℝ) - 1) * semDispersion M z := by
  have hMr : (2 : ℝ) ≤ (M : ℝ) := by exact_mod_cast hM
  have hM_ne : (M : ℝ) ≠ 0 := by linarith
  have hM1_ne : (M : ℝ) - 1 ≠ 0 := by linarith
  have hexp : ∀ m₁ m₂ : Fin M, ‖z m₁ - z m₂‖ ^ 2 = 2 - 2 * @inner ℝ E _ (z m₁) (z m₂) := by
    intro m₁ m₂
    rw [norm_sub_sq_real, hunit m₁, hunit m₂]
    ring
  simp_rw [hexp]
  have htot : ∑ m₁ : Fin M, ∑ m₂ : Fin M, @inner ℝ E _ (z m₁) (z m₂) = ‖∑ m : Fin M, z m‖ ^ 2 := by
    rw [← real_inner_self_eq_norm_sq, sum_inner]
    refine Finset.sum_congr rfl fun m _ => (inner_sum _ _ _).symm
  have hsum : ∑ m₁ : Fin M, ∑ m₂ : Fin M, (2 - 2 * @inner ℝ E _ (z m₁) (z m₂)) =
      2 * (M : ℝ) ^ 2 - 2 * ‖∑ m : Fin M, z m‖ ^ 2 := by
    simp_rw [Finset.sum_sub_distrib, ← Finset.mul_sum]
    rw [htot]
    simp [Fintype.card_fin]
    ring
  rw [hsum]
  unfold semDispersion
  rw [sum_inner_offdiag M z hunit]
  field_simp [hM_ne, hM1_ne]
  ring

/-- Sharp dispersion bounds: `0 ≤ σ_sem ≤ M / (M - 1)` (tightening `Neon_on_v2.md` §2.2's
`[0, 2]` to `[0, 4/3]` at `M = 4`). -/
theorem semDispersion_bounds {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (M : ℕ) (hM : 2 ≤ M) (z : Fin M → E) (hunit : ∀ m : Fin M, ‖z m‖ = 1) :
    0 ≤ semDispersion M z ∧ semDispersion M z ≤ (M : ℝ) / ((M : ℝ) - 1) := by
  have hMr : (2 : ℝ) ≤ (M : ℝ) := by exact_mod_cast hM
  have hM_pos : (0 : ℝ) < (M : ℝ) := by linarith
  have hM1_pos : (0 : ℝ) < (M : ℝ) - 1 := by linarith
  constructor
  · have hsq := semDispersion_eq_pairwise_sq M hM z hunit
    have hnn : 0 ≤ ∑ m₁ : Fin M, ∑ m₂ : Fin M, ‖z m₁ - z m₂‖ ^ 2 :=
      Finset.sum_nonneg fun _ _ => Finset.sum_nonneg fun _ _ => sq_nonneg _
    have hcoef_pos : 0 < 2 * (M : ℝ) * ((M : ℝ) - 1) := by nlinarith
    nlinarith
  · rw [semDispersion_eq_centroid M hM z hunit]
    have hdiv_pos : 0 < (M : ℝ) / ((M : ℝ) - 1) := div_pos hM_pos hM1_pos
    nlinarith [sq_nonneg ‖(M : ℝ)⁻¹ • ∑ m : Fin M, z m‖]

theorem semDispersion_eq_zero_iff {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (M : ℕ) (hM : 2 ≤ M) (z : Fin M → E) (hunit : ∀ m : Fin M, ‖z m‖ = 1) :
    semDispersion M z = 0 ↔ ∀ m₁ m₂ : Fin M, z m₁ = z m₂ := by
  have hMr : (2 : ℝ) ≤ (M : ℝ) := by exact_mod_cast hM
  have hpos : 0 < 2 * (M : ℝ) * ((M : ℝ) - 1) := by nlinarith
  have hsq := semDispersion_eq_pairwise_sq M hM z hunit
  constructor
  · intro h0 m₁ m₂
    have hsum0 : ∑ i : Fin M, ∑ j : Fin M, ‖z i - z j‖ ^ 2 = 0 := by rw [hsq, h0, mul_zero]
    have hrow := (Finset.sum_eq_zero_iff_of_nonneg (fun i _ =>
      Finset.sum_nonneg fun j _ => sq_nonneg ‖z i - z j‖)).mp hsum0 m₁ (Finset.mem_univ m₁)
    have hcell := (Finset.sum_eq_zero_iff_of_nonneg (fun j _ =>
      sq_nonneg ‖z m₁ - z j‖)).mp hrow m₂ (Finset.mem_univ m₂)
    exact sub_eq_zero.mp (norm_eq_zero.mp (sq_eq_zero_iff.mp hcell))
  · intro hall
    have hsum0 : ∑ i : Fin M, ∑ j : Fin M, ‖z i - z j‖ ^ 2 = 0 := by
      refine Finset.sum_eq_zero fun i _ => Finset.sum_eq_zero fun j _ => ?_
      simp [hall i j]
    rw [hsum0] at hsq
    nlinarith

/-! ### 5. Top-1 Margin Preservation & Discrete Euler ODE Gronwall Bound (`CM-53`) -/

/-- If `‖ẑ - z*‖ < (⟨z*, e+⟩ - ⟨z*, e-⟩) / 2` for unit-bounded candidates, Top-1
retrieval ranking between `e+` and `e-` is preserved unconditionally. -/
theorem top1_margin_preserved {E : Type*} [NormedAddCommGroup E] [InnerProductSpace ℝ E]
    (z_hat z_star e_pos e_neg : E)
    (hp : ‖e_pos‖ ≤ 1) (hn : ‖e_neg‖ ≤ 1)
    (hmargin : ‖z_hat - z_star‖ < (@inner ℝ E _ z_star e_pos - @inner ℝ E _ z_star e_neg) / 2) :
    @inner ℝ E _ z_hat e_neg < @inner ℝ E _ z_hat e_pos := by
  have hd_pos : -‖z_hat - z_star‖ ≤ @inner ℝ E _ (z_hat - z_star) e_pos := by
    have hcs := abs_real_inner_le_norm (z_hat - z_star) e_pos
    have hle : ‖z_hat - z_star‖ * ‖e_pos‖ ≤ ‖z_hat - z_star‖ := by
      nlinarith [norm_nonneg (z_hat - z_star)]
    linarith [neg_abs_le (@inner ℝ E _ (z_hat - z_star) e_pos)]
  have hd_neg : @inner ℝ E _ (z_hat - z_star) e_neg ≤ ‖z_hat - z_star‖ := by
    have hcs := abs_real_inner_le_norm (z_hat - z_star) e_neg
    have hle : ‖z_hat - z_star‖ * ‖e_neg‖ ≤ ‖z_hat - z_star‖ := by
      nlinarith [norm_nonneg (z_hat - z_star)]
    linarith [le_abs_self (@inner ℝ E _ (z_hat - z_star) e_neg)]
  have he1 : @inner ℝ E _ z_hat e_pos = @inner ℝ E _ z_star e_pos + @inner ℝ E _ (z_hat - z_star) e_pos := by
    rw [inner_sub_left]; ring
  have he2 : @inner ℝ E _ z_hat e_neg = @inner ℝ E _ z_star e_neg + @inner ℝ E _ (z_hat - z_star) e_neg := by
    rw [inner_sub_left]; ring
  linarith

/-- Discrete Gronwall upper bound for `K` Euler steps of step size `h`, Lipschitz
constant `L > 0`, and per-step velocity error `ε ≥ 0`. -/
theorem discrete_gronwall_euler (d : ℕ → ℝ) (h L ε : ℝ)
    (hh : 0 ≤ h) (hL : 0 < L) (hε : 0 ≤ ε) (hd0 : d 0 = 0)
    (hstep : ∀ k : ℕ, d (k + 1) ≤ (1 + h * L) * d k + h * ε) (K : ℕ) :
    d K ≤ (ε / L) * ((1 + h * L) ^ K - 1) := by
  induction K with
  | zero => simp [hd0]
  | succ k ih =>
      have hfac_nn : 0 ≤ 1 + h * L := by nlinarith
      calc d (k + 1)
          ≤ (1 + h * L) * d k + h * ε := hstep k
        _ ≤ (1 + h * L) * ((ε / L) * ((1 + h * L) ^ k - 1)) + h * ε := by
              nlinarith
        _ = (ε / L) * ((1 + h * L) ^ (k + 1) - 1) := by
              field_simp [ne_of_gt hL]
              ring

/-- Exponential Euler endpoint upper bound: setting `h = 1 / K` yields
`d K ≤ (ε / L) * (exp L - 1)` uniformly in `K ≥ 1`. -/
theorem euler_ode_exp_bound (d : ℕ → ℝ) (L ε : ℝ) (K : ℕ)
    (hK : 1 ≤ K) (hL : 0 < L) (hε : 0 ≤ ε) (hd0 : d 0 = 0)
    (hstep : ∀ k : ℕ, d (k + 1) ≤ (1 + (1 / (K : ℝ)) * L) * d k + (1 / (K : ℝ)) * ε) :
    d K ≤ (ε / L) * (Real.exp L - 1) := by
  have hKr : (0 : ℝ) < (K : ℝ) := by exact_mod_cast (Nat.lt_of_lt_of_le Nat.zero_lt_one hK)
  have hgr := discrete_gronwall_euler d (1 / (K : ℝ)) L ε (by positivity) hL hε hd0 hstep K
  have hbase : 1 + (1 / (K : ℝ)) * L ≤ Real.exp (L / (K : ℝ)) := by
    have := Real.add_one_le_exp (L / (K : ℝ))
    have heq : 1 + (1 / (K : ℝ)) * L = L / (K : ℝ) + 1 := by ring
    rwa [heq]
  have hpow : (1 + (1 / (K : ℝ)) * L) ^ K ≤ Real.exp L := by
    calc (1 + (1 / (K : ℝ)) * L) ^ K
        ≤ (Real.exp (L / (K : ℝ))) ^ K :=
            pow_le_pow_left₀ (by positivity) hbase K
      _ = Real.exp ((K : ℝ) * (L / (K : ℝ))) := (Real.exp_nat_mul (L / (K : ℝ)) K).symm
      _ = Real.exp L := by rw [mul_div_cancel₀ L (ne_of_gt hKr)]
  have hcoef : 0 ≤ ε / L := div_nonneg hε (le_of_lt hL)
  nlinarith

/-! ### 6. Zone-3 Simplex Convex-Hull Containment (`CM-54`, `Neon_on_v2.md` §2.4) -/

/-- Any simplex-weighted combination of surviving rows stays inside their norm ball. -/
theorem simplex_norm_bound {n : ℕ} {E : Type*} [NormedAddCommGroup E] [NormedSpace ℝ E]
    (w : Fin n → ℝ) (v : Fin n → E) (B : ℝ)
    (hw_nn : ∀ i : Fin n, 0 ≤ w i) (hw_sum : ∑ i : Fin n, w i = 1)
    (hv : ∀ i : Fin n, ‖v i‖ ≤ B) :
    ‖∑ i : Fin n, w i • v i‖ ≤ B := by
  calc ‖∑ i : Fin n, w i • v i‖
      ≤ ∑ i : Fin n, ‖w i • v i‖ := norm_sum_le _ _
    _ = ∑ i : Fin n, w i * ‖v i‖ := by
          refine Finset.sum_congr rfl fun i _ => ?_
          rw [norm_smul, Real.norm_eq_abs, abs_of_nonneg (hw_nn i)]
    _ ≤ ∑ i : Fin n, w i * B :=
          Finset.sum_le_sum fun i _ => mul_le_mul_of_nonneg_left (hv i) (hw_nn i)
    _ = (∑ i : Fin n, w i) * B := (Finset.sum_mul ..).symm
    _ = B := by rw [hw_sum, one_mul]

/-- Any linear/nullspace invariant satisfied by all surviving rows is preserved
by every simplex-weighted arbitration output. -/
theorem simplex_linear_kernel_preserved {n : ℕ} {E F : Type*}
    [AddCommGroup E] [Module ℝ E] [AddCommGroup F] [Module ℝ F]
    (f : E →ₗ[ℝ] F) (w : Fin n → ℝ) (v : Fin n → E)
    (hker : ∀ i : Fin n, f (v i) = 0) :
    f (∑ i : Fin n, w i • v i) = 0 := by
  rw [map_sum]
  refine Finset.sum_eq_zero fun i _ => ?_
  rw [map_smul, hker i, smul_zero]

end LaserCortex.ConditionalMemory.FirewallDominance
