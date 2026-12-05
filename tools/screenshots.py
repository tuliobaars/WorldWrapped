"""Feature screenshots from the built product (taiga LUM-K-01): 1440 x 900 CSS px at 2x DPR,
JPEG quality 90 with 4:4:4 chroma, into docs/features/, with a manifest.json (title, caption,
provenance, source, theme). Ambient light and motion are frozen with ?capture (LUM-V-08).

    python tools/screenshots.py                       # from dist/worldwrapped.html
    python tools/screenshots.py http://127.0.0.1:7002 # from a running Shiny app
    SHOTS=25-stocks,26-preview python tools/screenshots.py   # only some shots

Needs Python 3 with playwright and pillow. Set CHROME=/path/to/chrome to pick a browser binary.
"""
import asyncio
import io
import json
import os
import pathlib
import sys

from PIL import Image
from playwright.async_api import async_playwright

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "docs" / "features"

# (file, title, caption, theme, setup JS, scroll target JS)
SHOTS = [
    ("01-hero", "Hero", "The headline promise, count-up stats and the period chips.", "dark", "", "window.scrollTo(0, 0)"),
    ("02-wrapped", "Wrapped deck", "Seventeen story cards, built in R from the data; autoplay with progress bars.", "dark",
     "WW.story.setPaused(true); WW.story.go(1, true, true)", "document.getElementById('wrapped').scrollIntoView()"),
    ("03-glance", "At a glance", "Big-number tiles with mini charts (lumenJourney's glance).", "dark", "",
     "window.scrollTo(0, document.getElementById('overview').offsetTop + 420)"),
    ("04-journey", "The journey", "One dot per country, re-sorted at each scroll step.", "dark", "",
     "(function(){var s=document.querySelectorAll('.ww-step')[1];var r=s.getBoundingClientRect();window.scrollTo(0, scrollY + r.top + r.height/2 - innerHeight/2);})()"),
    ("05-trends", "Trends", "The world's mood day by day, with the happiest and gloomiest days marked.", "dark", "",
     "window.scrollTo(0, document.getElementById('trends').offsetTop + 420)"),
    ("11-events", "Events lab", "A curated event tested: the verdict, adjusted for eight measures.", "dark",
     "WWEvents.select('super-bowl-2024')", "window.scrollTo(0, document.getElementById('events').offsetTop + 380)"),
    ("12-events-detail", "Events lab: the evidence", "The fingerprint and the days around the event.", "dark",
     "WWEvents.select('super-bowl-2024')", "window.scrollTo(0, document.getElementById('events').offsetTop + 1100)"),
    ("13-events-news", "Events lab: in the news", "An event found in a spike of Guardian coverage, with its headlines.", "dark",
     "WW.api.setSeg('evsource','news'); WW.app.segHandlers.evsource('news'); WWEvents.select('news-hurricane-20241001')",
     "window.scrollTo(0, document.getElementById('events').offsetTop + 380)"),
    ("14-events-songs", "Events lab: the songs", "One dot per country, and the songs that rose: here, a Kanye West album explains the spike.", "dark",
     "WWEvents.select('super-bowl-2024')", "window.scrollTo(0, document.getElementById('events').offsetTop + 1750)"),
    ("15-explore-checks", "Explore: the checks", "Every upload is checked for security, format and consistency first.", "dark",
     "document.querySelector('[data-example=daylight]').click()", "window.scrollTo(0, document.getElementById('explore').offsetTop + 380)"),
    ("16-explore-markets", "Explore: across countries", "Your data against the charts, one dot per country (here: day length).", "dark",
     "document.querySelector('[data-example=daylight]').click()",
     "(function(){var r=document.querySelector('[data-ex-result]'); if (r && r.firstChild) window.scrollTo(0, r.getBoundingClientRect().top + scrollY - 70); else window.scrollTo(0, document.getElementById('explore').offsetTop + 1300);})()"),
    ("17-explore-refused", "Explore: refused", "A file carrying a spreadsheet formula is refused before anything is read.", "dark",
     "WWExplore.accept(new TextEncoder().encode('date,v\\n2024-01-01,1\\n2024-01-02,=cmd|\\' /C calc\\'!A0\\n'), 'evil.csv')",
     "window.scrollTo(0, document.getElementById('explore').offsetTop + 380)"),
    ("18-news-desk", "News desk", "Every story the desk read, week by week, with how many outlets and sources are in the build.", "dark", "",
     "window.scrollTo(0, document.getElementById('news').offsetTop + 560)"),
    ("19-news-stories", "News desk: the stories", "Story cards: who told it (here, the framing), how loud it was, where, blind spots, and what the charts did.", "dark", "",
     "window.scrollTo(0, document.querySelector('[data-nd-grid]').getBoundingClientRect().top + scrollY - 150)"),
    ("20-news-story", "News desk: one story", "A story opened: coverage day by day, who told it, where, blind spots, the charts' reaction, the headlines.", "dark",
     "WWNews.open('news-earthquake-20250328')", "window.scrollTo(0, document.getElementById('news').offsetTop + 900)"),
    ("21-news-sources", "News desk: the sources", "The registry: 19 sources with their country, ownership and connector. Lean is not rated.", "dark",
     "document.querySelector('.ww-nd-btns [data-action=news-sources]').click()", "window.scrollTo(0, document.getElementById('news').offsetTop + 900)"),
    ("22-explore-json", "Explore: a Spotify history (JSON)", "A Spotify extended streaming history, recognised and flattened; personal fields left out.", "dark",
     "document.querySelector('[data-example=spotify]').click()", "window.scrollTo(0, document.getElementById('explore').offsetTop + 380)"),
    ("23-you", "You", "A Spotify listening history (made up), read in the browser: numbers, top songs with previews, top artists.", "dark",
     "document.querySelector('[data-action=you-example]').click()",
     "window.scrollTo(0, document.querySelector('.ww-you-hero') ? document.querySelector('.ww-you-hero').getBoundingClientRect().top + scrollY - 80 : document.getElementById('you').offsetTop + 900)"),
    ("24-you-charts", "You and the charts", "Your sound against your country's charts and the world's, taste twins, early finds.", "dark",
     "document.querySelector('[data-action=you-example]').click()",
     "window.scrollTo(0, document.querySelector('.ww-you-charts') ? document.querySelector('.ww-you-charts').getBoundingClientRect().top + scrollY - 70 : document.getElementById('you').offsetTop + 2600)"),
    ("25-stocks", "Stock markets", "Market crashes tested as events; the index experiments wait for index data.", "dark", "",
     "document.getElementById('stocks').scrollIntoView(); window.scrollBy(0, 330)"),
    ("26-preview", "A preview", "The anthem's record plays a 30-second preview through Spotify's player, in the dock (offline here, so the player cannot load).", "dark",
     "WW.story.setPaused(true); WW.story.go(1, true, true); document.querySelector('.st-vinyl-play').click()",
     "document.getElementById('wrapped').scrollIntoView()"),
    ("06-markets", "Countries", "Comparing one country with the world: the verdict and the key numbers.", "dark", "",
     "window.scrollTo(0, document.getElementById('markets').offsetTop + 480)"),
    ("07-sound", "The sound", "The hit formula: pick both axes; bubble size is reach.", "dark", "",
     "window.scrollTo(0, document.getElementById('sound').offsetTop + 300)"),
    ("08-song", "A song's journey", "The song sheet: where one song charted, market by market.", "dark",
     "WW.sheet.open(1)", "window.scrollTo(0, document.getElementById('overview').offsetTop + 420)"),
    ("09-paper-glance", "Paper theme", "The editorial light theme (lumenJourney paper).", "paper", "",
     "window.scrollTo(0, document.getElementById('overview').offsetTop + 420)"),
    ("10-paper-markets", "Paper theme: countries", "Japan against South Korea, in the paper theme.", "paper",
     "WW.markets.set('JP', 'KR')", "window.scrollTo(0, document.getElementById('markets').offsetTop + 480)"),
]


async def main(target):
    url = target if target.startswith("http") else pathlib.Path(target).resolve().as_uri()
    url += ("&" if "?" in url else "?") + "capture"
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = []
    async with async_playwright() as p:
        opts = {"executable_path": os.environ["CHROME"]} if os.environ.get("CHROME") else {}
        browser = await p.chromium.launch(**opts)
        only = [x for x in os.environ.get("SHOTS", "").split(",") if x]   # SHOTS=25-stocks,26-preview: just those
        for name, title, caption, theme, setup, scroll in SHOTS:
            if only and name not in only:
                continue
            ctx = await browser.new_context(viewport={"width": 1440, "height": 900}, device_scale_factor=2)
            await ctx.add_init_script(f"try {{ localStorage.setItem('ww-theme', '{theme}'); }} catch (e) {{}}")
            page = await ctx.new_page()
            await page.goto(url)
            await page.wait_for_function("document.getElementById('ww') && document.getElementById('ww').dataset.ready === '1'")
            await page.evaluate(scroll)
            await page.wait_for_timeout(1500)
            if setup:
                await page.evaluate(setup)
                await page.wait_for_timeout(6000 if "you-example" in setup else 3500 if "example" in setup or "accept" in setup else 1200)
                if "sheet" not in setup and "WWNews.open" not in setup and "news-sources" not in setup and "vinyl" not in setup:
                    await page.evaluate(scroll)
            await page.wait_for_timeout(1500)
            png = await page.screenshot()
            Image.open(io.BytesIO(png)).convert("RGB").save(OUT / f"{name}.jpg", "JPEG", quality=90, subsampling=0)
            manifest.append({"file": f"{name}.jpg", "title": title, "caption": caption, "provenance": "live",
                             "source": "shiny" if target.startswith("http") else "html", "theme": theme})
            print("wrote", name)
            await ctx.close()
        await browser.close()
    if os.environ.get("SHOTS") and (OUT / "manifest.json").exists():      # keep the other shots' entries
        old = [m for m in json.loads((OUT / "manifest.json").read_text()) if m["file"] not in {x["file"] for x in manifest}]
        order = [n + ".jpg" for n, *_ in SHOTS]
        manifest = sorted(old + manifest, key=lambda m: order.index(m["file"]) if m["file"] in order else 999)
    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")


if __name__ == "__main__":
    asyncio.run(main(sys.argv[1] if len(sys.argv) > 1 else str(ROOT / "dist" / "worldwrapped.html")))
