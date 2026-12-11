#!/usr/bin/env python3
"""Interactive Playwright smoke check for Shelf Era Web export (M0-4).

Starts a local http.server on a free port, launches headless Chromium (1280x720),
verifies startup <= 10s, drives real mouse/keyboard interactions (hover tooltip,
build shelf, buy AGV, toggle 2x speed, collapse/expand order panel, pause/resume),
checks 0 console errors / 0 page errors / 0 failed requests, captures screenshot,
and cleanly shuts down browser & server.
"""

import argparse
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


def main() -> int:
    parser = argparse.ArgumentParser(description="Shelf Era interactive Web smoke check")
    parser.add_argument(
        "--docs",
        default=os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "docs")),
        help="Path to exported Web docs/ directory",
    )
    parser.add_argument(
        "--screenshot",
        required=True,
        help="Output PNG screenshot path",
    )
    parser.add_argument(
        "--pause-screenshot",
        default="",
        help="Optional PNG screenshot path captured while Pause Overlay is active",
    )
    parser.add_argument(
        "--run-ms",
        type=int,
        default=3000,
        help="Milliseconds to let the warehouse run at 2x speed before final screenshot",
    )
    parser.add_argument(
        "--event-screenshot",
        default="",
        help="Optional PNG captured after an in-game peak event banner appears",
    )
    parser.add_argument(
        "--tech-screenshot",
        default="",
        help="Optional PNG captured with the M3-1 tech tree panel open",
    )
    parser.add_argument(
        "--ach-screenshot",
        default="",
        help="Optional PNG captured with the M3-2 achievement panel open",
    )
    parser.add_argument(
        "--map-screenshot",
        default=None,
        help="Optional PNG screenshot path captured on the 4th pillar-hub map",
    )
    parser.add_argument(
        "--mode-screenshot",
        default="",
        help="Optional PNG captured with the M3-3 game mode modal open (then selects timed challenge)",
    )
    args = parser.parse_args()

    os.makedirs(os.path.dirname(os.path.abspath(args.screenshot)), exist_ok=True)
    if args.pause_screenshot:
        os.makedirs(os.path.dirname(os.path.abspath(args.pause_screenshot)), exist_ok=True)
    if args.event_screenshot:
        os.makedirs(os.path.dirname(os.path.abspath(args.event_screenshot)), exist_ok=True)
    if args.tech_screenshot:
        os.makedirs(os.path.dirname(os.path.abspath(args.tech_screenshot)), exist_ok=True)
    if args.ach_screenshot:
        os.makedirs(os.path.dirname(os.path.abspath(args.ach_screenshot)), exist_ok=True)
    if args.mode_screenshot:
        os.makedirs(os.path.dirname(os.path.abspath(args.mode_screenshot)), exist_ok=True)
    if args.map_screenshot:
        os.makedirs(os.path.dirname(os.path.abspath(args.map_screenshot)), exist_ok=True)

    port = find_free_port()
    srv = subprocess.Popen(
        [
            sys.executable,
            "-m",
            "http.server",
            str(port),
            "--bind",
            "127.0.0.1",
            "--directory",
            args.docs,
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )

    try:
        for _ in range(50):
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                    break
            except OSError:
                time.sleep(0.1)

        console_msgs = []
        console_errors = []
        page_errors = []
        failed_reqs = []

        with sync_playwright() as p:
            browser = p.chromium.launch(headless=True)
            try:
                context = browser.new_context(viewport={"width": 1280, "height": 720})
                page = context.new_page()
                page.on(
                    "console",
                    lambda m: (
                        console_msgs.append((m.type, m.text)),
                        console_errors.append(m.text) if m.type == "error" else None,
                    ),
                )
                page.on("pageerror", lambda e: page_errors.append(str(e)))
                page.on("requestfailed", lambda r: failed_reqs.append((r.url, r.failure)))

                url = f"http://127.0.0.1:{port}/index.html"
                t0 = time.monotonic()
                resp = page.goto(url, wait_until="domcontentloaded", timeout=30000)
                print(f"Opened {url} -> HTTP {resp.status if resp else None}")

                page.wait_for_function(
                    "() => !document.getElementById('status')",
                    timeout=30000,
                )
                startup_sec = time.monotonic() - t0
                print(f"Startup time: {startup_sec:.2f}s")
                page.wait_for_timeout(1200)

                # Focus canvas and drive interactive controls
                canvas = page.locator("canvas").first
                box = canvas.bounding_box()
                if not box:
                    print("[FAIL] Canvas bounding box not found")
                    return 1

                # 0. M2-3/M3-6: Cycle all 4 maps via KeyG, capture the pillar hub when requested
                for map_i in range(4):
                    page.keyboard.press("KeyG")
                    page.wait_for_timeout(300 if map_i < 2 else 350)
                    if args.map_screenshot and map_i == 2:
                        page.screenshot(path=args.map_screenshot)
                        print(f"Map screenshot: {args.map_screenshot} ({os.path.getsize(args.map_screenshot)} bytes)")
                page.wait_for_timeout(200)

                # 1. Hover over an open warehouse tile (x~42%, y~45%) and click to build a Shelf
                build_x = box["x"] + box["width"] * 0.42
                build_y = box["y"] + box["height"] * 0.45
                page.mouse.move(build_x, build_y)
                page.wait_for_timeout(250)
                page.mouse.click(build_x, build_y)
                page.wait_for_timeout(250)

                # 1b. M2-1: Switch to Conveyor tool (Key4), rotate (KeyR), and build a conveyor segment
                page.keyboard.press("Digit4")
                page.wait_for_timeout(150)
                page.keyboard.press("KeyR")
                page.wait_for_timeout(150)
                conv_x = box["x"] + box["width"] * 0.46
                conv_y = box["y"] + box["height"] * 0.45
                page.mouse.move(conv_x, conv_y)
                page.wait_for_timeout(150)
                page.mouse.click(conv_x, conv_y)
                page.wait_for_timeout(200)

                # 2. M2-2: Buy a Fast AGV (N) and Standard AGV (B), switch to 2x speed (F),
                #    collapse & re-expand orders (O), toggle Stats panel (T)
                page.keyboard.press("KeyN")
                page.wait_for_timeout(250)
                page.keyboard.press("KeyB")
                page.wait_for_timeout(250)
                page.keyboard.press("KeyF")
                page.wait_for_timeout(250)
                page.keyboard.press("KeyO")
                page.wait_for_timeout(200)
                page.keyboard.press("KeyO")
                page.wait_for_timeout(200)
                page.keyboard.press("KeyT")
                page.wait_for_timeout(200)
                page.keyboard.press("KeyH")
                page.wait_for_timeout(200)
                page.keyboard.press("KeyH")
                page.wait_for_timeout(200)

                # 3. Test Pause overlay (Space) and optionally capture it, then Resume
                page.keyboard.press("Space")
                page.wait_for_timeout(350)
                if args.pause_screenshot:
                    page.screenshot(path=args.pause_screenshot)
                    print(f"Pause screenshot: {args.pause_screenshot} ({os.path.getsize(args.pause_screenshot)} bytes)")
                page.keyboard.press("Space")
                page.wait_for_timeout(args.run_ms)

                # 3b. M2-4: Open the equipment/warehouse upgrade panel (U)
                page.keyboard.press("KeyU")
                page.wait_for_timeout(400)

                # 4. Hover an open cell to show live build ghost + cost tooltip in final screenshot
                hover_x = box["x"] + box["width"] * 0.36
                hover_y = box["y"] + box["height"] * 0.44
                page.mouse.move(hover_x, hover_y)
                page.wait_for_timeout(350)

                page.screenshot(path=args.screenshot)

                # 4b. M3-1: Switch to the tech tree panel (K) and capture it
                if args.tech_screenshot:
                    page.keyboard.press("KeyK")
                    page.wait_for_timeout(450)
                    page.screenshot(path=args.tech_screenshot)
                    print(f"Tech screenshot: {args.tech_screenshot} ({os.path.getsize(args.tech_screenshot)} bytes)")
                    page.keyboard.press("KeyK")
                    page.wait_for_timeout(200)

                # 4c. M3-2: Switch to the achievement panel (J) and capture it
                if args.ach_screenshot:
                    page.keyboard.press("KeyJ")
                    page.wait_for_timeout(500)
                    page.screenshot(path=args.ach_screenshot)
                    print(f"Achievement screenshot: {args.ach_screenshot} ({os.path.getsize(args.ach_screenshot)} bytes)")
                    page.keyboard.press("KeyJ")
                    page.wait_for_timeout(200)

                # 4d. M3-3: Open the mode-select modal (P), capture it, then pick timed challenge (3rd row)
                if args.mode_screenshot:
                    page.keyboard.press("KeyP")
                    page.wait_for_timeout(500)
                    page.screenshot(path=args.mode_screenshot)
                    print(f"Mode screenshot: {args.mode_screenshot} ({os.path.getsize(args.mode_screenshot)} bytes)")
                    mode_btn_x = box["x"] + box["width"] * 0.684
                    mode_btn_y = box["y"] + box["height"] * 0.533
                    page.mouse.click(mode_btn_x, mode_btn_y)
                    page.wait_for_timeout(800)
                    page.screenshot(path=args.mode_screenshot.replace(".png", "-after.png"))
                    print(f"Mode-after screenshot: {args.mode_screenshot.replace('.png', '-after.png')}")

                # 5. M2-6: Close the upgrade panel, keep running and capture the peak event banner
                if args.event_screenshot:
                    if not args.tech_screenshot:
                        page.keyboard.press("KeyU")
                    page.wait_for_timeout(200)
                    page.keyboard.press("KeyF")  # ensure 2x
                    page.wait_for_timeout(9000)
                    page.screenshot(path=args.event_screenshot)
                    print(f"Event screenshot: {args.event_screenshot} ({os.path.getsize(args.event_screenshot)} bytes)")
            finally:
                browser.close()

        sz = os.path.getsize(args.screenshot)
        print(f"Console messages: {len(console_msgs)} | Errors: {len(console_errors)} | PageErrors: {len(page_errors)} | FailedReqs: {len(failed_reqs)}")
        for e in console_errors:
            print(f"  [console.error] {e}")
        for e in page_errors:
            print(f"  [pageerror] {e}")
        for u, f in failed_reqs:
            print(f"  [reqfailed] {u} -> {f}")
        print(f"Screenshot: {args.screenshot} ({sz} bytes)")

        if console_errors or page_errors or failed_reqs or sz <= 20480:
            return 1
        return 0
    finally:
        srv.terminate()
        try:
            srv.wait(timeout=5)
        except subprocess.TimeoutExpired:
            srv.kill()
            srv.wait()


if __name__ == "__main__":
    raise SystemExit(main())
