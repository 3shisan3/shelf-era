"""Playwright walkthrough for the M4-2 5-step tutorial on the exported Web build."""

import argparse
import json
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


def probe(page):
    return page.evaluate("() => window.__shelfProbe || null")


def click_rect(page, rect):
    assert rect, "missing ui rect"
    page.mouse.click(rect["x"] + rect["w"] / 2.0, rect["y"] + rect["h"] / 2.0)


def wait_step(page, step, timeout=20.0):
    end = time.time() + timeout
    while time.time() < end:
        p = probe(page)
        if p and int(p.get("tutorial_step", -1)) == step:
            return p
        page.wait_for_timeout(200)
    raise AssertionError(f"timeout waiting for tutorial_step={step}, probe={probe(page)}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--docs", default=os.path.join(os.path.dirname(__file__), "..", "docs"))
    parser.add_argument("--screenshot", required=True)
    args = parser.parse_args()

    os.makedirs(os.path.dirname(os.path.abspath(args.screenshot)), exist_ok=True)
    port = find_free_port()
    srv = subprocess.Popen(
        [sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1", "--directory", args.docs],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    console_errors = []
    page_errors = []
    try:
        for _ in range(50):
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                    break
            except OSError:
                time.sleep(0.1)
        with sync_playwright() as p:
            browser = p.chromium.launch(headless=True)
            try:
                context = browser.new_context(viewport={"width": 1280, "height": 720})
                page = context.new_page()
                page.on("console", lambda m: console_errors.append(m.text) if m.type == "error" else None)
                page.on("pageerror", lambda e: page_errors.append(str(e)))
                page.goto(f"http://127.0.0.1:{port}/index.html?fresh=1&v={int(time.time())}", wait_until="domcontentloaded")
                page.wait_for_function("() => !document.getElementById('status')", timeout=30000)
                page.wait_for_function("() => window.__shelfProbe && window.__shelfProbe.tutorial_active === true", timeout=20000)
                p0 = probe(page)
                print("step0:", json.dumps(p0, ensure_ascii=False))
                assert int(p0["tutorial_step"]) == 0, p0
                page.screenshot(path=args.screenshot.replace(".png", "-step1.png"))

                # Step 1: select shelf tool then build on a known free starter-map cell (4,7).
                click_rect(page, p0["ui_rects"].get("shelf_tool"))
                page.wait_for_timeout(300)
                page.mouse.click(326, 376)
                p1 = wait_step(page, 1, 15.0)
                print("step1:", json.dumps(p1, ensure_ascii=False))
                assert int(p1["shelves"]) >= 22, p1
                page.screenshot(path=args.screenshot.replace(".png", "-step2.png"))

                # Step 2: buy a standard AGV from the bottom bar.
                click_rect(page, p1["ui_rects"].get("buy_standard"))
                p2 = wait_step(page, 2, 15.0)
                print("step2:", json.dumps(p2, ensure_ascii=False))
                assert int(p2["agvs"]) >= 4, p2
                page.screenshot(path=args.screenshot.replace(".png", "-step3.png"))

                # Step 3: click the first order card to pin it.
                orect = p2["ui_rects"].get("orders", {})
                page.mouse.click(orect["x"] + orect["w"] / 2.0, orect["y"] + 62)
                p3 = wait_step(page, 3, 15.0)
                print("step3:", json.dumps(p3, ensure_ascii=False))
                page.screenshot(path=args.screenshot.replace(".png", "-step4.png"))

                # Step 4: speed up and wait for the first delivery.
                click_rect(page, p3["ui_rects"].get("speed2x"))
                baseline = int(p3["completed_orders"])
                end = time.time() + 120.0
                p4 = None
                while time.time() < end:
                    cur = probe(page)
                    if cur and int(cur.get("tutorial_step", -1)) == 4 and int(cur.get("completed_orders", 0)) > baseline:
                        p4 = cur
                        break
                    page.wait_for_timeout(400)
                assert p4 is not None, f"no delivery in 120s, probe={probe(page)}"
                print("step4:", json.dumps(p4, ensure_ascii=False))
                page.screenshot(path=args.screenshot.replace(".png", "-step5.png"))

                # Step 5: open the stats panel.
                click_rect(page, probe(page)["ui_rects"].get("stats"))
                end = time.time() + 15.0
                p5 = None
                while time.time() < end:
                    cur = probe(page)
                    if cur and (cur.get("tutorial_completed") is True or int(cur.get("tutorial_step", -1)) >= 5):
                        p5 = cur
                        break
                    page.wait_for_timeout(200)
                assert p5 is not None, f"tutorial did not complete, probe={probe(page)}"
                print("step5:", json.dumps(p5, ensure_ascii=False))
                assert p5["tutorial_completed"] is True, p5
                page.wait_for_timeout(500)
                page.screenshot(path=args.screenshot)
            finally:
                browser.close()
    finally:
        srv.terminate()
        try:
            srv.wait(timeout=5)
        except subprocess.TimeoutExpired:
            srv.kill()
            srv.wait()

    print(f"console_errors={len(console_errors)} page_errors={len(page_errors)}")
    for e in console_errors:
        print("  [console]", e)
    for e in page_errors:
        print("  [pageerror]", e)
    print(f"screenshot={args.screenshot} ({os.path.getsize(args.screenshot)} bytes)")
    return 1 if (console_errors or page_errors) else 0


if __name__ == "__main__":
    raise SystemExit(main())
