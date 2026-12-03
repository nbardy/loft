"""Offline contract tests for the two public material catalog APIs."""
from contextlib import redirect_stderr, redirect_stdout
from io import BytesIO, StringIO
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import fetch_cc0_packs as fetch


PACKAGE = "59b408ce-b2de-4dea-a52f-da3dd3e41912"
PACKAGE_2K = "6bf680ca-5b50-47c5-922d-b3de8f14de31"
MATERIAL = {"title": "Stainless Steel Brushed", "author": "AMD", "license": "MIT Public Domain",
            "packages": [PACKAGE_2K, PACKAGE]}


def mock_http(urls):
    return patch.object(fetch, "request", side_effect=lambda url: BytesIO(json.dumps(urls[url]).encode()))


def poly_map(channel, extension="png"):
    return {"url": f"https://dl.polyhaven.org/{channel}.{extension}", "md5": "checksum"}


class PolyHavenTests(unittest.TestCase):
    def test_selects_gl_preferred_png_and_packed_metal(self):
        files = {
            "Diffuse": {"1k": {"jpg": poly_map("diff", "jpg"), "png": poly_map("diff")}},
            "nor_gl": {"1k": {"jpg": poly_map("gl", "jpg")}},
            "nor_dx": {"1k": {"png": poly_map("dx")}},
            "AO": {"1k": {"png": poly_map("ao")}},
            "Rough": {"1k": {"png": poly_map("rough")}},
            "Displacement": {"1k": {"png": poly_map("height")}},
            "arm": {"1k": {"png": poly_map("arm")}},
        }
        url = fetch.POLY + "/files/rock_pitted_mossy"
        with mock_http({url: files}):
            chosen = fetch.poly_maps(fetch.read_json(url), "1k")
        self.assertEqual(set(chosen), {"diffuse", "nor_gl", "ao", "rough", "displacement", "arm"})
        self.assertEqual(chosen["diffuse"], ("png", poly_map("diff")))
        self.assertEqual(chosen["nor_gl"], ("jpg", poly_map("gl", "jpg")))
        files["Metal"] = {"1k": {"png": poly_map("metal")}}
        self.assertNotIn("arm", fetch.poly_maps(files, "1k"))
        with self.assertRaisesRegex(ValueError, "Poly Haven 2k is missing"):
            fetch.poly_maps(files, "2k")

    def test_search_covers_polyhaven_metadata(self):
        url = fetch.POLY + "/assets?t=textures"
        catalog = {"rock": {"name": "Pitted Rock", "tags": ["mossy", "stone"]},
                   "cloth": {"name": "Linen", "tags": ["fabric"]}}
        with mock_http({url: catalog}), redirect_stdout(StringIO()) as output:
            self.assertEqual(fetch.main(["--source", "polyhaven", "--search", "mossy rock"]), 0)
        self.assertEqual(output.getvalue(), "rock\tPitted Rock\tCC0-1.0\n")


class GpuOpenTests(unittest.TestCase):
    def test_exact_query_prefers_verified_requested_resolution(self):
        url = fetch.GPU + "materials/?limit=500&search=Stainless+Steel+Brushed"
        match = {**MATERIAL, "title": "Old Stainless Steel Brushed"}
        package = {"id": PACKAGE, "label": "1k 8b", "status": "Verified"}
        urls = {url: {"results": [match, MATERIAL]},
                f"{fetch.GPU}packages/{PACKAGE_2K}/": {"label": "2k 8b", "status": "Verified"},
                f"{fetch.GPU}packages/{PACKAGE}/": package}
        with mock_http(urls):
            self.assertEqual(fetch.gpu_resolve("Stainless Steel Brushed", None, "1k"), (MATERIAL, package))

    def test_uuid_resolves_via_later_catalog_page_and_checks_license(self):
        base = fetch.GPU + "materials/?limit=500"
        next_page = fetch.GPU + "materials/?offset=1"
        package = {"id": PACKAGE, "label": "1k 8b", "status": "Verified"}
        urls = {base: {"results": [], "next": next_page}, next_page: {"results": [MATERIAL]},
                f"{fetch.GPU}packages/{PACKAGE}/": package}
        with mock_http(urls):
            self.assertEqual(fetch.gpu_resolve(None, PACKAGE.upper(), "2k"), (MATERIAL, package))
        urls[next_page] = {"results": [{**MATERIAL, "license": "All rights reserved"}]}
        with mock_http(urls), self.assertRaisesRegex(ValueError, "unsupported GPUOpen license"):
            fetch.gpu_resolve(None, PACKAGE, "1k")

    def test_search_shows_only_supported_licenses(self):
        url = fetch.GPU + "materials/?limit=500&search=steel"
        page = {"results": [MATERIAL, {**MATERIAL, "title": "Restricted Steel", "license": "Unknown"}]}
        with mock_http({url: page}), redirect_stdout(StringIO()) as output:
            self.assertEqual(fetch.main(["--source", "gpuopen", "--search", "steel"]), 0)
        self.assertEqual(output.getvalue(), "Stainless Steel Brushed\tAMD\tMIT Public Domain\n")

    def test_package_extraction_preserves_relative_map_paths(self):
        with TemporaryDirectory() as temp:
            root = Path(temp)
            path = root / "pack.zip"
            with ZipFile(path, "w") as archive:
                archive.writestr("asset.mtlx", "<materialx/>")
                archive.writestr("textures/normal.png", b"map")
            fetch.extract_package(path, root / "package")
            self.assertEqual((root / "package/textures/normal.png").read_bytes(), b"map")
            with ZipFile(path, "w") as archive:
                archive.writestr("../escape", "bad")
            with self.assertRaisesRegex(ValueError, "unsafe entry"):
                fetch.extract_package(path, root / "unsafe")
            self.assertFalse((root / "unsafe").exists())


class CliTests(unittest.TestCase):
    def test_source_modes_and_options(self):
        base = ["--source", "polyhaven", "--asset", "rock", "--out-dir", "/tmp/packs"]
        args = fetch.parse_args(base)
        self.assertEqual(args.res, "1k")
        self.assertTrue(args.untile)
        args = fetch.parse_args(base + ["--res", "2k", "--no-untile", "--max-res", "256"])
        self.assertEqual((args.res, args.untile, args.max_res), ("2k", False, 256))
        gpu = ["--source", "gpuopen", "--package-id", PACKAGE, "--out-dir", "/tmp/packs"]
        self.assertEqual(fetch.parse_args(gpu).package_id, PACKAGE)
        for argv in (base + ["--query", "bark"], base[:-2], base + ["--max-res", "300"],
                     ["--source", "polyhaven", "--query", "rock"],
                     ["--source", "gpuopen", "--asset", "rock"]):
            with self.subTest(argv=argv), redirect_stderr(StringIO()), self.assertRaises(SystemExit):
                fetch.parse_args(argv)

    def test_import_passes_untile_and_checks_both_scenes(self):
        files = {"Diffuse": {"1k": {"png": poly_map("diff")}},
                 "nor_gl": {"1k": {"png": poly_map("normal")}},
                 "arm": {"1k": {"png": poly_map("arm")}}}
        with (TemporaryDirectory() as temp, mock_http({fetch.POLY + "/files/rock": files}),
              patch.object(fetch, "download", side_effect=self.touch_map),
              patch.object(fetch.shutil, "which", return_value="/prebuilt/loft"),
              patch.object(fetch.subprocess, "run", side_effect=self.import_or_check) as run,
              redirect_stdout(StringIO())):
            self.assertEqual(fetch.main(["--source", "polyhaven", "--asset", "rock", "--out-dir", temp]), 0)
            importer, study, lighting = [call.args[0] for call in run.call_args_list]
            self.assertEqual(Path(importer[1]).name, "import_pbr_pack.py")
            self.assertIn("--untile", importer)
            bundle = Path(temp).resolve() / "rock"
            self.assertEqual(study, ["/prebuilt/loft", "check", str(bundle / "rock_study.loft")])
            self.assertEqual(lighting, ["/prebuilt/loft", "check", str(bundle / "rock_lighting.loft")])
            self.assertTrue((bundle / "source.json").is_file())

    def test_gpuopen_import_checks_materialx_and_texture_scenes(self):
        material = {**MATERIAL, "mtlx_filename": "Steel.mtlx", "mtlx_material_name": "Steel",
                    "id": "material-id"}
        package = {"id": PACKAGE, "file_url": "https://api.matlib.gpuopen.com/download"}
        with (TemporaryDirectory() as temp,
              patch.object(fetch, "gpu_resolve", return_value=(material, package)),
              patch.object(fetch, "download", side_effect=self.write_gpu_zip),
              patch.object(fetch, "gpu_texture_folder") as maps,
              patch.object(fetch.shutil, "which", return_value="/prebuilt/loft"),
              patch.object(fetch.subprocess, "run", side_effect=self.import_or_check) as run,
              redirect_stdout(StringIO())):
            args = ["--source", "gpuopen", "--package-id", PACKAGE, "--out-dir", temp]
            self.assertEqual(fetch.main(args), 0)
            mtlx, pbr, *checks = [call.args[0] for call in run.call_args_list]
            self.assertEqual(Path(mtlx[1]).name, "import_mtlx.py")
            self.assertEqual(mtlx[-2:], ["--material", "Steel"])
            self.assertIn("--emit-scenes", mtlx)
            self.assertEqual(Path(pbr[1]).name, "import_pbr_pack.py")
            self.assertIn("--untile", pbr)
            self.assertEqual(maps.call_args.args[0].name, "Steel.mtlx")
            self.assertEqual([Path(check[-1]).name for check in checks],
                             ["steel_study.loft", "steel_lighting.loft",
                              "smoke_steel_study.loft", "smoke_steel_lighting.loft"])

    @staticmethod
    def touch_map(url, path, md5):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.touch()

    @staticmethod
    def write_gpu_zip(url, path, md5):
        path.parent.mkdir(parents=True, exist_ok=True)
        with ZipFile(path, "w") as archive:
            archive.writestr("Steel.mtlx", "<materialx/>")

    @staticmethod
    def import_or_check(command, **kwargs):
        if "--out-dir" in command:
            Path(command[command.index("--out-dir") + 1]).mkdir(parents=True, exist_ok=True)
        return subprocess.CompletedProcess(command, 0)


if __name__ == "__main__":
    unittest.main()
