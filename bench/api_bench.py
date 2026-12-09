#!/usr/bin/env python3
"""Same-prompt throughput benchmark against any OpenAI-compatible /v1/chat/completions server.

Usage: api_bench.py BASE_URL LABEL [--runs N] [--max-tokens N] [--out results.jsonl]
Measures, per prompt: time to first token (TTFT), prompt tokens, completion tokens,
prefill tok/s (prompt_tokens / TTFT) and decode tok/s ((completion_tokens - 1) / (t_end - t_first)).
Greedy (temperature 0), thinking off, one request at a time.
"""
import argparse, json, statistics, time, urllib.request, uuid

LONG_CTX = ("The history of computing spans mechanical calculators, vacuum tubes, transistors, "
            "integrated circuits and modern accelerators. ") * 400  # ~8k tokens

PROMPTS = {
    "short_qa": "Explain in three paragraphs why the sky is blue.",
    "code": "Write a Python function that parses an ISO-8601 duration string like 'P3DT4H12M' into seconds, with tests.",
    "long_prefill": LONG_CTX + "\n\nSummarise the text above in two sentences.",
}


def run(base, prompt, max_tokens, model):
    # A unique first line defeats server-side prompt/prefix caching, so every run does a full prefill.
    prompt = f"[run {uuid.uuid4().hex}]\n" + prompt
    body = {
        "model": model,
        "messages": [{"role": "user", "content": prompt}],
        "max_tokens": max_tokens,
        "temperature": 0,
        "stream": True,
        "stream_options": {"include_usage": True},
        "chat_template_kwargs": {"enable_thinking": False},
    }
    req = urllib.request.Request(base.rstrip("/") + "/v1/chat/completions",
                                 data=json.dumps(body).encode(), headers={"Content-Type": "application/json"})
    t0 = time.perf_counter(); t_first = None; usage = None; n_chunks = 0
    with urllib.request.urlopen(req, timeout=1800) as r:
        for line in r:
            line = line.decode().strip()
            if not line.startswith("data:"):
                continue
            data = line[5:].strip()
            if data == "[DONE]":
                break
            j = json.loads(data)
            if j.get("usage"):
                usage = j["usage"]
            for c in j.get("choices") or []:
                if (c.get("delta") or {}).get("content") or (c.get("delta") or {}).get("reasoning_content"):
                    n_chunks += 1
                    if t_first is None:
                        t_first = time.perf_counter()
    t_end = time.perf_counter()
    pt = (usage or {}).get("prompt_tokens")
    ct = (usage or {}).get("completion_tokens") or n_chunks
    ttft = (t_first or t_end) - t0
    dec = (ct - 1) / (t_end - t_first) if t_first and ct > 1 and t_end > t_first else None
    return {"ttft_s": ttft, "prompt_tokens": pt, "completion_tokens": ct,
            "prefill_tps": (pt / ttft) if pt else None, "decode_tps": dec, "total_s": t_end - t0}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("base"); ap.add_argument("label")
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--max-tokens", type=int, default=512)
    ap.add_argument("--model", default="default")
    ap.add_argument("--out", default="results.jsonl")
    a = ap.parse_args()
    run(a.base, "Say hi.", 8, a.model)  # warm-up
    for name, p in PROMPTS.items():
        rs = [run(a.base, p, a.max_tokens, a.model) for _ in range(a.runs)]
        med = lambda k: statistics.median([r[k] for r in rs if r[k] is not None]) if any(r[k] is not None for r in rs) else None
        row = {"label": a.label, "prompt": name, "runs": a.runs, "prompt_tokens": rs[0]["prompt_tokens"],
               "completion_tokens": med("completion_tokens"), "ttft_s": med("ttft_s"),
               "prefill_tps": med("prefill_tps"), "decode_tps": med("decode_tps")}
        print(json.dumps(row), flush=True)
        with open(a.out, "a") as f:
            f.write(json.dumps(row) + "\n")


if __name__ == "__main__":
    main()
