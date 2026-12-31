import LaserCortex.ConditionalMemory.GramDictionary
import LaserCortex.ConditionalMemory.AddressingContract
import LaserCortex.ConditionalMemory.YSystem
import LaserCortex.ConditionalMemory.PleAcid
import LaserCortex.ConditionalMemory.PentagonatorExpert
import LaserCortex.ConditionalMemory.LseKernel
import LaserCortex.ConditionalMemory.TileDither
import LaserCortex.ConditionalMemory.BridgeDither
import LaserCortex.ConditionalMemory.FirewallDominance
import LaserCortex.ConditionalMemory.OnlineWrite
import LaserCortex.ConditionalMemory.GoalAlignment
import LaserCortex.ConditionalMemory.DecisionTableAddressing
import LaserCortex.ConditionalMemory.AddressingBounds
import LaserCortex.ConditionalMemory.SpectrumOrder
import LaserCortex.ConditionalMemory.EngramReference
import LaserCortex.ConditionalMemory.SinkhornMixer

/-!
# AxiomAudit — `#print axioms` over every load-bearing ConditionalMemory theorem

Enforces the claim-vs-proof hygiene called for in
`ple-io/docs/Gem38f_rewrite_on_GPT-6-Astra_on_Lean-Claims.md` Sprint 2 and
materialised as the register in `ple-io/docs/CLAIMS.md` (CM-01…CM-29).

This file is executable documentation: `lake build` typechecks it, and each
`#print axioms` line emits the axiom set of the named theorem to stdout. The
expected baseline for a "pure" theorem is exactly

  propext, Classical.choice, Quot.sound

Theorems proved by `native_decide` additionally depend on Lean's compiler-trust
axiom (`Lean.ofReduceBool` / the `native_decide` private axiom) — that is
**disclosed**, not forbidden: see the trust notes in `YSystem.lean` §4,
`GramDictionary.lean` §4, and `AddressingContract.lean` (coprimality/capacity).
`sorryAx` must never appear.

Wiring (also mirrored in `ple-io/tools/check_lean_certs.py --require-build`,
which re-runs a focused subset against the snapshot boundary):

* gate locally: `lake build LaserCortex.ConditionalMemory.AxiomAudit`
* or the whole library: `lake build`
* overclaim lint (prose): `ple-io/tools/check_claim_words.sh`

## Theorems audited

Aggregation (PentagonatorExpert): `lse_append`, `lse_pentagon`, `sp_eq_lse`,
`centered_eq_lse_sub_origin`, `scanComp_assoc`, `scanAct_scanComp`,
`lse_truncate_certified`, `lse_max_regime_bound`, `tile_culling_soundness`,
`gap_drift_retention`, `pairwise_winners_ne_global_top2`,
`nonassoc_combiner_fails_pentagon`.

Recurrence (YSystem): `T_period5`, `S_beta_period5`, `conj_T_S`,
`draft_no_period5`, `quaternion_no_period5`, `quaternion_commute_closes`.

Dictionary / bag (GramDictionary, PleAcid): `gramVal_inj`, `gramKey_inj`,
`writes_perm`, `writes_append`, `noInterference`, `selfPresence`,
`acid_atomicity`, `acid_durability`, `gauge_decisive`.

Addressing (AddressingContract): `jointAddr_inj`, `gramVal_addr_inj`,
`v41_addr_inj_order4`.

Reference (EngramReference): `refHash_congr_one_edit`, `v41_table_recon`.

Spectrum (SpectrumOrder): `edges_append`, `allWindows_present_not_contiguous`,
`edgeBag_does_not_determine_order`, `no_bag_only_reconstruction`.

Mixer (SinkhornMixer): `sinkhorn_not_associative`, `no_associative_sandwich`,
`step_col_sums`.

Kernel structure (LseKernel): `nextPow2_ge`, `hasColPad_iff`,
`rowGap_gt_isSeparated`, `tile_max_lse_bound`, `rowBranch_max_lse_bound`,
`kernelLSE_full_eq_lseFin`, `kernelLSE_max_eq_rowMax`,
`kernelLSE_uniform_eq`, `rowRangeAsBuilt_nonpow2`,
`tileBranch_not_uniform_of_top_range`.

Dithered tiles & Sigma-Delta bounds (TileDither): `coherence_nonneg`,
`coherence_le_card`,
`coherence_orthogonal`, `coherence_aligned_equal`, `expected_nsr_le`,
`chebyshev_nsr_tail`, `uncorrelated_fails_hoeffding`,
`product_indep_isMartingaleDiff`, `pinelis_cosh_mgf_bound`,
`pinelis_hilbert_hoeffding_raw`, `pinelis_tile_dither_hoeffding`,
`tile_dither_hoeffding_8`, `min_bitwidth_sufficient`,
`doubling_coherence_saves_half_bit`, `quadratic_premature_nonlinearity_bias`,
`strong_convex_premature_nonlinearity_bias`, `sigmaDelta_full_block_sum`,
`sigmaDelta_full_block_bound`, `sigmaDelta_relative_decay`,
`sigmaDelta_fragmentation_bound`, `sigmaDelta_fragmentation_bound_zero_mem`,
`sigmaDelta_abel_weighted_bound`, `sigmaDelta_alternating_weights_blowup`.

Bridge invariance groups, NSR & spectral bit allocation (BridgeDither):
`bridgeCoherence_nonneg`,
`bridgeCoherence_le_heads`, `bridgeSubspaceGain_nonneg`,
`coherence_perm_invariant`, `coherence_pos_scale_invariant`,
`runCount_not_perm_invariant`,
`l2Sq_orthog_mulVec`, `frobSq_mul_orthog`, `frobSq_orthog_mul`,
`bridgeSum_gl_gauge_invariant`, `bridgeSum_head_perm_invariant`,
`bridgeCoherence_head_perm_invariant`, `bridgeSubspaceGain_head_perm_invariant`,
`bridge_conformal_orthog_invariance`, `bridge_output_orthog_invariance`,
`bridge_kernel_annihilation`, `bridge_single_head_isotropic_mse`,
`bridge_basis_diag_mse`, `bridge_expected_nsr_eq`, `bridge_expected_nsr_le`,
`colEnergy_nonneg`, `sum_colEnergy_eq_frobSq`, `orthog_cols_l2Sq_mulVec`,
`svd_prefix_truncation_exact`, `band_alloc_mse_lower_bound`,
`bandOptBits_budget`, `bandOptBits_equalizes_error`,
`bandOptBits_achieves_lower_bound`, `band_alloc_gain_eq_am_div_gm`,
`band_alloc_gain_ge_one`, `band_alloc_bits_saved`,
`coordBandMSE_young_perm_invariant`, `coordBandMSE_cross_band_swap_worse`,
`bandMaxSq_mono`, `per_band_scale_mse_le_global`,
`per_band_scale_mse_lt_global`, `crest_factor_l2Sq_bounds`,
`exactRmsDot_pos_scale_invariant`, `engram_gate_output_bound`,
`realSigmoid_mem_Ioo`, `realSigmoid_lipschitz_quarter`,
`signedSqrt_clamp_slope`, plus Module 2 (`CM-55`–`CM-57`):
`safeRmsDot_denom_invariant`..`fp16_scale_rounding_rtn_envelope` (18 theorems)
and `PentagonatorExpert` `CM-30` (`crossEntropy_nonneg`..`greedy_token_margin_preserved`, 9 theorems).

Online writes, writer nullspace, Hedge regret & quantile circuit breaker (OnlineWrite, `CM-58`–`CM-61`):
`vecDelta_wellFormed_applyBatch`..`vecDelta_overlay_read_linear`,
`bridge_writer_kernel_invariance`..`writer_svd_tail_zero_invariance`,
`hedgeWeights_pos`..`hedge_min_weight_simplex`,
`quantileHigherIdx_eq_sub_floor`..`quantile_higher_perm_fpr_eq_index_fpr` (26 theorems).

Safety firewall, split-conformal & Channel I-Diff envelopes (FirewallDominance):
`tombstone_monotone`, `tombstone_finalize_sticky`,
`slot_lower_tier_overridden`, `same_claim_top_tier_not_conflict`,
`missing_slot_not_overridden`, `finalizeStamp_union_comm`,
`finalizeStamp_union_assoc`, `finalizeStamp_union_idem`,
`scopeJoin_assoc`, `scopeJoin_comm`, `scopeJoin_idem`,
`scopeStateOf_union`, `resolveScoped_drops_nonlive`,
`firewall_no_tombstone_leakage`, `top_tier_conflict_annihilates_active`,
`higher_active_dominates_conflict`, `empty_scope_conflict_never_dominated`,
`verdict_partition`, `abstention_zero_injection`,
`lower_tier_active_not_annihilated_by_dominated_conflict`,
`conformal_fpr_le_alpha`, `conformal_coverage_ge`,
`conformal_fpr_exact_injective`, `conformal_coverage_upper_injective`,
`conformal_min_needed_iff`, `conformal_underpowered_never_accepts`,
`conformal_perm_fpr_eq_index_fpr`, `semDispersion_eq_centroid`,
`semDispersion_eq_pairwise_sq`, `semDispersion_bounds`,
`semDispersion_eq_zero_iff`, `top1_margin_preserved`,
`discrete_gronwall_euler`, `euler_ode_exp_bound`,
`simplex_norm_bound`, `simplex_linear_kernel_preserved`.

Any `sorryAx` in the output is a hard failure for reviewers; any axiom beyond
the standard three (plus disclosed `native_decide` on the marked theorems)
should be treated as a regression against CLAIMS.
-/

-- PentagonatorExpert
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.lse_append
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.lse_pentagon
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.sp_eq_lse
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.centered_eq_lse_sub_origin
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.scanComp_assoc
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.scanAct_scanComp
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.lse_truncate_certified
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.lse_max_regime_bound
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.tile_culling_soundness
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.gap_drift_retention
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.pairwise_winners_ne_global_top2
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.topk_selection_not_associative
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.nonassoc_combiner_fails_pentagon
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.scanPair_cycle_coboundary_id
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.rigid_gauge_conjugation_preserves_id
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.complex_phases_sum_zero
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.exp_sum_pos_fails_for_complex
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.real_damping_dominance
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.arity2_unique_tree
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.arity3_two_trees
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.arity3_no_branching
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.arity4_five_trees
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.arity4_pentagon_diamond
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.arity4_leftComb_unique
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.causal_retraction_masks_k4_defect
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.nonassoc_combiner_exposes_k4_defect
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.lse_evalTree_const

-- YSystem
#print axioms LaserCortex.ConditionalMemory.YSystem.T_period5
#print axioms LaserCortex.ConditionalMemory.YSystem.S_beta_period5
#print axioms LaserCortex.ConditionalMemory.YSystem.conj_T_S
#print axioms LaserCortex.ConditionalMemory.YSystem.draft_no_period5
#print axioms LaserCortex.ConditionalMemory.YSystem.quaternion_no_period5
#print axioms LaserCortex.ConditionalMemory.YSystem.quaternion_commute_closes

-- GramDictionary
#print axioms LaserCortex.ConditionalMemory.GramDictionary.gramVal_inj
#print axioms LaserCortex.ConditionalMemory.GramDictionary.gramKey_inj
#print axioms LaserCortex.ConditionalMemory.GramDictionary.writes_perm
#print axioms LaserCortex.ConditionalMemory.GramDictionary.noInterference
#print axioms LaserCortex.ConditionalMemory.GramDictionary.selfPresence
#print axioms LaserCortex.ConditionalMemory.GramDictionary.headMods_pairwise_coprime

-- PleAcid
#print axioms LaserCortex.ConditionalMemory.PleAcid.acid_atomicity
#print axioms LaserCortex.ConditionalMemory.PleAcid.acid_durability
#print axioms LaserCortex.ConditionalMemory.PleAcid.gauge_decisive
#print axioms LaserCortex.ConditionalMemory.PleAcid.gauge_exogeneity

-- AddressingContract
#print axioms LaserCortex.ConditionalMemory.AddressingContract.jointAddr_inj
#print axioms LaserCortex.ConditionalMemory.AddressingContract.gramVal_addr_inj
#print axioms LaserCortex.ConditionalMemory.AddressingContract.v41_addr_inj_order4
#print axioms LaserCortex.ConditionalMemory.AddressingContract.v41ModsOrder4_coprime

-- EngramReference
#print axioms LaserCortex.ConditionalMemory.EngramReference.refHash_congr_one_edit
#print axioms LaserCortex.ConditionalMemory.EngramReference.v41_table_recon

-- SpectrumOrder
#print axioms SpectrumOrder.edges_append
#print axioms SpectrumOrder.allWindows_present_not_contiguous
#print axioms SpectrumOrder.edgeBag_does_not_determine_order
#print axioms SpectrumOrder.no_bag_only_reconstruction

-- SinkhornMixer
#print axioms LaserCortex.ConditionalMemory.SinkhornMixer.sinkhorn_not_associative
#print axioms LaserCortex.ConditionalMemory.SinkhornMixer.no_associative_sandwich
#print axioms LaserCortex.ConditionalMemory.SinkhornMixer.step_col_sums

-- LseKernel
#print axioms LaserCortex.ConditionalMemory.LseKernel.nextPow2_ge
#print axioms LaserCortex.ConditionalMemory.LseKernel.hasColPad_iff
#print axioms LaserCortex.ConditionalMemory.LseKernel.rowGap_gt_isSeparated
#print axioms LaserCortex.ConditionalMemory.LseKernel.tile_max_lse_bound
#print axioms LaserCortex.ConditionalMemory.LseKernel.rowBranch_max_lse_bound
#print axioms LaserCortex.ConditionalMemory.LseKernel.kernelLSE_full_eq_lseFin
#print axioms LaserCortex.ConditionalMemory.LseKernel.kernelLSE_max_eq_rowMax
#print axioms LaserCortex.ConditionalMemory.LseKernel.kernelLSE_uniform_eq
#print axioms LaserCortex.ConditionalMemory.LseKernel.rowRangeAsBuilt_nonpow2
#print axioms LaserCortex.ConditionalMemory.LseKernel.tileBranch_not_uniform_of_top_range

-- TileDither
#print axioms LaserCortex.ConditionalMemory.TileDither.coherence_nonneg
#print axioms LaserCortex.ConditionalMemory.TileDither.coherence_le_card
#print axioms LaserCortex.ConditionalMemory.TileDither.coherence_orthogonal
#print axioms LaserCortex.ConditionalMemory.TileDither.coherence_aligned_equal
#print axioms LaserCortex.ConditionalMemory.TileDither.expected_nsr_le
#print axioms LaserCortex.ConditionalMemory.TileDither.chebyshev_nsr_tail
#print axioms LaserCortex.ConditionalMemory.TileDither.uncorrelated_fails_hoeffding
#print axioms LaserCortex.ConditionalMemory.TileDither.product_indep_isMartingaleDiff
#print axioms LaserCortex.ConditionalMemory.TileDither.pinelis_cosh_mgf_bound
#print axioms LaserCortex.ConditionalMemory.TileDither.pinelis_hilbert_hoeffding_raw
#print axioms LaserCortex.ConditionalMemory.TileDither.pinelis_tile_dither_hoeffding
#print axioms LaserCortex.ConditionalMemory.TileDither.tile_dither_hoeffding_8
#print axioms LaserCortex.ConditionalMemory.TileDither.min_bitwidth_sufficient
#print axioms LaserCortex.ConditionalMemory.TileDither.doubling_coherence_saves_half_bit
#print axioms LaserCortex.ConditionalMemory.TileDither.quadratic_premature_nonlinearity_bias
#print axioms LaserCortex.ConditionalMemory.TileDither.strong_convex_premature_nonlinearity_bias
#print axioms LaserCortex.ConditionalMemory.TileDither.sigmaDelta_full_block_sum
#print axioms LaserCortex.ConditionalMemory.TileDither.sigmaDelta_full_block_bound
#print axioms LaserCortex.ConditionalMemory.TileDither.sigmaDelta_relative_decay
#print axioms LaserCortex.ConditionalMemory.TileDither.sigmaDelta_fragmentation_bound
#print axioms LaserCortex.ConditionalMemory.TileDither.sigmaDelta_fragmentation_bound_zero_mem
#print axioms LaserCortex.ConditionalMemory.TileDither.sigmaDelta_abel_weighted_bound
#print axioms LaserCortex.ConditionalMemory.TileDither.sigmaDelta_alternating_weights_blowup

-- BridgeDither
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridgeCoherence_nonneg
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridgeCoherence_le_heads
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridgeSubspaceGain_nonneg
#print axioms LaserCortex.ConditionalMemory.BridgeDither.coherence_perm_invariant
#print axioms LaserCortex.ConditionalMemory.BridgeDither.coherence_pos_scale_invariant
#print axioms LaserCortex.ConditionalMemory.BridgeDither.runCount_not_perm_invariant
#print axioms LaserCortex.ConditionalMemory.BridgeDither.l2Sq_orthog_mulVec
#print axioms LaserCortex.ConditionalMemory.BridgeDither.frobSq_mul_orthog
#print axioms LaserCortex.ConditionalMemory.BridgeDither.frobSq_orthog_mul
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridgeSum_gl_gauge_invariant
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridgeSum_head_perm_invariant
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridgeCoherence_head_perm_invariant
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridgeSubspaceGain_head_perm_invariant
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridge_conformal_orthog_invariance
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridge_output_orthog_invariance
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridge_kernel_annihilation
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridge_single_head_isotropic_mse
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridge_basis_diag_mse
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridge_expected_nsr_eq
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bridge_expected_nsr_le
#print axioms LaserCortex.ConditionalMemory.BridgeDither.colEnergy_nonneg
#print axioms LaserCortex.ConditionalMemory.BridgeDither.sum_colEnergy_eq_frobSq
#print axioms LaserCortex.ConditionalMemory.BridgeDither.orthog_cols_l2Sq_mulVec
#print axioms LaserCortex.ConditionalMemory.BridgeDither.svd_prefix_truncation_exact
#print axioms LaserCortex.ConditionalMemory.BridgeDither.band_alloc_mse_lower_bound
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bandOptBits_budget
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bandOptBits_equalizes_error
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bandOptBits_achieves_lower_bound
#print axioms LaserCortex.ConditionalMemory.BridgeDither.band_alloc_gain_eq_am_div_gm
#print axioms LaserCortex.ConditionalMemory.BridgeDither.band_alloc_gain_ge_one
#print axioms LaserCortex.ConditionalMemory.BridgeDither.band_alloc_bits_saved
#print axioms LaserCortex.ConditionalMemory.BridgeDither.coordBandMSE_young_perm_invariant
#print axioms LaserCortex.ConditionalMemory.BridgeDither.coordBandMSE_cross_band_swap_worse
#print axioms LaserCortex.ConditionalMemory.BridgeDither.bandMaxSq_mono
#print axioms LaserCortex.ConditionalMemory.BridgeDither.per_band_scale_mse_le_global
#print axioms LaserCortex.ConditionalMemory.BridgeDither.per_band_scale_mse_lt_global
#print axioms LaserCortex.ConditionalMemory.BridgeDither.crest_factor_l2Sq_bounds
#print axioms LaserCortex.ConditionalMemory.BridgeDither.exactRmsDot_pos_scale_invariant
#print axioms LaserCortex.ConditionalMemory.BridgeDither.engram_gate_output_bound
#print axioms LaserCortex.ConditionalMemory.BridgeDither.realSigmoid_mem_Ioo
#print axioms LaserCortex.ConditionalMemory.BridgeDither.realSigmoid_lipschitz_quarter
#print axioms LaserCortex.ConditionalMemory.BridgeDither.signedSqrt_clamp_slope
#print axioms LaserCortex.ConditionalMemory.BridgeDither.safeRmsDot_denom_invariant
#print axioms LaserCortex.ConditionalMemory.BridgeDither.safeRmsDot_zero_eps_eq_exactRmsDot
#print axioms LaserCortex.ConditionalMemory.BridgeDither.signedSqrtClamped_same_sign_lipschitz
#print axioms LaserCortex.ConditionalMemory.BridgeDither.signedSqrtClamped_global_bound
#print axioms LaserCortex.ConditionalMemory.BridgeDither.unit_vec_diff_bound
#print axioms LaserCortex.ConditionalMemory.BridgeDither.exactRmsDot_key_diff_bound
#print axioms LaserCortex.ConditionalMemory.BridgeDither.engram_kv_coupled_output_bound_same_sign
#print axioms LaserCortex.ConditionalMemory.BridgeDither.engram_kv_coupled_output_bound_global
#print axioms LaserCortex.ConditionalMemory.BridgeDither.disjoint_head_table_rotation_exact
#print axioms LaserCortex.ConditionalMemory.BridgeDither.disjoint_head_table_gather_rotation_exact
#print axioms LaserCortex.ConditionalMemory.BridgeDither.rtn_pointwise_error_le
#print axioms LaserCortex.ConditionalMemory.BridgeDither.rtn_clipped_error_le
#print axioms LaserCortex.ConditionalMemory.BridgeDither.sr_bernoulli_unbiased_and_var_le
#print axioms LaserCortex.ConditionalMemory.BridgeDither.rtn_sq_err_le_sr_var
#print axioms LaserCortex.ConditionalMemory.BridgeDither.symmetric_quant_levels_ratio
#print axioms LaserCortex.ConditionalMemory.BridgeDither.symmetric_quant_levels_ratio_ge2
#print axioms LaserCortex.ConditionalMemory.BridgeDither.zero_bit_cutoff_dominates
#print axioms LaserCortex.ConditionalMemory.BridgeDither.fp16_scale_rounding_rtn_envelope

-- PentagonatorExpert CM-30 (CE / perplexity / greedy margin)
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.crossEntropy_nonneg
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.perplexity_ge_one
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.crossEntropy_shift_exact
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.perplexity_ratio_exact
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.ce_ppl_two_sided_envelope
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.ce_ppl_max_regime_envelope
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.lseFin_lipschitz_linf
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.ce_logit_perturbation_lipschitz
#print axioms LaserCortex.ConditionalMemory.PentagonatorExpert.greedy_token_margin_preserved

-- FirewallDominance
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.tombstone_monotone
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.tombstone_finalize_sticky
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.slot_lower_tier_overridden
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.same_claim_top_tier_not_conflict
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.missing_slot_not_overridden
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.finalizeStamp_union_comm
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.finalizeStamp_union_assoc
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.finalizeStamp_union_idem
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.scopeJoin_assoc
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.scopeJoin_comm
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.scopeJoin_idem
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.scopeStateOf_union
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.resolveScoped_drops_nonlive
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.firewall_no_tombstone_leakage
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.top_tier_conflict_annihilates_active
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.higher_active_dominates_conflict
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.empty_scope_conflict_never_dominated
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.verdict_partition
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.abstention_zero_injection
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.lower_tier_active_not_annihilated_by_dominated_conflict
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.conformal_fpr_le_alpha
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.conformal_coverage_ge
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.conformal_fpr_exact_injective
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.conformal_coverage_upper_injective
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.conformal_min_needed_iff
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.conformal_underpowered_never_accepts
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.conformal_perm_fpr_eq_index_fpr
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.semDispersion_eq_centroid
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.semDispersion_eq_pairwise_sq
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.semDispersion_bounds
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.semDispersion_eq_zero_iff
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.top1_margin_preserved
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.discrete_gronwall_euler
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.euler_ode_exp_bound
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.simplex_norm_bound
#print axioms LaserCortex.ConditionalMemory.FirewallDominance.simplex_linear_kernel_preserved

-- OnlineWrite (CM-58…CM-61)
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.vecDelta_wellFormed_applyBatch
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.vecDelta_commit_append
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.vecDelta_commit_perm
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.vecDelta_commit_isolation
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.vecDelta_count_monotone
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.vecDelta_gate_closed_noop
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.vecDelta_snapshot_rollback_exact
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.vecDelta_overlay_read_linear
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.bridge_writer_kernel_invariance
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.writer_orthog_decomp_norm_minimal
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.writer_rowspace_norm_minimal
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.writer_svd_tail_zero_invariance
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.hedgeWeights_pos
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.hedgeWeights_sum_one
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.hedge_step_eq_cumulative
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.exp_neg_mul_le_linear
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.one_sub_exp_neg_ge
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.hedge_regret_exact
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.hedge_regret_bound
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.hedge_regret_optimal_eta
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.hedge_min_weight_simplex
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.quantileHigherIdx_eq_sub_floor
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.sorted_gt_iff_ge_count_le
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.quantile_higher_insample_fpr_le
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.quantile_higher_exchangeable_fpr_bound
#print axioms LaserCortex.ConditionalMemory.OnlineWrite.quantile_higher_perm_fpr_eq_index_fpr

-- GoalAlignment (CM-62)
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.obstruction_join_assoc
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.obstruction_join_comm
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.obstruction_join_idem
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.obstruction_join_exactSymmetry_id
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.obstruction_join_seamAlert_iff

-- DecisionTableAddressing (CM-63…CM-67)
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.policyLUT_total_exhaustive
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.policyLUT_hot_always_runs
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.policyLUT_berth_cap_hard
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.policyLUT_sea_air_overrides_bus
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.assocDefect_triggers_compensation_iff
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.chunkColdCount_le_berth
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.routingTorque_abs_le_heat
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.routingTorque_eq_score_diff
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.routingTorque_nonneg
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.routingTorque_pos_witness
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.middle_channel_restores_zero_torque
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.irreversible_drop_orthog_lower_bound
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.canonical_stride_left_prefix_invariant
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.deterministic_cold_queue_perm_invariant
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.orphanWeight_nonneg
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.orphanWeight_sum_one
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.orphanRenorm_output_norm_bound
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.orphanRenorm_drop_error_bound
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.additive_bucket_mse_decomp
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.additive_bucket_mse_min
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.bilinear_rank1_reduces_bucket_mse
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.flatRowStride_eq_64
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.transitCoordInt_cd3_vs_cd2
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.tag_mismatch_fails_closed
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.tag_match_returns_payload
#print axioms LaserCortex.ConditionalMemory.DecisionTableAddressing.arity4_coord_addr_inj
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.blast_join_assoc
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.blast_join_comm
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.blast_join_idem
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.blast_join_zero_id
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.deduction_nonneg
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.headroom_nonneg
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.deduction_eq_zero_iff_pass
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.deduction_monotone_atLeast
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.deduction_monotone_atMost
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.deduction_mul_headroom_eq_zero
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.veto_dominates_scorecard
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.gate_deficit_prevents_pass
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.pass_iff_all_active_zero_deduction
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.track_only_preserves_verdict
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.scorecard_append_blocked
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.cm50_implies_inv_zero_stale
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.cm51_implies_conformal_fpr_gate
#print axioms LaserCortex.ConditionalMemory.GoalAlignment.cm30_implies_greedy_stability_gate

-- AddressingBounds (CM-68..CM-70)
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.shrinkage_error_sq_decomp
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.shrinkage_risk_lower_bound
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.shrinkage_risk_no_blowup_ceiling
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.shrinkage_excess_risk_eq
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.shrinkage_optimal_lambda_beats_both
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.shrinkage_safe_dominance_window
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.shrinkage_neff_rescaling
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.partition_mse_decomp_ref
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.partition_anova_centered
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.partition_anova_bounds
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.partition_energy_decomp_zero
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.partition_refinement_withinMSE_le
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.feature_orthog_residual_lower_bound
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.reselect_exact_under_strict_gap
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.reselect_eps_tie_torque_bound
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.reselect_exact_tie_zero_torque
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.middle_channel_reselect_bridge
#print axioms LaserCortex.ConditionalMemory.AddressingBounds.reselect_tie_swap_zero_torque_pos_heat_witness
