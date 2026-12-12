"""M4-3 Web perf probe: sample FPS / memory / draw calls from the exported build under stress."""

import argparse
import json
import math
import os
import socket
import subprocess
import sys
import time
from playwright.sync_api import sync_playwright


def find_free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def percentile(values, pct):
    if not values:
        return 0.0
    ordered = sorted(values)
    k = (len(ordered) - 1) * (pct / 100.0)
    lo = int(math.floor(k))
    hi = int(math.ceil(k))
    if lo == hi:
        return ordered[lo]
    return ordered[lo] + (ordered[hi] - ordered[lo]) * (k - lo)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--docs", default=os.path.join(os.path.dirname(__file__), "..", "docs"))
    parser.add_argument("--screenshot", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--duration", type=float, default=60.0)
    parser.add_argument("--settle", type=float, default=6.0)
    parser.add_argument("--agvs", type=int, default=500)
    parser.add_argument("--cargo", type=int, default=1500)
    parser.add_argument("--extra", default="")
    parser.add_argument("--gpu", action="store_true")
    args = parser.parse_args()

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    port = find_free_port()
    srv = subprocess.Popen(
        [sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1", "--directory", args.docs],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    console_errors = []
    page_errors = []
    samples = []
    try:
        for _ in range(50):
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                    break
            except OSError:
                time.sleep(0.1)
        with sync_playwright() as p:
            launch_args = ["--enable-gpu", "--ignore-gpu-blocklist", "--use-angle=d3d11"] if args.gpu else []
            browser = p.chromium.launch(headless=True, args=launch_args)
            try:
                context = browser.new_context(viewport={"width": 1280, "height": 720})
                page = context.new_page()
                page.on("console", lambda m: console_errors.append(m.text) if m.type == "error" else None)
                page.on("pageerror", lambda e: page_errors.append(str(e)))
                url = (
                    f"http://127.0.0.1:{port}/index.html?fresh=1&stress=1"
                    f"&stress_agvs={args.agvs}&stress_cargo={args.cargo}&v={int(time.time())}{args.extra}"
                )
                print("open", url)
                page.goto(url, wait_until="domcontentloaded")
                page.wait_for_function("() => !document.getElementById('status')", timeout=30000)
                page.wait_for_function(
                    "() => window.__shelfProbe && window.__shelfProbe.stress_active === true", timeout=20000
                )
                print("settling", args.settle, "s")
                page.wait_for_timeout(int(args.settle * 1000))
                page.screenshot(path=args.screenshot)
                t0 = time.time()
                while time.time() - t0 < args.duration:
                    pr = page.evaluate("() => window.__shelfProbe || null")
                    jsheap = page.evaluate(
                        "() => performance.memory ? performance.memory.usedJSHeapSize / 1048576 : 0"
                    )
                    if pr:
                        samples.append(
                            {
                                "t": round(time.time() - t0, 2),
                                "fps": float(pr.get("fps", 0)),
                                "mem_mb": float(pr.get("mem_mb", 0)),
                                "jsheap_mb": round(float(jsheap), 2),
                                "draw_calls": int(pr.get("draw_calls", 0)),
                                "objects": int(pr.get("render_objects", 0)),
                                "entities": int(pr.get("stress_entities", 0)),
                            }
                        )
                    page.wait_for_timeout(500)
            finally:
                browser.close()
    finally:
        srv.terminate()
        try:
            srv.wait(timeout=5)
        except subprocess.TimeoutExpired:
            srv.kill()
            srv.wait()

    fps = [s["fps"] for s in samples]
    mem = [s["mem_mb"] for s in samples]
    jsheap = [s.get("jsheap_mb", 0.0) for s in samples]
    frame_ms = [1000.0 / f for f in fps if f > 0]
    n = len(samples)
    mean_fps = sum(fps) / n if n else 0.0
    p95_frame_ms = percentile(frame_ms, 95.0)
    p95_fps = 1000.0 / p95_frame_ms if p95_frame_ms > 0 else 0.0
    min_fps = min(fps) if fps else 0.0
    head = mem[: max(1, n // 10)]
    tail = mem[-max(1, n // 10) :]
    mem_drift = (sum(tail) / len(tail) - sum(head) / len(head)) if n else 0.0
    jhead = jsheap[: max(1, n // 10)]
    jtail = jsheap[-max(1, n // 10) :]
    js_drift = (sum(jtail) / len(jtail) - sum(jhead) / len(jhead)) if n else 0.0
    entities = samples[0]["entities"] if samples else 0
    summary = {
        "entities": entities,
        "samples": n,
        "duration_sec": args.duration,
        "fps_mean": round(mean_fps, 2),
        "fps_p95_frame_time": round(p95_fps, 2),
        "fps_min": round(min_fps, 2),
        "frame_ms_p95": round(p95_frame_ms, 2),
        "draw_calls_avg": round(sum(s["draw_calls"] for s in samples) / n, 1) if n else 0,
        "render_objects_avg": round(sum(s["objects"] for s in samples) / n, 1) if n else 0,
        "mem_mb_start": round(head[0], 2) if head else 0,
        "mem_mb_end": round(mem[-1], 2) if mem else 0,
        "mem_drift_mb": round(mem_drift, 2),
        "jsheap_mb_start": round(jhead[0], 2) if jhead else 0,
        "jsheap_mb_end": round(jsheap[-1], 2) if jsheap else 0,
        "jsheap_drift_mb": round(js_drift, 2),
        "console_errors": len(console_errors),
        "page_errors": len(page_errors),
        "samples_raw": samples,
    }
    with open(args.out, "w", encoding="utf-8") as f:
        f.write("M4-3 shelf-era Web performance probe\n")
        f.write(f"date: 2026-12-13\nentities: {entities} (AGV {args.agvs} + cargo {args.cargo} + normal sim entities)\n")
        f.write(f"duration: {args.duration}s, samples: {n} (500ms interval)\n")
        f.write(f"fps mean: {summary['fps_mean']}\n")
        f.write(f"fps P95 (95% frame time / worst 5%): {summary['fps_p95_frame_time']}\n")
        f.write(f"fps min: {summary['fps_min']}\n")
        f.write(f"frame time P95: {summary['frame_ms_p95']} ms\n")
        f.write(f"draw calls avg: {summary['draw_calls_avg']}\n")
        f.write(f"render objects avg: {summary['render_objects_avg']}\n")
        f.write(f"memory(js heap): start {summary['jsheap_mb_start']} MB -> end {summary['jsheap_mb_end']} MB (drift {summary['jsheap_drift_mb']} MB)\n")
        f.write(f"console errors: {len(console_errors)}, page errors: {len(page_errors)}\n")
        f.write("\nraw:\n")
        f.write(json.dumps(samples, ensure_ascii=False, indent=1))
    print(json.dumps({k: v for k, v in summary.items() if k != "samples_raw"}, ensure_ascii=False, indent=2))
    print("screenshot", args.screenshot, os.path.getsize(args.screenshot), "bytes")
    return 1 if (console_errors or page_errors or n == 0) else 0


if __name__ == "__main__":
    raise SystemExit(main())
