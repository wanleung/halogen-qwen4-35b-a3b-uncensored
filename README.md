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

## Serve (512k context)

```
hf download wanleung/halogen-qwen4-35b-a3b-uncensored-ht4 --local-dir ~/halogen-qwen4-uncensored
MODELS=~/halogen-qwen4-uncensored VISION=1 CTX=524288 KV_POOL=524288 ./serve/halogen-server.sh start
```

- `serve/halogen-server.sh` (start, stop, restart, status, logs, run) runs the halogen 0.22.4 container under docker.
  It serves an OpenAI- and Anthropic-compatible API on port 8731.
- `serve/halogen-qwen4.service` is a systemd user unit that runs the same script at boot. Edit the `/path/to`
  lines, copy it to `~/.config/systemd/user/`, then run `systemctl --user enable --now halogen-qwen4` and
  `loginctl enable-linger`.
- **Context:** halogen's default is 262,144 tokens per request, but the Qwen4 engine's native context is 1,048,576
  (no YaRN needed). `CTX=524288` sets `HALOGEN_CTX` to accept 512k. Without it, longer prompts are refused with
  `the prompt does not fit ... raise the context (HALOGEN_CTX)`.
- **Memory:** `KV_POOL=524288` (`HALOGEN_KV_POOL_POSITIONS`) keeps the KV pool at about 12.6 GiB (about 24 KiB per
  position), the same as the 262k default. Left unset, halogen sizes the pool to 2 × CTX, about 25 GiB for 512k.
  With a fixed pool, a single 512k request can use the whole pool, and other requests wait.
- **Prefill and timeouts:** very long prompts take minutes to prefill. Engram (the 19 GiB n-gram table in
  `-ngram.hgn`) is read through the page cache, so leave RAM free for it and raise client and proxy timeouts.
- **Defaults:** `BIND=0.0.0.0` with no API key. Use `BIND=127.0.0.1` to keep the server local-only.
- **Tested:** the server starts and reports `context_length: 524288`. Quality and speed past 262k have not been
  measured.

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

## Your own abliteration: the heretic fork

This build quantizes OpenUncensored's hand-tuned edit; heretic was not used. To search for your own edit of
[Qwen/Qwen4-35B-A3B](https://huggingface.co/Qwen/Qwen4-35B-A3B), use
[github.com/wanleung/heretic](https://github.com/wanleung/heretic). The original
[p-e-w/heretic](https://github.com/p-e-w/heretic) is archived and skips Qwen4's routed experts.

- **The problem:** Transformers 5 stores the routed experts of Qwen4 (and Qwen3 MoE, Qwen3.5 MoE, DeepSeek V3/V4,
  Mixtral and others) as one 3D tensor per layer, `mlp.experts.down_proj` (`[256, 2048, 512]` for Qwen4). Original
  heretic only finds experts stored as separate modules, so it silently edits only attention and the shared expert.
  OpenUncensored reports that an attention-only edit cost 6 MMLU points, while also editing the 256 routed experts
  kept MMLU flat.
- **The fix:** the Abliteration modifier edits fused experts as their own component, with a rank-r LoRA per expert
  (PEFT `target_parameters`), in all row-normalization modes including MPOA. The merged model keeps the original
  parameter names, so `halogen quant` can build an `.hgn` from it (see "Build the halogen files" below).
  `modify_fused_experts = false` reproduces original heretic.
- **Setup:** `pip install -U git+https://github.com/wanleung/heretic.git`, and in `config.toml` (the default
  modifier, ARA, does not edit fused experts):

  ```toml
  modifiers = [
      { plugin = "heretic.modifiers.abliteration.Abliteration" },
  ]
  ```

- **Build the halogen files:** save heretic's merged model (BF16), then point `scripts/quant.sh` at it with
  `SOURCE` and choose a new `NAME`:

  ```
  MODELS=~/halogen-models-qwen4 SOURCE=~/heretic-out/qwen4 \
    NAME=qwen4-35b-a3b-heretic-ht4 ./scripts/quant.sh
  ```

  It writes `NAME.hgn` and `NAME-ngram.hgn` into `MODELS` (about 1.5–2 h on a Strix Halo) and runs
  `halogen verify --measure` against the stock file. Serve it with `MODELS=~/halogen-models-qwen4
  MODEL=qwen4-35b-a3b-heretic-ht4 ./serve/halogen-server.sh start`.
- **Status:** tested on tiny random Qwen3 MoE and Qwen4 models; not yet run on the full model (about 110 GB in BF16,
  55.5B parameters including Engram), and the `SOURCE` path of `quant.sh` has not been run end to end. No refusal
  or quality numbers exist yet for a heretic-made Qwen4.

## Reproduce

```
MODELS=~/halogen-models-qwen4 WORK=~/qwen4-work ./scripts/quant.sh      # ~250 GB disk, ~1.5-2 h GPU, then verify
MODELS=~/halogen-models-qwen4 SOURCE=~/my-bf16-edit NAME=my-qwen4-ht4 ./scripts/quant.sh   # your own BF16 weights
GGUF_DIR=... LLAMA_BIN=... MODELS=~/halogen-models-qwen4 ./bench/run_bench.sh
```

- `scripts/quant.sh` downloads halogen's stock Qwen4 files (the quantization reference) and the BF16 uncensored
  weights, builds the calibration text, runs `halogen quant` and `halogen verify --measure`. `SOURCE` uses a local
  BF16 safetensors folder with `config.json` instead of downloading (for example a merged heretic model), and `NAME`
  sets the output name (default `qwen4-35b-a3b-uncensored-ht4`).
- `scripts/make_calibration.py` turns UltraChat parquet into `{"messages": [...]}` JSONL.
- `scripts/gguf_tensor_types.py` lists the quant type of every tensor in a GGUF.
- `bench/api_bench.py` times any OpenAI-compatible server (TTFT, prefill and decode tok/s); every request starts
  with a unique nonce so prompt caches are never reused.
- `bench/run_bench.sh` runs llama-bench, llama-server (with and without the MTP draft head) and halogen.
- `serve/` holds the start script and systemd unit (see [Serve](#serve-512k-context)).

### GPU access from containers

Rootless podman under the `runc` runtime ignores `--group-add keep-groups`, so halogen reports "ROCm reports no GPU
in this container". Use docker with the numeric `video` and `render` group ids (what the scripts do), or install
`crun`. The official llama.cpp Vulkan image also could not open the GPU here (it reports only the freedreno ICD
failing); building llama.cpp on the host with `-DGGML_VULKAN=ON` works.

## License

Apache-2.0 (scripts, and the model per its upstream license).
