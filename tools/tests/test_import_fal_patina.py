#!/usr/bin/env python3
"""Exercise PATINA's HTTP queue and Loft pack import without a fal account."""
import base64
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Thread
import unittest
from urllib.parse import urlsplit

import numpy as np
from PIL import Image


ROOT = Path(__file__).resolve().parents[2]
LOFT = ROOT.parent / "loft-v1-rc/target/lab/loft"
KEY = "offline-fal-key:fixture-secret"
CHANNELS = ("basecolor", "normal", "roughness", "metalness", "height")
FILENAMES = ("basecolor.png", "normal_gl.png", "roughness.png", "metallic.png", "height.png")
REQUEST = "/fal-ai/patina/requests/mock-job"


def png_maps():
    y, x = np.mgrid[:64, :64] * (2 * np.pi / 64)
    relief = np.sin(x) * np.cos(y)
    pixels = {
        "basecolor": np.stack((130 + 36 * relief, 105 + 30 * relief, 82 + 24 * relief), axis=-1),
        "normal": np.stack((128 + 42 * np.cos(x) * np.cos(y),
                            128 - 42 * np.sin(x) * np.sin(y), np.full_like(x, 244)), axis=-1),
        "roughness": 135 + 47 * relief,
        "metalness": 74 + 50 * np.cos(x),
        "height": 128 + 90 * relief,
    }
    output = {}
    for channel, samples in pixels.items():
        png = BytesIO()
        Image.fromarray(np.rint(samples).astype(np.uint8)).save(png, format="PNG")
        output[channel] = png.getvalue()
    return output


class QueueHandler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def reply(self, body, status=200):
        if isinstance(body, bytes):
            kind = "image/png"
        else:
            body = json.dumps(body).encode()
            kind = "application/json"
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def authorize(self):
        if self.headers.get("Authorization") == f"Key {KEY}":
            return True
        self.reply({"error": "unauthorized"}, 401)
        return False

    def do_POST(self):
        self.server.calls.append(("POST", self.path))
        if not self.authorize():
            return
        self.server.payload = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        job = {
            "status": "IN_QUEUE",
            "request_id": self.server.request_id,
            "status_url": self.server.base + REQUEST + "/status",
            "response_url": self.server.base + REQUEST,
        }
        job.update(self.server.job_fields)
        self.reply(job)

    def do_GET(self):
        path = urlsplit(self.path).path
        self.server.calls.append(("GET", path))
        if path.startswith("/maps/"):
            if self.headers.get("Authorization") is not None:
                self.reply({"error": "unexpected authorization on asset request"}, 400)
                return
            channel = Path(path).stem
            self.reply(self.server.maps[channel])
        elif self.authorize():
            if path == REQUEST + "/status":
                self.reply(self.server.statuses.pop(0))
            elif path == REQUEST:
                self.reply(self.server.result)
            else:
                self.reply({"error": "unexpected request path"}, 404)


class PatinaImportTests(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.folder = Path(temporary.name).resolve()
        self.out = self.folder / "out"

        server = ThreadingHTTPServer(("127.0.0.1", 0), QueueHandler)
        self.server = server
        self.addCleanup(server.server_close)
        server.base = f"http://127.0.0.1:{server.server_port}"
        server.calls = []
        server.job_fields = {}
        server.request_id = "mock-job"
        server.statuses = [{"status": "IN_PROGRESS"}, {"status": "COMPLETED"}]
        server.maps = png_maps()
        self.urls = {channel: f"{server.base}/maps/{channel}.png" for channel in CHANNELS}
        server.result = {
            "seed": 423,
            "images": [{"url": server.base + "/preview.png"}] + [
                {"map_type": channel, "url": self.urls[channel]} for channel in reversed(CHANNELS)
            ],
        }
        thread = Thread(target=server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(server.shutdown)

    def run_import(self, *args, key=KEY, loft=None):
        env = os.environ.copy()
        env["NO_PROXY"] = "127.0.0.1,localhost"
        env.pop("FAL_KEY", None)
        env.pop("LOFT_BIN", None)
        if key is not None:
            env["FAL_KEY"] = key
        if loft is not None:
            env["LOFT_BIN"] = str(loft)
        completed = subprocess.run([
            sys.executable, str(ROOT / "tools/import_fal_patina.py"), "--api-base", self.server.base,
            "--out-dir", str(self.out), "--name", "fixture", "--tile-mm", "180", "--height-mm", "4",
            "--thickness-mm", "2", *args,
        ], cwd=self.folder, env=env, capture_output=True, text=True, timeout=30)
        self.assertTrue(KEY not in completed.stdout + completed.stderr, "credential leaked to output")
        return completed

    def assert_pack(self, run, endpoint, prompt, size=64, normal_sign=-1):
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        self.assertIn("IN_PROGRESS", run.stderr)
        self.assertIn("COMPLETED", run.stderr)
        self.assertEqual(self.server.calls, [
            ("POST", "/" + endpoint),
            ("GET", REQUEST + "/status"),
            ("GET", REQUEST + "/status"),
            ("GET", REQUEST),
            *(("GET", f"/maps/{channel}.png") for channel in CHANNELS),
        ])
        self.assertEqual(self.server.payload["maps"], list(CHANNELS))
        self.assertEqual(self.server.payload["output_format"], "png")

        raw = self.out / "raw/fixture"
        self.assertEqual({file.name for file in raw.iterdir()}, {*FILENAMES, "patina_meta.json"})
        metadata = (raw / "patina_meta.json").read_text()
        self.assertTrue(KEY not in metadata, "credential leaked to metadata")
        self.assertEqual(json.loads(metadata), dict(
            prompt=prompt, endpoint=endpoint, request_id=self.server.request_id.replace(KEY, "[REDACTED]"),
            seed=423, map_urls=self.urls,
        ))
        for channel, filename in zip(CHANNELS, FILENAMES):
            self.assertEqual((raw / filename).read_bytes(), self.server.maps[channel])

        header = struct.unpack("<4I8f", (self.out / "fixture_header.bin").read_bytes())
        levels = size.bit_length()
        self.assertEqual(header[:8], (size, size, levels, 1, 180, 4, 2, 1))
        texels = (self.out / "fixture_texels.bin").read_bytes()
        rows = sum((size >> mip) ** 2 for mip in range(levels)) + levels * 256
        self.assertEqual(len(texels), rows * 16)
        # At x=16, source y=63 (the first stored row), the normal's Y is positive.
        self.assertGreater(normal_sign * (texels[(size // 4) * 16 + 5] - 128), 0)
        graph = json.loads((self.out / "fixture_render.json").read_text())
        self.assertEqual([step["id"] for step in graph["steps"]], ["study", "lighting"])
        for tag, step in zip(("study", "lighting"), graph["steps"]):
            scene = self.out / f"fixture_{tag}.loft"
            self.assertEqual(step["scene"], str(scene))
            self.assertIn(str(rows), scene.read_text())
            tables = step["args"]["tables"]
            self.assertEqual(len(tables["PbrPackTexels"]), rows * 4)
            self.assertEqual(tables["PbrPackHeaderTable"][:4], [{"u32": v} for v in header[:4]])
            checked = subprocess.run([str(LOFT), "check", str(scene)], cwd=ROOT,
                                     capture_output=True, text=True, timeout=15)
            self.assertEqual(checked.returncode, 0, checked.stdout + checked.stderr)

    def test_text_to_pbr(self):
        self.server.request_id = f"mock-job-{KEY}"
        prompt = "Mossy stone with dry crevices"
        run = self.run_import("--prompt", prompt, "--untile", loft=LOFT)
        self.assert_pack(run, "fal-ai/patina/material", prompt, normal_sign=1)
        self.assertEqual(self.server.payload["prompt"], prompt)
        self.assertNotIn("image_url", self.server.payload)

    def test_photo_to_pbr_from_local_png(self):
        self.server.result = {"seed": 423, "maps": {
            ("albedo" if channel == "basecolor" else channel): url for channel, url in self.urls.items()
        }}
        photo = self.folder / "sample.png"
        photo.write_bytes(self.server.maps["basecolor"])
        run = self.run_import("--image", str(photo), "--max-size", "32", "--normal-convention", "dx")
        self.assert_pack(run, "fal-ai/patina", None, size=32)
        prefix, data = self.server.payload["image_url"].split(",", 1)
        self.assertEqual(prefix, "data:image/png;base64")
        self.assertEqual(base64.b64decode(data, validate=True), photo.read_bytes())
        self.assertNotIn("prompt", self.server.payload)

    def test_seamless_variation_from_url(self):
        aliases = {"metalness": "metallic", "height": "displacement"}
        self.server.result = {"seed": 423, **{
            aliases.get(channel, channel): {"url": url} for channel, url in self.urls.items()
        }}
        url = "https://example.test/stone.jpg"
        prompt = "Use smaller grains"
        run = self.run_import("--image", url, "--seamless", "--prompt", prompt)
        self.assert_pack(run, "fal-ai/patina/material", prompt, normal_sign=1)
        self.assertEqual(self.server.payload["image_url"], url)
        self.assertEqual(self.server.payload["prompt"], prompt)

    def test_dry_run_and_missing_key(self):
        url = "https://example.test/stone.jpg"
        dry = self.run_import("--image", url, "--seamless", "--dry-run", key=None)
        self.assertEqual(dry.returncode, 0, dry.stderr)
        endpoint, payload = dry.stdout.split("\n", 1)
        self.assertEqual(endpoint, self.server.base + "/fal-ai/patina/material")
        self.assertEqual(json.loads(payload), {
            "image_url": url, "maps": list(CHANNELS), "output_format": "png",
            "prompt": "Create a seamless variation of the reference material.",
        })
        missing = self.run_import("--prompt", "Salt crust", key=None)
        self.assertNotEqual(missing.returncode, 0)
        self.assertEqual(len(missing.stderr.splitlines()), 2)
        self.assertIn("export FAL_KEY=...", missing.stderr)
        self.assertIn("--dry-run", missing.stderr)
        self.assertEqual(self.server.calls, [])
        self.assertFalse(self.out.exists())

    def test_dry_run_encodes_local_jpeg(self):
        photo = self.folder / "sample.jpg"
        with Image.open(BytesIO(self.server.maps["basecolor"])) as image:
            image.save(photo)
        run = self.run_import("--image", str(photo), "--dry-run", key=None)
        self.assertEqual(run.returncode, 0, run.stderr)
        endpoint, payload = run.stdout.split("\n", 1)
        self.assertEqual(endpoint, self.server.base + "/fal-ai/patina")
        prefix, data = json.loads(payload)["image_url"].split(",", 1)
        self.assertEqual(prefix, "data:image/jpeg;base64")
        self.assertEqual(base64.b64decode(data, validate=True), photo.read_bytes())
        self.assertEqual(self.server.calls, [])

    def test_failed_queue_redacts_details(self):
        for status in ("FAILED", "COMPLETED"):
            with self.subTest(status=status):
                self.server.calls.clear()
                self.server.statuses = [{"status": status, "error": f"reflected {KEY}"}]
                run = self.run_import("--prompt", "Salt crust")
                self.assertNotEqual(run.returncode, 0)
                self.assertIn("queue request failed", run.stderr)
                self.assertEqual(len(self.server.calls), 2)
                self.assertFalse(self.out.exists())

    def test_queue_timeout(self):
        run = self.run_import("--prompt", "Salt crust", "--timeout", "0.2")
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("queue timed out", run.stderr)
        self.assertEqual(self.server.calls, [("POST", "/fal-ai/patina/material")])
        self.assertFalse(self.out.exists())

    def test_queue_rejects_off_origin_status(self):
        self.server.job_fields["status_url"] = f"http://localhost:{self.server.server_port}{REQUEST}/status"
        run = self.run_import("--prompt", "Salt crust")
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("configured queue origin", run.stderr)
        self.assertEqual(self.server.calls, [("POST", "/fal-ai/patina/material")])
        self.assertFalse(self.out.exists())

    def test_rejects_incomplete_map_set(self):
        self.server.result["images"] = self.server.result["images"][:-1]
        run = self.run_import("--prompt", "Salt crust")
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("missing maps: basecolor", run.stderr)
        self.assertFalse(self.out.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
