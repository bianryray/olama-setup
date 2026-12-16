#!/usr/bin/env python3
"""Load-test an Ollama server with increasing numbers of simultaneous requests.

Standard library only. Examples:
    python scripts/stress_test.py
    python scripts/stress_test.py --model qwen2.5-coder:7b --levels 1,2,4,8 --requests 8
    python scripts/stress_test.py --url http://192.168.1.50:11434

For each concurrency level it reports success/failure counts, latency (p50/p95),
time to first token, per-request generation speed and total throughput, so you can
see where response times start to degrade for multiple users.
"""

import argparse
import json
import statistics
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor

PROMPTS = [
    "Explain what a hash table is in three sentences.",
    "Write a Python function that reverses a linked list.",
    "List five tips for writing clear documentation.",
    "Summarize the causes of the French Revolution briefly.",
    "What is the difference between TCP and UDP?",
]


def post_json(url, payload, timeout):
    req = urllib.request.Request(
        url, data=json.dumps(payload).encode(), headers={"Content-Type": "application/json"}
    )
    return urllib.request.urlopen(req, timeout=timeout)


def one_request(args, i):
    payload = {
        "model": args.model,
        "prompt": PROMPTS[i % len(PROMPTS)],
        "stream": True,
        "options": {"num_predict": args.max_tokens},
    }
    start = time.perf_counter()
    first_token = None
    try:
        with post_json(f"{args.url}/api/generate", payload, args.timeout) as resp:
            final = {}
            for line in resp:
                if not line.strip():
                    continue
                chunk = json.loads(line)
                if "error" in chunk:
                    return {"ok": False, "error": chunk["error"]}
                if first_token is None and chunk.get("response"):
                    first_token = time.perf_counter() - start
                if chunk.get("done"):
                    final = chunk
        elapsed = time.perf_counter() - start
        tokens = final.get("eval_count", 0)
        gen_ns = final.get("eval_duration", 0)
        return {
            "ok": True,
            "latency": elapsed,
            "ttft": first_token if first_token is not None else elapsed,
            "tokens": tokens,
            "tok_s": tokens / (gen_ns / 1e9) if gen_ns else 0.0,
        }
    except (urllib.error.URLError, TimeoutError, ConnectionError, json.JSONDecodeError) as e:
        return {"ok": False, "error": str(e)}


def pct(values, p):
    if not values:
        return 0.0
    values = sorted(values)
    k = min(len(values) - 1, max(0, round(p / 100 * (len(values) - 1))))
    return values[k]


def run_level(args, concurrency):
    n = max(args.requests, concurrency)
    start = time.perf_counter()
    with ThreadPoolExecutor(max_workers=concurrency) as pool:
        results = list(pool.map(lambda i: one_request(args, i), range(n)))
    wall = time.perf_counter() - start
    ok = [r for r in results if r["ok"]]
    errors = [r["error"] for r in results if not r["ok"]]
    lat = [r["latency"] for r in ok]
    ttft = [r["ttft"] for r in ok]
    return {
        "concurrency": concurrency,
        "ok": len(ok),
        "failed": len(errors),
        "p50": pct(lat, 50),
        "p95": pct(lat, 95),
        "ttft_p50": pct(ttft, 50),
        "tok_s": statistics.mean([r["tok_s"] for r in ok]) if ok else 0.0,
        "total_tok_s": sum(r["tokens"] for r in ok) / wall if wall else 0.0,
        "errors": errors,
    }


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--url", default="http://127.0.0.1:11434", help="Ollama base URL")
    ap.add_argument("--model", help="model to test (default: first installed model)")
    ap.add_argument("--levels", default="1,2,4,8", help="comma-separated concurrency levels")
    ap.add_argument("--requests", type=int, default=8, help="requests per level (at least the level)")
    ap.add_argument("--max-tokens", type=int, default=128, help="tokens to generate per request")
    ap.add_argument("--timeout", type=float, default=300, help="per-request timeout in seconds")
    args = ap.parse_args()
    args.url = args.url.rstrip("/")

    try:
        with urllib.request.urlopen(f"{args.url}/api/tags", timeout=10) as resp:
            installed = [m["name"] for m in json.load(resp).get("models", [])]
    except (urllib.error.URLError, TimeoutError, ConnectionError) as e:
        sys.exit(f"Cannot reach Ollama at {args.url}: {e}")
    if not installed:
        sys.exit("No models installed. Pull one first: docker exec ollama ollama pull <model>")
    if not args.model:
        args.model = installed[0]
    elif args.model not in installed and f"{args.model}:latest" not in installed:
        sys.exit(f"Model {args.model!r} not installed. Installed: {', '.join(installed)}")

    levels = [int(x) for x in args.levels.split(",") if x.strip()]
    print(f"Target: {args.url}   Model: {args.model}   Tokens/request: {args.max_tokens}")
    print("Warming up (loads the model into memory)...")
    warm = one_request(args, 0)
    if not warm["ok"]:
        sys.exit(f"Warm-up request failed: {warm['error']}")
    print()

    header = f"{'users':>5} {'ok':>4} {'fail':>4} {'p50 s':>7} {'p95 s':>7} {'1st tok s':>9} {'tok/s each':>10} {'tok/s total':>11}"
    print(header)
    print("-" * len(header))
    all_errors = []
    for c in levels:
        r = run_level(args, c)
        print(
            f"{r['concurrency']:>5} {r['ok']:>4} {r['failed']:>4} {r['p50']:>7.1f} {r['p95']:>7.1f} "
            f"{r['ttft_p50']:>9.2f} {r['tok_s']:>10.1f} {r['total_tok_s']:>11.1f}"
        )
        all_errors += r["errors"]

    print()
    print("users: simultaneous requests. 1st tok: wait before text starts appearing.")
    print("tok/s each: speed one user sees. tok/s total: whole server throughput.")
    print("If 'p95' or '1st tok' jumps sharply at a level, requests are queueing: raise")
    print("OLLAMA_NUM_PARALLEL in .env (needs spare VRAM) or expect waits at that many users.")
    if all_errors:
        print(f"\n{len(all_errors)} failed request(s). First error: {all_errors[0]}")
        sys.exit(1)


if __name__ == "__main__":
    main()
