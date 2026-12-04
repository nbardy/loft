"""Warm Loft capture and the shared Continuum voting-sheet layout."""
from contextlib import contextmanager
import json
import os
from pathlib import Path
import socket
import subprocess
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from PIL import Image, ImageDraw, ImageFont, ImageOps

TOOLS = Path(__file__).resolve().parents[2] / "target/lab/loft-tools"


@contextmanager
def server(scene_file, work):
    if not os.environ.get("LOFT_GPU_HOLDER"):
        raise RuntimeError("The capture server needs an agent-build GPU allocation")
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]

    def post(route, payload):
        req = Request(f"http://127.0.0.1:{port}/{route}", json.dumps(payload).encode(),
                      {"Content-Type": "application/json"})
        try:
            with urlopen(req, timeout=420) as response:
                reply = json.load(response)
        except HTTPError as exc:
            raise RuntimeError(exc.read().decode()) from exc
        if reply.get("error") or reply.get("status") == "fail":
            raise RuntimeError(reply)
        return reply

    with subprocess.Popen([TOOLS, "serve", scene_file, "--size", "512x512",
                           "--port", str(port), "--out-dir", work, "--idle-timeout", "150"],
                          stdout=subprocess.PIPE, text=True) as proc:
        try:
            ready = proc.stdout.readline()
            if not ready or not json.loads(ready)["ready"]:
                raise RuntimeError(f"Studio failed to start: {ready}")
            yield post
        finally:
            if proc.poll() is None:
                try:
                    post("quit", {})
                finally:
                    proc.wait(timeout=20)


def render(post, name, size, live):
    started = time.monotonic()
    request = {"out": name+".png", "size": size, "t": 7.31, "live": live}
    # Metal occasionally returns a stale end tick on a shared adapter.
    # Repeat the identical frame and require a valid native timing record.
    for attempt in range(3):
        try:
            reply = post("render", request)
            break
        except RuntimeError as exc:
            if "unusable required timestamps" not in str(exc) or attempt == 2:
                raise
            print(f"{name}: repeating capture after rejected GPU timestamps", flush=True)
    m = reply["metrics"]
    if any("live param" in w for w in m.get("warnings", [])):
        raise RuntimeError(m["warnings"])
    return dict(size=size, live=live, gpu_ms=m["gpu_ms"], wall_s=time.monotonic()-started,
                pass_ms=m["pass_ms"], warnings=m.get("warnings", {}), timestamp_retries=attempt)


PAPER, INK, SUB, RULE = "#eeede7", "#19201e", "#4d5b57", "#c6c9c0"
FONTS = Path("/System/Library/Fonts/Supplemental")


def font(size, serif=False):
    face = "Georgia.ttf" if serif else "Arial.ttf"
    return ImageFont.truetype(str(FONTS/face) if (FONTS/face).exists() else
                              ("DejaVuSerif.ttf" if serif else "DejaVuSans.ttf"), size)


class Sheet:
    def __init__(self, width, height, title, caption):
        self.im = Image.new("RGB", (width,height), PAPER)
        self.d = ImageDraw.Draw(self.im)
        self.y = 38
        self.d.text((42,self.y), title, font=font(62,True), fill=INK)
        self.d.text((44,122), caption, font=font(25), fill=SUB)
        self.y = 180

    def heading(self, title):
        self.d.line((42,self.y,self.im.width-42,self.y),fill=RULE,width=2)
        self.d.text((42,self.y+17), title,font=font(34,True),fill=INK)
        self.y += 76

    def row(self, images, labels, height):
        margin, gap = 42, 14
        w = (self.im.width-2*margin-gap*(len(images)-1))//len(images)
        for i, (im,label) in enumerate(zip(images,labels,strict=True)):
            x = margin+i*(w+gap)
            cell = ImageOps.fit(im,(w,height),method=Image.Resampling.LANCZOS)
            self.im.paste(cell,(x,self.y))
            self.d.text((x+1,self.y+height+9),label,font=font(25),fill=SUB)
        self.y += height+60

    def save(self, path):
        self.im.crop((0,0,self.im.width,self.y+10)).save(path,"WEBP",quality=95,method=6)


def face_crop(portrait):
    return portrait.crop(tuple(round(v * portrait.width) for v in (.292, .176, .692, .576)))
