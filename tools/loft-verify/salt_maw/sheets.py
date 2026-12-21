"""Build a local and a portable sheet reader from completed Loft render requests."""
import argparse
import base64
from html import escape
import json
import csv
from pathlib import Path

from sweep import SCENE, axis, plates

here = Path(__file__).parent


def data(kind, payload):
    return f'data:{kind};base64,' + base64.b64encode(payload).decode()


def cell(name, i, j):
    return f"{name}-{chr(65+i)}{j+1}"


def offset(i, n):
    return f"{100*i/max(1,n-1):.8f}%"


def picture(rows, cols, i, j, *, link="", title="", chosen=False):
    tag = "a" if link else "div"
    dest = f' href="#{link}"' if link else ' role="img"'
    badge = f"<span>{chr(65+i)}{j+1}</span>" if link else ""
    css = f"--x:{offset(j,cols)};--y:{offset(i,rows)}"
    return (f'<{tag}{dest} class="photo{" pick" if chosen else ""}" style="{css}" '
            f'title="{escape(title)}" aria-label="{escape(title)}">{badge}</{tag}>')


def deck(name, i, j, rows, cols):
    letters = [(k, j, chr(65+k), a[0]) for k, a in enumerate(rows)]
    numbers = [(i, k, str(k+1), a[0]) for k, a in enumerate(cols)]
    for axis_name, options in [("Row", letters), ("Column", numbers)]:
        yield f'<div class="chips" role="group" aria-label="{axis_name}">'
        for y, x, mark, label in options:
            on = " aria-current=true" if (y,x) == (i,j) else ""
            yield f'<a href="#{cell(name,y,x)}" title="{escape(label)}"{on}>{mark}</a>'
        yield "</div>"


def settings(record):
    return "<dl>" + "".join(f"<dt>{escape(k)}</dt><dd>{v}</dd>" for k, v in record.items()) + "</dl>"


def reader(name, spec, args, rows, cols, i, j):
    key = cell(name, i, j)
    view = args["sheet"][i*len(cols)+j]
    live = args["live"] | view["live"]
    frame = {"out": key+".webp", "size": args["size"], "t": view["t"], "live": live}
    graph = {"scene": SCENE, "out_dir":"out/sandworm_atlas/replay",
             "steps":[{"id":key, "tool":"render", "gate":True, "args":frame}]}
    href = data("application/json", json.dumps(graph, separators=(",", ":")).encode())
    yield f'<article id="{key}"><div class="focus"><div class="compare">'
    yield picture(len(rows), len(cols), i, j, title=view["label"])
    yield (f'<div class="meta"><label><input type="checkbox">Show A1 for comparison</label>'
           f'<span>{args["size"]} · {view["t"]} s</span></div></div>')
    yield (f'<aside><div class="line"><div class="tag">{key}</div>'
           f'<a class="btn" href="#{name}">Back to sheet ×</a></div>'
           f'<h3>{escape(rows[i][0])} <i>×</i> {escape(cols[j][0])}</h3>'
           f'<p>{escape(spec["title"])}</p>')
    yield from deck(name, i, j, rows, cols)
    yield (f'<div class="links"><a class="btn cta" download="{key}.json" href="{href}">Save Loft preset ↓</a>'
           f'<a class="btn" href="#{cell(name,0,j)}">Row A</a><a class="btn" href="#{cell(name,i,0)}">Column 1</a></div>')
    yield "<details open><summary>Settings for this pair</summary>" + settings(view["live"]) + "</details>"
    yield '</aside></div></article>'


def cast(edition, folder, portable):
    source = edition["cast"]
    catalog = folder / source["group"]
    table = catalog / source["measure"]
    plan = json.loads((catalog/(source["group"]+".json")).read_text())
    names = [k[0] for k in axis(plan["axes"]["body"])]
    with table.open() as f:
        travel = {row["view"]:row for row in csv.DictReader(f)}
    menu, rules, choices = [], [], []
    for index, (sheet, j, caption) in enumerate(source["views"]):
        code = f"view-{index}"
        menu.append(f'<label><input type="radio" name="cast" value="{code}"{" checked" if index==source["start"] else ""}>{escape(caption)}</label>')
        rules.append(f'.comparison:has([value={code}]:checked) .{code}{{display:grid}}')
        choices.append(f'<div class="clips roll sheet-{sheet} {code}">')
        cols = len(axis(plan["axes"][plan["sheets"][sheet]["cols"]]))
        for i, name in enumerate(names):
            key = cell(sheet,i,j-1)
            code_id = cell("bite",i,3).split("-")[1]
            read = travel[code_id]
            lead = float(read["lead_m"])
            hand = "L" if lead < 0 else "R"
            sub = f'{hand} · {abs(lead):g} m / turn'
            if sheet == "bite":
                datum = travel[key.split("-")[1]]
                sub = f'{float(datum["turns"]):+.2f} turns · {float(datum["advance_m"]):.1f} m'
            elif sheet == "profile" and j == 1:
                sub = "Ridge off"
            pic = picture(len(names),cols,i,j-1,title=f"{name} · {caption}")
            choices.append(f'<a href="#{key}">{pic}<small>{i+1:02}</small> <b>{escape(name)}</b><span class="tag">{sub}</span></a>')
        choices.append("</div>")
    yield '<style>' + ''.join(rules) + '</style>'
    yield '<div class="comparison"><div class="switch modes"><span class="tag">Compare all twelve</span>' + ''.join(menu) + '</div>'
    yield from choices
    if "movie" in source:
        film = folder / source["movie"]
        url = data("video/mp4",film.read_bytes()) if portable else source["movie"]
        yield (f'<figure class="player" id="motion"><video controls loop playsinline preload="metadata" muted src="{url}"></video>'
               f'<figcaption>{escape(source["caption"])}</figcaption></figure>')
    yield '<h3>How far does one turn take it?</h3>'
    yield ('<p>Lead is the ideal travel of a screw in one turn. The sand yields, so the actual distance is shorter. '
           'The table reads the solved shaft and cutting depth at 10 seconds. A negative turn runs the opposite way. '
           'The 18 rpm setting is a ceiling. All twelve have the same power budget. '
           'The grip and wear curves are estimates for this creature.</p>')
    yield '<div class="scroll"><table><thead><tr><th>Body</th><th>Starts</th><th>Pitch</th><th>Lead</th><th>Turns</th><th>Travel</th><th>Slip</th><th>Excavated</th></tr></thead><tbody>'
    for i, name in enumerate(names):
        key = cell("bite",i,3)
        p = travel[key.split("-")[1]]
        yield (f'<tr><td><a href="#{key}">{i+1:02} &nbsp; {escape(name)}</a></td>'
               f'<td>{abs(int(p["starts"]))} {"L" if float(p["lead_m"])<0 else "R"}</td>'
               f'<td>{float(p["pitch_m"]):.2f} m</td><td>{abs(float(p["lead_m"])):.2f} m</td>'
               f'<td>{float(p["turns"]):+.3f}</td><td>{float(p["advance_m"]):.2f} m</td>'
               f'<td>{1-float(p["grip"]):.1%}</td><td>{float(p["swept_m3"]):,.0f} m³</td></tr>')
    href = data("text/csv",table.read_bytes()) if portable else table.relative_to(folder).as_posix()
    yield f'</tbody></table></div><div class="meta"><a href="{href}" download="turns.csv">Save all 96 readings ↓</a></div></div>'


def gallery(folder, edition, portable):
    covers, pages, nav, css = [], [], [], []
    total = 0
    for group, notes in edition["groups"].items():
        catalog = folder/group
        plan = json.loads((catalog/f"{group}.json").read_text())
        for name, args in plates(plan, list(notes)):
            spec = plan["sheets"][name]
            code, blurb, note = notes[name]
            r, c = ord(code[0])-65, int(code[1:])-1
            key = cell(name,r,c)
            rows, cols = [axis(plan["axes"][spec[k]]) for k in ("rows","cols")]
            a, b = len(rows), len(cols)
            w, h = map(int, args["size"].split("x"))
            report = json.loads((catalog/(name+".report.json")).read_text())
            source = catalog/(name+".json")
            if (json.loads(source.read_text())["steps"][0]["args"] != args
                    or report["status"] != "ok" or report["metrics"]["warnings"]
                    or report["metrics"]["size"] != [w*b,h*a]
                    or [v["label"] for v in report["metrics"]["views"]] != [v["label"] for v in args["sheet"]]):
                raise ValueError(f"{name} does not match the completed run")
            image = catalog/args["out"]
            url = data("image/webp", image.read_bytes()) if portable else image.relative_to(folder).as_posix()
            graph = data("application/json", source.read_bytes()) if portable else source.relative_to(folder).as_posix()
            cls = "sheet-"+name
            css.append(f'.{cls}{{--sheet:url("{url}");--shape:{w}/{h};--sx:{b*100}%;--sy:{a*100}%;'
                       f'--cols:{b};--cw:{w}px;--limit:{77*w/h:.3f}svh}}')
            n = len(nav)+1
            nav.append(f'<a href="#{name}">{n:02} &nbsp;{name.title()}</a>')
            if name in edition["cover"]:
                pic = picture(a,b,r,c,title=blurb)
                covers.append(f'<a class="{cls}" href="#{key}">{pic}<small>{key}</small><p>{escape(blurb)}</p></a>')
            total += a*b
            title = escape(spec["title"])
            head = f'<div class="head corner">{a*b} views</div>'
            head += "".join(f'<div class="head"><b>{j+1}</b>{escape(bname)}</div>' for j,(bname,_) in enumerate(cols))
            modes = "".join(f'<label><input type="radio" name="{name}" value="{val}"{" checked" if val=="fit" else ""}>{label}</label>'
                            for val, label in [("fit","Fit"),("big","2×"),("pixels","Pixels")])
            direct = "" if portable else f'<a href="{url}">Open full image</a>'
            pages.append(f"""<section id="{name}" class="{cls}">
            <header><small>Sheet {n:02} · {name}</small><a class="hup" href="#index">All sheets ↑</a></header>
            <div class="line"><h2>{title}</h2><p>{escape(note)} <a href="#{key}">See {code}</a></p></div>
            <div class="meta"><div class="modes">{modes}</div><div class="links">{direct}
            <a href="{graph}" download="{name}.json">Save entire sheet ↓</a></div></div>
            <div class="scroll"><div class="grid">{head}""")
            for i,(aname,_) in enumerate(rows):
                pages.append(f'<div class="row"><b>{chr(65+i)}</b>{escape(aname)}</div>')
                for j in range(b):
                    label = args["sheet"][i*b+j]["label"]
                    pages.append(picture(a,b,i,j,link=cell(name,i,j),title=label,chosen=(i,j)==(r,c)))
            pages.append("</div></div><details><summary>Shared settings and reset values</summary>")
            pages.append(settings(args["live"])+"</details>")
            for i in range(a):
                for j in range(b):
                    pages.extend(reader(name,spec,args,rows,cols,i,j))
            pages.append("</section>")
    other = "" if portable else '<a href="gallery.html">The archive ↗</a>'
    css.append((here/"sheets.css").read_text())
    yield f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Salt Maw · {escape(edition.get("subtitle",edition["title"]))}</title><style>{''.join(css)}</style></head>
    <body id="index"><header><div class="tag">Salt Maw &nbsp; / &nbsp; Loft &nbsp; · &nbsp; {total} renders</div>
    <div class="links">{other}<a href="#guide">How to replay</a></div></header>
    <div class="line"><h1>{escape(edition["title"])}</h1>
    <p>{escape(edition["intro"])} Open any frame to change the row or column, compare it with the first view, or save its Loft settings.</p></div>
    <div class="clips">{''.join(covers)}</div><nav class="browse">{''.join(nav)}{'' if portable else '<a href="screw.html">Twelve bodies ↗</a>' if "cast" not in edition else '<a href="sheets.html">Earlier studies ↗</a>'}</nav>
    <details id="guide"><summary>Reading the sheets and replaying a frame</summary>
    <p>Each letter names a row and each number a column. The marked cells are the current selections. Switch to Pixels to see the original render size and scroll in either direction. Inside a frame, the two rows of buttons move between the rendered combinations. The A1 checkbox changes the picture only. The preset always belongs to the selected cell.</p>
    <p>Save the preset into your Loft checkout. Edit its <code>live</code> settings or the frame size in <code>args</code>. From that checkout run <code>tools/gpu_lock.sh target/lab/loft-tools run FILE.json</code> with the saved filename. A single frame goes to <code>out/sandworm_atlas/replay/</code>. A full sheet uses its original folder.</p>
    <p>All views use <code>{SCENE}</code>. The page works offline. Rendering a new setting requires the Loft source and runner.</p></details>"""
    if "cast" in edition:
        yield from cast(edition, folder, portable)
    yield from pages
    yield '<footer><a href="#index">Back to the selections ↑</a></footer></body></html>'


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("edition", type=Path)
    options = parser.parse_args()
    edition = json.loads(options.edition.read_text())
    for portable, file in enumerate(edition["files"]):
        body = "\n".join(gallery(options.folder, edition, portable))
        dest = options.folder / file
        dest.write_text(body)
        print(file, len(body), "characters", body.count("<article "), "views")
