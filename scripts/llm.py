#!/usr/bin/env python3
"""
llm.py — pipe text through the local inference-router at P0.

Usage:
  cat src/road_cmd.cpp | python3 scripts/llm.py
  cat src/road_cmd.cpp | python3 scripts/llm.py --tier general-mid
  python3 scripts/llm.py --system "You are a concise C++ summariser." < file
  python3 scripts/llm.py --prompt "Summarise:" < file

Tiers (smallest first — pick the floor; router upgrades on pressure):
  general-mini  Phi-4-mini 3.8B    — single-file summary, classification, regex-y stuff
  general-mid   Qwen3-30B-A3B MoE  — multi-file reasoning, refactor sketches
  general       Qwen3-80B-A3B Q4   — hard reasoning, nuanced review

See ../CLAUDE.md §11 for full guidance on when to offload vs. think yourself.

Stdlib only — no `pip install` needed.
"""
import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request

ROUTER = os.environ.get("ROUTER_URL", "http://192.168.178.71:4007")
KEY = os.environ.get("ROUTER_KEY", "sk-aUvaprdviXFPekVms94fuQ")
SOURCE = os.environ.get("ROUTER_SOURCE", "claude-code-openttd-battle")

DEFAULT_SYSTEM = (
    "You are a concise senior C++ engineer summarising OpenTTD source code. "
    "Default to bullet points. Focus on what state changes and what Commands "
    "are defined. No filler."
)


def _request(method: str, path: str, body: dict | None = None,
             timeout: float = 15.0) -> dict:
    url = f"{ROUTER}{path}"
    data = None if body is None else json.dumps(body).encode("utf-8")
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Authorization", f"Bearer {KEY}")
    req.add_header("X-Source", SOURCE)
    if data is not None:
        req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as e:
        detail = e.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {e.code} {method} {path}: {detail}") from e


def ask(prompt: str, tier: str, system: str, max_tokens: int) -> str:
    msgs = []
    if system:
        msgs.append({"role": "system", "content": system})
    msgs.append({"role": "user", "content": prompt})
    payload = {"model": tier, "messages": msgs, "max_tokens": max_tokens}

    job_id = _request("POST", "/jobs", payload)["job_id"]

    waited = 0
    while True:
        j = _request("GET", f"/jobs/{job_id}")
        status = j["status"]
        if status == "done":
            return j["result"]["choices"][0]["message"]["content"]
        if status == "failed":
            raise RuntimeError(f"job {job_id} failed: {j.get('error')}")
        # No client-side deadline. Queue depth varies; trust it.
        time.sleep(2)
        waited += 2
        if waited and waited % 60 == 0:
            print(
                f"# still waiting on {job_id} ({status}, {waited}s elapsed)",
                file=sys.stderr,
            )


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    ap.add_argument("--tier", default="general-mini",
                    choices=["general-mini", "general-mid", "general"])
    ap.add_argument("--system", default=DEFAULT_SYSTEM,
                    help="System prompt (defaults to a concise C++ summariser).")
    ap.add_argument("--prompt", default="",
                    help="Prefix prepended to stdin before sending.")
    ap.add_argument("--max-tokens", type=int, default=800)
    args = ap.parse_args()

    body = sys.stdin.read()
    if not body.strip() and not args.prompt:
        print("llm.py: no input on stdin and no --prompt", file=sys.stderr)
        return 2

    prompt = (args.prompt + "\n\n" + body).strip() if args.prompt else body
    try:
        print(ask(prompt, args.tier, args.system, args.max_tokens))
    except Exception as e:
        print(f"llm.py: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
