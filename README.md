# halogen-qwen4-35b-a3b-uncensored

How [OpenUncensored/Qwen4-35B-A3B-Uncensored](https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored) was
built into a [halogen](https://github.com/peonist-ai/halogen-flash-server) `.hgn` checkpoint for AMD Strix Halo, and
how it benchmarks against the GGUF releases on llama.cpp.

**Weights:** [huggingface.co/wanleung/halogen-qwen4-35b-a3b-uncensored-ht4](https://huggingface.co/wanleung/halogen-qwen4-35b-a3b-uncensored-ht4)

Unofficial; not affiliated with peonist-ai (halogen) or OpenUncensored.

## Results (Ryzen AI Max+ 395, 128 GB)

Decode tok/s, one request at a time, greedy, thinking off:

| engine / file | short answer | code | prefill @ 9.3k tokens |
|---|---|---|---|
| halogen, uncensored ht4 | 116 | 159 | 3,710 tok/s |
| halogen, stock ht4 | 116 | 164 | 3,728 tok/s |
| llama.cpp Q4_K_M + MTP | 60 | 68 | 1,059 tok/s |
| llama.cpp Q4_K_M | 53 | 53 | 1,133 tok/s |
| llama.cpp Q8_0 | 42 | 42 | 1,139 tok/s |

Full tables and notes: [results/RESULTS.md](results/RESULTS.md). Raw: `results/results.jsonl`, `results/llama-bench.md`.

## Why not convert the GGUF?

halogen 0.22.4's `convert` and its direct GGUF loading only accept **Qwen3.8-Flash-Next** GGUFs
(`convert IN.gguf OUT.hgn` asks for `qwen38-flash-next-mtp.hgn` on any other model). For Qwen4-35B-A3B the supported
path is `halogen quant` on BF16 safetensors.

## Why not the LoRA on stock halogen?

[OpenUncensored/Qwen4-35B-A3B-Uncensored-LoRA](https://huggingface.co/OpenUncensored/Qwen4-35B-A3B-Uncensored-LoRA)
is refused by halogen 0.22.4's `lora_to_hgn.py`: 26 of its 78 tensors are routed-expert parameters through PEFT
`target_parameters` (refused), another 26 target `mlp.shared_expert.down_proj` (not a supported target), and the tool
only knows Qwen3.8-27B as a base. Since that LoRA is the exact low-rank form of the edit, quantizing the merged BF16
weights gives the same model.

## Reproduce

```
MODELS=~/halogen-models-qwen4 WORK=~/qwen4-work ./scripts/quant.sh      # ~250 GB disk, ~1.5-2 h GPU, then verify
GGUF_DIR=... LLAMA_BIN=... MODELS=~/halogen-models-qwen4 ./bench/run_bench.sh
```

- `scripts/quant.sh` downloads halogen's stock Qwen4 files and the BF16 uncensored weights, builds the calibration
  text, runs `halogen quant` and `halogen verify --measure`.
- `scripts/make_calibration.py` turns UltraChat parquet into `{"messages": [...]}` JSONL.
- `scripts/gguf_tensor_types.py` lists the quant type of every tensor in a GGUF.
- `bench/api_bench.py` times any OpenAI-compatible server (TTFT, prefill and decode tok/s); every request starts
  with a unique nonce so prompt caches are never reused.
- `bench/run_bench.sh` runs llama-bench, llama-server (with and without the MTP draft head) and halogen.

### GPU access from containers

Rootless podman under the `runc` runtime ignores `--group-add keep-groups`, so halogen reports "ROCm reports no GPU
in this container". Use docker with the numeric `video` and `render` group ids (what the scripts do), or install
`crun`. The official llama.cpp Vulkan image also could not open the GPU here (it reports only the freedreno ICD
failing); building llama.cpp on the host with `-DGGML_VULKAN=ON` works.

## License

Apache-2.0 (scripts, and the model per its upstream license).
