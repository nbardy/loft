"""Exercise the portable file in a clean local Chromium context. No server required."""

from pathlib import Path

from playwright.sync_api import sync_playwright

page_file = Path.home() / "git/loft/out/optics_library/index.html"
with sync_playwright() as pw:
    browser = pw.chromium.launch(channel="chrome", args=["--disable-gpu"])
    page = browser.new_page(offline=True)
    errors = []
    page.on("requestfailed", lambda r: errors.append(r.url[:70]))
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.goto(page_file.as_uri())
    for w, h in [(1440, 1000), (390, 844)]:
        page.set_viewport_size({"width": w, "height": h})
        assert page.locator("nav button").count() == 7
        for k in range(7):
            page.locator("nav button").nth(k).click()
            page.evaluate("Promise.all([...document.images].map(i=>i.decode()))")
            assert page.evaluate("document.documentElement.scrollWidth<=innerWidth")
            for key in ("a", "b", "delta", "split"):
                page.locator("#" + key).click()
                if key == "delta":
                    page.evaluate("document.querySelector('#back').decode()")
                    if w == 1440:
                        page.locator("#stage").screenshot(path=f"out/optics_library/diff-{k}.png")
                assert page.locator("#" + key).get_attribute("aria-pressed") == "true"
            rect = page.locator("#stage").bounding_box()
            page.mouse.click(rect["x"] + 0.35 * rect["width"], rect["y"] + rect["height"] / 2)
            assert abs(int(page.locator("#stage").get_attribute("aria-valuenow")) - 35) <= 1
            page.locator("#loupe").click()
            assert page.locator("#lens").is_visible()
            assert abs(page.locator("#zoomB").bounding_box()["width"] / rect["width"] - 2.5) < 0.01
            page.locator("#loupe").click()
        assert page.locator("#fields span:visible").count() == 6
        assert page.locator("tbody tr").count() == 17
        page.locator("#stage").screenshot(path=f"out/optics_library/oracle-{w}.png")
        page.locator("#measure").screenshot(path=f"out/optics_library/scores-{w}.png")
        page.locator("nav button").first.click()
        page.evaluate("window.scrollTo(0,0)")
        page.screenshot(path=f"out/optics_library/page-{w}.png")
    browser.close()
    assert not errors, errors
    print("7 pairs, 14 images and 7 difference maps decoded offline at desktop and mobile widths, zero missing assets")
