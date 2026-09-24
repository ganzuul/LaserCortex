# ConditionalMemory — the PLE-I/O program

Lean-first (not Lean-only) research directory: turn the model's own
n-gram/PLE dictionary into a **read–write conditional-memory channel** —
prompts compiled into gram events (test-time writes), and eventually
gram-space encodings at the output side. The algebra was machine-checked
before any engine code was written; the executable spec now mirrors it.

## Layout

Claim-status vocabulary and row IDs: **`ple-io/docs/CLAIMS.md`** (CM-01…CM-29)
— `Proved (Lean) · Computed (native_decide) · Measured (numeric) · Hypothesized ·
Not formalized`. Module headers cite CM-xx; prose without a CM row is unregistered.

| file | role |
|---|---|
| `LaserCortex/ConditionalMemory/GramDictionary.lean` | machine-checked certs: positional fold (`gramVal/gramKey`), collision-free regime m≥V^w (CM-17), bag channel (`writes_perm`, `noInterference`, `selfPresence` — CM-20), real-model layout certs, `windowAt` + golden vectors = probe contract (R4) |
| `LaserCortex/ConditionalMemory/YSystem.lean` | pentagonator certs: A₂ period-*divides*-5 closure (Zamolodchikov; CM-11 — golden-ratio seed has period 1, *not* "exactly 5"), centered log-Y form closed for **all β**, draft-literal divergence, quaternion non-closure + ℂᵢ-plane positive control (commutativity is load-bearing) |
| `LaserCortex/ConditionalMemory/EngramReference.lean` | **reference-semantics certs** (DeepSeek MIT `engram_demo_v1.py`): XOR fold + `xor_swap`, pad-fill windows (R2 resolved: reference LEFT-PADS; served qwen4exp truncates + EOS-cuts), **locality `refHash_congr_one_edit`** (= R1: one edit ≤ n windows/order-head/layer — CM-21), sigmoid `gate_range`, **`v41_table_recon`** (CM-25: prime search reproduces `engram_num_embeddings` EXACTLY via `native_decide`); joint-key injectivity for the XOR fold is **Hypothesized** (CM-19), not proved |
| `LaserCortex/ConditionalMemory/AddressingContract.lean` | the CRT contract at the store/consumer interface: `jointAddr_inj` (CM-18) is **Proved** over abstract κ; discharge for positional `gramVal` done, for V4.1's XOR fold **owed** (`xorFold_inj`, CM-19) |
| `LaserCortex/ConditionalMemory/SinkhornMixer.lean` | **R6**, partially: `rowNorm`/`step` at 2×2; `sinkhorn_not_associative` = **Computed** witness (CM-09); limit existence + equivariance **open** |
| `LaserCortex/ConditionalMemory/SpectrumOrder.lean` | **R3** first instalment: seam law, edge-bag length recovery, decoy + counterexample theorems (CM-22…CM-24) |
| `LaserCortex/ConditionalMemory/PentagonatorExpert.lean` | LSE aggregation: `lse_append` (CM-01), `lse_pentagon` K₄ (CM-02), `sp_eq_lse` (CM-05 semigroup-not-monoid), `scanComp_assoc` (CM-06), `pairwise_winners_ne_global_top2` (CM-03, formerly `topk_selection_not_associative`) |
| `LaserCortex/ConditionalMemory/AxiomAudit.lean` | `#print axioms` over every load-bearing theorem — `sorryAx` must never appear; see CLAIMS pass criteria |
| `ConditionalMemory/SPEC.md` | **the spec**: formulation projected back onto #1's code blocks — semantic map (Lean ↔ demo block:line ↔ V4.1 config ↔ served stack), derived architecture (exactly TWO new components: commit gate + delta table; everything else reuse-with-pinned-semantics), open semantics, implementation queue |
| `ConditionalMemory/ple_io.py` | **executable spec** — mirrors every Lean definition incl. the reference fold; exits nonzero if any certificate fails: `python3 ple_io.py` (12 groups, all pass) |
| `ConditionalMemory/EXPERIMENTS.md` | **validation ladder → LUMI-G grant**: hypotheses H1–H4, stages S0–S3, pass criteria, compute sketches, risks; plain-torch/ROCm-safe constraint |
| `ConditionalMemory/toy/` | **S1 artifact** — mechanism demo importing the pinned fold semantics (self-checked against the spec at import); 3 ablation arms; smoke 2026-09-17: gram arm 1.00 acc up to 16× train length vs KV-chance, commit gate opens itself from 0 (see toy/README.md) |

## Base-architecture survey (Sep 2026)

Properties needed = gram dictionary + softplus-gated linear-memory
("commutator") + MoE + attention, with an OSI code path that works today.

| | qwen4exp (served here) | DeepSeek-V4.1-Flash | Nemotron-H |
|---|---|---|---|
| gram dictionary | PLE: orders {2,3}×8 heads×20M coprime-odd moduli, layer [1] | **Engram**: orders {2..4}×8 heads×16M×256 @ layers [1,14] ≈196B (arithmetic self-consistency certified in spec) | NGramEmbedding (paper) |
| softplus commutator | GDN `g=−exp(A_log)·softplus(a+dt_bias)` (sglang kernel verified) | **`scoring_func: sqrtsoftplus`** — softplus-family gate shipped in the MoE router itself | Mamba-2 `dt_softplus` |
| residual-stream mixer | hyper-connections `hc_count=4` | **mHC + Sinkhorn** (`hc_mult:4, hc_sinkhorn_iters:20`) — doubly stochastic = mixture of permutations (Birkhoff): the commutative mixer | — |
| MoE | 512/10 | 384/6 + 1 shared | ✓ |
| code, local, working | **SGLang Apache-2.0 ✓ (our tree)**; llama.cpp fork MIT | sglang/transformers 5.12.1 have `deepseek_v4`, **not `v41` yet** — MIT weights make vendoring trivial | Megatron/NeMo Apache |
| weights license | community FTQ derivative (upstream Qwen lineage Apache) | **MIT** | NVIDIA Open (not OSI) |
| runs on this 8GB/23GB box | serve path proven (FTQ + `--ngram-ssd`) | no (552B/16B act) | no (weights license + size) |

**Verdict:** V4.1-Flash = MIT production **blueprint** (confirms the
certified structure end-to-end: pad-token windowing `engram_pad_token_id:2`,
multi-head coprime-style buckets, softplus router gating, Sinkhorn residual
mixing). qwen4exp = the **local working instance** for experiments. The
recombination we own: *test-time writes* into a gram delta-table
(roadmap R1/R2) — absent from all three, and the whole point.

## Findings the Lean-first pass produced (all now executable)

1. **R2 windowing convention**: naive standalone-needle membership has false
   negatives; both-side sentinel padding does **not** fix it (decoys + padding
   witnessed in spec); anchored complete windows are sound-but-necessary;
   sufficiency needs chaining → R3. V4.1 shipping a pad token id validates the
   problem exists in production.
2. **Commutativity, not alternativity**, carries Zamolodchikov closure
   (quaternion counterexample certified; Artin insufficient) — so the gram
   bag channel (commutative) is where learned-write algebra is clean.
3. **Sinkhorn = the residual-side commutator** (numerically certified:
   doubly stochastic + permutation-equivariant) — completes the trichotomy:
   dictionary (Engram/PLE, read) · residual mixer (mHC/Sinkhorn, commutative)
   · commit rate (softplus/sqrtsoftplus, gate).
4. **V4.1 profile — EXACT reconstruction** (was: self-consistency): running
   the MIT reference's prime search (`find_next_prime`, globally-distinct
   `seen_primes`, 3 orders × 8 heads, layers [1,14]) at the config's 16M target
   reproduces BOTH `engram_num_embeddings` to the unit. Residues 6,168/16,682
   = accumulated prime overshoots; layer 14's larger total = inherited
   seen-set. Certified twice: Lean `v41_table_recon` + Python
   `cert_v41_prime_reconstruction`.
5. **R2 CLOSED by #1, fold families DIVERGE**: the reference left-pads with
   `pad_id` (V4.1 `engram_pad_token_id: 2`) while the served kernel truncates +
   cuts at EOS — and the hash itself is a *different algebra*: XOR of
   position-colored products mod **primes** (reference) vs positional
   polynomial mod odd coprimes (qwen4exp). Both certified; PLE-I/O treats the
   fold as a parameter (`SPEC.md` §2.1) — keys are NOT portable across families.

## Roadmap (canonical list lives in `GramDictionary.lean` §R)

- **R1 delta-write locality — DONE** (`refHash_congr_one_edit`; 40 keys/edit
  served-class, 144 V4.1-class; ple_io locality spot-suite mirrors it)
- **R5** multi-head CRT joint injectivity (concrete int64 bound certified:
  `2^63 < Πp`; general theorem next) · **R6** formal Sinkhorn proofs
  (convergence, equivariance, Birkhoff)
- **R3** de Bruijn order reconstruction (membership sufficiency / chaining —
  the anchored-window decoy in `ple_io` is the gap statement)
- Settle open semantics from `DeepSeek-V4.1-Flash/inference/` + weights
  (multiplier provenance: RNG-seeded vs published arrays; V4.1 pad-vs-truncate;
  compressed-vocab artifact — it defines the keys)
- Stage-0 probe: real tokenizer, both fold families × both head conventions →
  compression & co-occurrence curves (golden vectors = regression suite)
- Toy recombined model (torch, Apache parts): frozen gram table + softplus-gated
  side-table writer + mHC mixer → needle-membership eval vs KV baseline
