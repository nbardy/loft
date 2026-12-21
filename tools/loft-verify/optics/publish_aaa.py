"""Check legacy pixels, pack every plate inline, then exercise the offline gallery."""
from base64 import b64encode
from hashlib import sha256
import json
from pathlib import Path

from PIL import Image
from playwright.sync_api import sync_playwright

out = Path.home() / "git/loft/out"
gallery = out / "optics_library_aaa"
proof = Path("out/optics_aaa")
proof.mkdir(exist_ok=True, parents=True)


def rgba(file):
    return sha256(Image.open(file).convert("RGBA").tobytes()).hexdigest()


def controls():
    hashes = {}
    for ref in sorted((out / "optics_library/evidence").glob("*.png")):
        # Main snapshots are upstream references, compare them with this run.
        result = Path("out/optics_library") / ref.name.removeprefix("main-")
        hashes[ref.name] = rgba(result)
        assert hashes[ref.name] == rgba(ref), ref
    assert len(hashes) == 23
    for view in ["bridge-wide", "cockpit-wide-planet"]:
        assert hashes[view+"-a.png"] == rgba(out/"serenity-studies/astra-v4/stills"/f"{view}-v4.png")
    (gallery/"legacy.json").write_text(json.dumps(hashes, indent=2)+"\n")
    return len(hashes)


diagnostics = ["caustic", "reflection", "transmission", "indirect"]
layers = dict(prism=diagnostics+["fixed"], ball=diagnostics, bench=["caustic"],
              tube=diagnostics[1:3], bridge=diagnostics[1:3])
data = json.loads((gallery/"prism.json").read_text())
assert data["closed_flux"] == 0 and data["fixed_sigma"] < 1
assert len(data["rows"]) == 3 and all(r["error"] <= .01 and abs(r["center"]-r["expected"]) <= 1
                                      for r in data["rows"])
data.update(hashes=controls(), images={})
data["timing"] = json.loads((gallery/"timing.json").read_text())
for key, views in layers.items():
    pictures = data["images"][key] = {}
    for mode in ["aaa", "fast", *views]:
        file = gallery/f"{key}-{mode}.webp"
        with Image.open(file) as image:
            image.load()
            assert image.format == "WEBP"
            assert max(channel[1] for channel in image.getextrema()) > 10, file
            if mode == "aaa":
                dims = image.size
            assert image.size == dims, file
        pictures[mode] = dict(w=dims[0], h=dims[1],
                              uri="data:image/webp;base64,"+b64encode(file.read_bytes()).decode())
    assert pictures["aaa"] != pictures["fast"]
template = Path("scenes/optics_aaa/gallery.html").read_text()
assert template.count("/*PACK*/null") == 1
candidate = gallery/"preview.html"
candidate.write_text(template.replace("/*PACK*/null", json.dumps(data, separators=(",",":"))))

with sync_playwright() as pw:
    browser = pw.chromium.launch(channel="chrome", args=["--disable-gpu"])
    page = browser.new_page(offline=True)
    errors = []
    page.on("requestfailed", lambda req: errors.append(req.url[:70]))
    page.on("pageerror", lambda err: errors.append(str(err)))
    page.goto(candidate.as_uri())
    page.set_default_timeout(5000)
    for width,height in [(1440,960),(390,844)]:
        page.set_viewport_size(dict(width=width,height=height))
        assert page.locator("tbody tr").count() == 7
        for i,(key, views) in enumerate(layers.items()):
            page.locator("nav button").nth(i).click()
            assert page.evaluate("document.documentElement.scrollWidth<=innerWidth")
            assert page.locator("#passes button").count() == len(views)
            for mode in [*views,"aaa","fast","split"]:
                button=page.locator(f'button[data-key="{mode}"]')
                button.click()
                page.evaluate("Promise.all(Array.from(document.images,i=>i.decode()))")
                assert button.get_attribute("aria-pressed") == "true"
                assert page.evaluate("document.querySelector('#top').src===image(index,mode==='split'?'aaa':mode)")
            if i == 0:
                page.evaluate("window.scrollTo(0,0)")
                page.screenshot(path=proof/f"review-{width}.png")
            box = page.locator("#plate").bounding_box()
            y = box["y"]+box["height"]/2
            page.mouse.move(box["x"]+.5*box["width"],y)
            page.mouse.down()
            page.mouse.move(box["x"]+.33*box["width"],y,steps=4)
            page.mouse.up()
            assert abs(int(page.locator("#plate").get_attribute("aria-valuenow"))-33)<=1
            page.locator("#loupe").click()
            assert page.locator("#lens").is_visible()
            assert abs(page.locator("#zoomtop").bounding_box()["width"]/box["width"]-2.5)<.01
            page.locator("#loupe").click()
        page.locator("#next").evaluate("e=>e.click()")
        assert page.evaluate("index===0")
    browser.close()
    assert not errors, errors
candidate.replace(gallery/"index.html")
print("5 pairs, 14 diagnostic plates, 23 legacy hashes, desktop + mobile offline, 0 missing assets")
