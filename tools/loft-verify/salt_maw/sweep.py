"""Expand named rows and columns to Loft sheets. All pixels come from loft-tools serve."""
import argparse
from contextlib import closing, contextmanager
import http.client
import json
from pathlib import Path
import socket
import subprocess

SCENE = "scenes/salt_maw/story.loft"


def axis(data):
    names, *rows = data
    return [(label, dict(zip(names, values, strict=True))) for label, *values in rows]


def plates(plan, selected):
    for name in selected or plan["sheets"]:
        spec = plan["sheets"][name]
        rows, cols = [axis(plan["axes"][spec[k]]) for k in ("rows", "cols")]
        both = rows[0][1].keys() & cols[0][1].keys()
        if both:
            raise ValueError(f"{name} varies {both} on both axes")
        live = plan["live"] | spec.get("live", {})
        views = []
        for i, (a, row) in enumerate(rows):
            for j, (b, col) in enumerate(cols):
                cell = row | col
                at = cell.pop("t", spec["t"])
                code = f"{chr(65+i)}{j+1}"
                views.append({"label": f"{code} · {a} / {b}", "t": at, "live": cell})
        # Session.load caches uniforms by scene and size. Pin *all* settings
        # in this collection, including those absent on the current sheet.
        missing = (views[0]["live"].keys() | live.keys()) - plan["live"].keys()
        if missing:
            raise ValueError(f"{name} needs reset values for {missing}")
        yield name, dict(size=spec["size"], out=name+".webp", cols=len(cols),
                         live=live, sheet=views)


def post(port, route, body):
    with closing(http.client.HTTPConnection("127.0.0.1", port, timeout=290)) as conn:
        conn.request("POST", route, json.dumps(body), {"Content-Type": "application/json"})
        reply = conn.getresponse()
        result = json.load(reply)
        if reply.status != 200:
            raise RuntimeError(result)
        return result


@contextmanager
def warm(folder, scene, size):
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        port = s.getsockname()[1]
    # The idle clock starts at request arrival. A single busy sheet can
    # run longer than a minute on a shared GPU. Shut down explicitly below.
    command = ["loft-tools", "serve", scene, "--port", str(port), "--out-dir", str(folder),
               "--size", size, "--idle-timeout", "295"]
    with subprocess.Popen(command, stdout=subprocess.PIPE, text=True) as server:
        ready = json.loads(server.stdout.readline())
        if not ready.get("ready") or ready["port"] != port:
            raise RuntimeError(ready)
        print(ready, flush=True)
        try:
            yield port
        finally:
            if server.poll() is None:
                try:
                    post(port, "/quit", {})
                except ConnectionRefusedError:
                    if server.wait(timeout=3):
                        raise
        if server.wait() != 0:
            raise RuntimeError("Loft server failed")


def serve(folder, jobs):
    with warm(folder, SCENE, jobs[0][1]["size"]) as port:
        for name, args in jobs:
            result = post(port, "/render", args)
            (folder/(name+".report.json")).write_text(json.dumps(result, indent=2)+"\n")
            metrics = result["metrics"]
            if result["status"] != "ok" or metrics["warnings"]:
                raise RuntimeError((name, result.get("message"), metrics["warnings"]))
            if len(metrics["views"]) != len(args["sheet"]):
                raise RuntimeError(f"{name} missing views")
            print(f'{name}   {len(metrics["views"])} views   {metrics["size"]}', flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("plan", type=Path)
    parser.add_argument("names", nargs="*")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--plan-only", action="store_true")
    opts = parser.parse_args()
    plan = json.loads(opts.plan.read_text())
    jobs = list(plates(plan, opts.names))
    folder = opts.out or Path(plan["out_dir"])
    folder.mkdir(exist_ok=True, parents=True)
    for name, args in jobs:
        graph = dict(scene=SCENE, out_dir=plan["out_dir"], steps=[
            dict(tool="render", id=name, gate=True, args=args)])
        (folder/(name+".json")).write_text(json.dumps(graph, indent=2)+"\n")
    if not opts.plan_only:
        serve(folder, jobs)
