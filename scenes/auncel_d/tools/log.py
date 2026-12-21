"""Edit the worker-D log: `now FILE`, `theory FILE`, `entry FILE`, `close FILE` (each FILE holds an HTML fragment)."""
import sys, re, pathlib
LOG = pathlib.Path.home() / "git/loft/out/auncel/d/index.html"
mode, frag = sys.argv[1], pathlib.Path(sys.argv[2]).read_text()
html = LOG.read_text()
if mode == "now":
    html = re.sub(r'<div class="now" id="now">.*?</div>', '<div class="now" id="now">' + frag.strip() + '</div>', html, count=1, flags=re.S)
elif mode == "theory":
    html = html.replace('<h2 id="attempts">', frag + '\n<h2 id="attempts">', 1)
elif mode in ("entry", "close"):
    html = html.replace('</main>', frag + '\n</main>', 1)
else:
    sys.exit("mode?")
LOG.write_text(html)
print("ok", mode, len(html))
