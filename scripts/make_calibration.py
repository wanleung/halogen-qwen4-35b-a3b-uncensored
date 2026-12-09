#!/usr/bin/env python3
# UltraChat parquet -> ~1.3M characters (~280k tokens) of chat as JSONL ({"messages": [...]} per line) for `halogen quant --text`.
# Usage: make_calibration.py IN.parquet OUT.jsonl   (needs pyarrow)
import json, sys, pyarrow.parquet as pq
t = pq.read_table(sys.argv[1], columns=["messages"]).to_pylist()
chars = 0; n = 0
with open(sys.argv[2], "w") as f:
    for row in t:
        m = [{"role": x["role"], "content": x["content"]} for x in row["messages"]]
        f.write(json.dumps({"messages": m}, ensure_ascii=False) + "\n")
        chars += sum(len(x["content"]) for x in m); n += 1
        if chars > 1_300_000: break
print(n, "conversations,", chars, "chars (~", chars // 4, "tokens)")
