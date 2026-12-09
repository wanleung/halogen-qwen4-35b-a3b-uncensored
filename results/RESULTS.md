# Qwen4-35B-A3B-Uncensored — llama.cpp vs halogen on Strix Halo (Ryzen AI Max+ 395, Radeon 8060S, 128 GB)

Date: 2026-12-09. Single request at a time, greedy, thinking off. Median of 3 runs.
Every API request starts with a unique nonce, so no prompt-cache reuse.
text2voice services were stopped during the runs.
Raw data: results.jsonl, llama-bench.md. Scripts: run_all.sh (llama-bench), run_api.sh, api_bench.py.

## llama-bench (llama.cpp d26407674, Vulkan/RADV, -fa 1, -ngl 99)

| GGUF | size | pp512 | pp4096 | tg128 |
|---|---|---|---|---|
| Q4_K_M | 33.5 GiB | 1207 | 1206 | 53.5 |
| Q8_0 | 55.3 GiB | 1212 | 1216 | 42.8 |

## API benchmark — decode tok/s (generation speed)

| engine / file | short_qa | code (512 tok) | long_prefill |
|---|---|---|---|
| llama.cpp Q4_K_M | 52.6 | 52.6 | 50.1 |
| llama.cpp Q8_0 | 42.5 | 42.1 | 39.9 |
| llama.cpp Q4_K_M + MTP | 59.6 | 68.4 | 71.5 |
| llama.cpp Q8_0 + MTP | 48.0 | 56.9 | 48.6 |
| halogen uncensored ht4 (.hgn, drafter-v2) | 116.4 | 158.6 | 119.5 |
| halogen stock ht4 (.hgn, drafter-v2) | 115.6 | 163.9 | 124.7 |

## API benchmark — ~9.3k-token prompt prefill

| engine / file | TTFT | prefill tok/s |
|---|---|---|
| llama.cpp Q4_K_M | 8.18 s | 1133 |
| llama.cpp Q8_0 | 8.14 s | 1139 |
| llama.cpp Q4_K_M + MTP | 8.75 s | 1059 |
| llama.cpp Q8_0 + MTP | 8.64 s | 1072 |
| halogen uncensored ht4 | 2.50 s | 3710 |
| halogen stock ht4 | 2.49 s | 3728 |

## Notes
- Speed only; quality was not measured. Q8_0 is the highest-fidelity file; halogen ht4 is ~4.2 bpw.
  For halogen quality vs stock: `halogen verify qwen4-35b-a3b-uncensored-ht4.hgn --base qwen4-35b-a3b-ht4.hgn --measure`.
- The long_prefill decode figures come from short answers (30–50 tokens), so they are noisier than the code column.
- Short-prompt prefill tok/s is mostly fixed overhead and is not meaningful; use the 9.3k-token row.
- The uncensored .hgn runs at the same speed as stock halogen, as expected (same format, 78 tensors differ).
- Halogen containers must run under docker with `--group-add 44 --group-add 993`; rootless podman with runc
  cannot open /dev/kfd here.

## Quality: `halogen verify --measure` vs stock ht4 (halogen 0.22.4)

| | stock ht4 | uncensored ht4 |
|---|---|---|
| quiz seed 1 / seed 2 | 77 / 83 of 120 | 80 / 80 of 120 |
| quiz total | 160 / 240 | 160 / 240 (delta 0.0, 95% CI ±5.4 pts, "underpowered") |
| decode (verify speed blocks) | 102.3 tok/s | 100.8 tok/s (−1.45%, CI −1.8 to −1.1%) |
| prefill | 1,428 tok/s | 1,428 tok/s |

KL was not measured: halogen 0.22.4's ppl tool fails on the stock `qwen4-35b-a3b-ht4.hgn`
(`layers.0.mlp.experts.down_proj.weight: an HT tensor whose shape and size do not match`).
Full log: verify.log.
