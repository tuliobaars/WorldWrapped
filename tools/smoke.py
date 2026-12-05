"""Headless smoke test of both hosts (taiga DLV-30): the page loads without console errors and
every chapter renders. Needs Python 3 with playwright (pip install playwright; playwright install chromium).

    python tools/smoke.py dist/worldwrapped.html          # the standalone HTML file
    python tools/smoke.py http://127.0.0.1:7002           # a running Shiny app (shiny::runApp(port = 7002))

Set CHROME=/path/to/chrome to use a specific browser binary. Exits 1 on any failure.
"""
import asyncio
import os
import pathlib
import sys

from playwright.async_api import async_playwright

CHECKS = {
    "story cards": "document.querySelectorAll('.ww-deck:not([hidden]) .ww-slide').length",
    "active card": "document.querySelectorAll('.ww-slide.is-active').length",
    "tiles filled": "document.querySelectorAll('.ww-tile .ww-tile-body').length",
    "chart dominators": "document.querySelectorAll('[data-list=dominators] .ww-row').length",
    "market dots": "document.querySelectorAll('.ww-mdot').length",
    "journey steps": "document.querySelectorAll('.ww-step').length",
    "mood chart lines": "document.querySelectorAll('[data-chart=mood] .ww-line').length",
    "artists": "document.querySelectorAll('[data-list=artists] .ww-hbar').length",
    "market verdict": "document.querySelectorAll('[data-part=verdict] .ww-verdict-big').length",
    "market top songs": "document.querySelectorAll('[data-part=top] .ww-row').length",
    "bubbles": "document.querySelectorAll('[data-chart=scatter] .ww-bubble').length",
    "events listed": "document.querySelectorAll('[data-ev-list] .ww-ev-row').length",
    "event verdict": "document.querySelectorAll('.ww-ev-verdict .ww-verdict-big').length",
    "event fingerprint": "document.querySelectorAll('.ww-fp-row').length",
    "event chart": "document.querySelectorAll('[data-ev-chart] .ww-line').length",
    "event market dots": "document.querySelectorAll('.ww-evdot').length",
    "news stories": "document.querySelectorAll('[data-nd-grid] .ww-nd-card').length",
    "news coverage bars": "document.querySelectorAll('[data-nd-grid] .ww-nd-stack i').length",
    "news river": "document.querySelectorAll('[data-nd-river] rect').length",
    "market shocks": "document.querySelectorAll('[data-stocks-shocks] .ww-ev-row').length",
    "preview buttons": "document.querySelectorAll('[data-action=preview]').length",
}


async def run(target):
    url = target if target.startswith("http") else pathlib.Path(target).resolve().as_uri()
    failures, errors = [], []
    async with async_playwright() as p:
        opts = {"executable_path": os.environ["CHROME"]} if os.environ.get("CHROME") else {}
        browser = await p.chromium.launch(**opts)
        page = await browser.new_page(viewport={"width": 1440, "height": 900})
        page.on("pageerror", lambda e: errors.append(f"page error: {e}"))
        # the preview loads Spotify's player only when asked; offline, that request fails: not a page error
        page.on("console", lambda m: errors.append(f"console {m.type}: {m.text}")
                if m.type == "error" and "open.spotify.com" not in (m.location or {}).get("url", "") else None)
        await page.goto(url)
        await page.wait_for_function("document.getElementById('ww') && document.getElementById('ww').dataset.ready === '1'", timeout=30000)
        # chapters render as they come near the viewport: walk through them (markets and the events
        # panel come from the server in Shiny, so give the transport a moment)
        for sec in ["overview", "journey", "trends", "you", "events", "news", "stocks", "markets", "sound"]:
            await page.evaluate(f"document.getElementById('{sec}').scrollIntoView()")
            await page.wait_for_timeout(900)
        await page.wait_for_timeout(1500)
        for name, js in CHECKS.items():
            n = await page.evaluate(js)
            status = "ok" if n > 0 else "FAIL"
            if n == 0:
                failures.append(name)
            print(f"  {status:4} {name}: {n}")
        # Explore: an example goes through the checks (and the server, in Shiny) to a verdict;
        # a file with a spreadsheet formula is refused
        await page.evaluate("document.getElementById('explore').scrollIntoView()")
        await page.click('[data-example="news"]')
        try:
            await page.wait_for_function("document.querySelector('[data-ex-result] .ww-ex-verdict')", timeout=60000)
            print("  ok   explore: example checked and compared")
        except Exception:
            failures.append("explore example"); print("  FAIL explore example")
        await page.set_input_files('[data-ex-file]', files=[{"name": "evil.csv", "mimeType": "text/csv",
                                                            "buffer": b"date,v\n2024-01-01,1\n2024-01-02,=cmd|' /C calc'!A0\n"}])
        await page.wait_for_timeout(1500)
        refused = await page.inner_text('[data-ex-report-title]')
        if refused != "Refused":
            failures.append("explore refusal")
        print(f"  {'ok' if refused == 'Refused' else 'FAIL':4} explore: formula upload refused")
        # JSON: a Spotify streaming history (made up, in the extended format) goes through the JSON checks
        # (in pieces to the server, in Shiny) to a verdict; JSON with a reserved key is refused
        await page.click('[data-example="spotify"]')
        try:
            await page.wait_for_function("document.querySelector('[data-ex-result] .ww-ex-verdict') && /Spotify extended/.test(document.querySelector('[data-ex-report]').textContent)", timeout=90000)
            print("  ok   explore: Spotify JSON checked and compared")
        except Exception:
            failures.append("explore JSON"); print("  FAIL explore JSON")
        await page.set_input_files('[data-ex-file]', files=[{"name": "evil.json", "mimeType": "application/json",
                                                            "buffer": b'[{"__proto__":{"x":1},"date":"2024-01-01"},{"date":"2024-01-02"}]'}])
        await page.wait_for_timeout(1500)
        refused = await page.inner_text('[data-ex-report-title]')
        if refused != "Refused":
            failures.append("explore JSON refusal")
        print(f"  {'ok' if refused == 'Refused' else 'FAIL':4} explore: JSON with a reserved key refused")
        # the news desk: a story opens in the sheet, with its timeline and headlines
        await page.evaluate("document.getElementById('news').scrollIntoView()")
        await page.wait_for_timeout(600)
        await page.click('[data-nd-grid] .ww-nd-card')
        await page.wait_for_timeout(600)
        ok = await page.evaluate("!!document.querySelector('[data-sheet] .ww-nd-tl rect') && document.querySelectorAll('[data-sheet] .ww-news li').length > 0")
        if not ok:
            failures.append("news story sheet")
        print(f"  {'ok' if ok else 'FAIL':4} news: story sheet")
        await page.evaluate("WW.sheet.close()")
        # You: a made-up Spotify history read in the browser, matched to the charts (the catalogue comes
        # from the server in Shiny), with the mood chart and the news of its years
        await page.evaluate("document.getElementById('you').scrollIntoView()")
        await page.click('[data-action="you-example"]')
        try:
            await page.wait_for_function("document.querySelector('[data-you-tops] .ww-row') && document.querySelector('.ww-you-prof') && document.querySelector('[data-you-mood] svg') && document.querySelector('[data-you-news] .ww-card')", timeout=90000)
            print("  ok   you: a listening history read, matched and compared")
        except Exception:
            failures.append("you"); print("  FAIL you")
        # a preview opens the player dock (Spotify's player needs the network; the dock must open)
        await page.evaluate("document.querySelector('[data-action=preview]').click()")
        await page.wait_for_timeout(400)
        dock = await page.evaluate("!document.querySelector('[data-player]').hidden")
        if not dock:
            failures.append("preview dock")
        print(f"  {'ok' if dock else 'FAIL':4} preview: the player dock opens")
        await page.evaluate("WW.player.close()")
        # a period switch and a song sheet, through the host's transport
        await page.evaluate("WW.setPeriod('2024')")
        await page.wait_for_timeout(1500)
        await page.evaluate("WW.sheet.open(1)")
        await page.wait_for_timeout(2000)
        sheet = await page.inner_text("[data-sheet]")
        if "Loading" in sheet or "Could not" in sheet:
            failures.append("song sheet")
        print(f"  {'ok' if 'song sheet' not in failures else 'FAIL':4} song sheet")
        await browser.close()
    for e in errors:
        print("  ", e)
    mode = "Shiny" if target.startswith("http") else "HTML"
    if failures or errors:
        print(f"{mode}: FAILED ({', '.join(failures) or 'console errors'})")
        return 1
    print(f"{mode}: all checks passed")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    sys.exit(asyncio.run(run(sys.argv[1])))
