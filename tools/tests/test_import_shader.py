"""End-to-end importer tests. Run with uv run python tools/tests/test_import_shader.py."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = Path(__file__).parent / "fixtures"
sys.path.insert(0, str(ROOT / "tools"))
from import_shader import run, tool  # noqa: E402

IMPORTER = ROOT / "tools/import_shader.py"


class ImportTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.work = Path(temp.name)
        evidence = os.environ.get("SHADER_IMPORT_EVIDENCE")
        self.out = Path(evidence).resolve() if evidence else self.work / "imported"

    def import_file(self, source, name, mode="auto"):
        run(sys.executable, IMPORTER, source, "--out-dir", self.out, "--mode", mode, "--name", name)
        return (self.out / f"{name}.wgsl").read_text()

    def source(self, filename, text):
        path = self.work / filename
        path.write_text(text)
        return path

    def check_scene(self, name, expected_passes):
        result = run(tool("loft"), "check", "--offline", self.out / f"{name}_smoke.loft")
        for label in expected_passes:
            self.assertIn(label, result)

    def test_shadertoy(self):
        code = self.import_file(FIXTURES / "import_prism.glsl", "import_prism")
        self.assertIn("import_frame", code)
        self.assertIn(".eye_time.w", code)
        self.assertIn(".size.xy", code)
        self.assertIn("mainImage", code)
        self.check_scene("import_prism", ("import_present",))

    def test_glsl_library(self):
        source = self.source("pbr.glsl", """
            // uniform sampler2D example_in_a_comment;
            layout(set=0,binding=0) uniform Legacy { float u_time; vec2 u_resolution; } legacy;
            float schlick(float v, float f0) { return f0 + (1.0-f0)*pow(1.0-v, 5.0); }
            vec3 shade(vec2 uv) {
                float f = schlick(uv.x, 0.04);
                return f * vec3(legacy.u_resolution.y / legacy.u_resolution.x,
                                uv.y, 0.5 + 0.5 * sin(legacy.u_time));
            }
        """)
        code = self.import_file(source, "import_pbr", "glsl")
        self.assertIn("schlick", code)
        self.assertEqual(code.count("@group(0) @binding(0)"), 1)
        self.assertNotIn("Legacy", code)
        self.check_scene("import_pbr", ("import_present",))

    def test_glsl_compute(self):
        source = self.source("write.comp", """
            #version 450
            layout(local_size_x=7, local_size_y=5) in;
            layout(binding=0,rgba16f) uniform writeonly image2D canvas;
            void main() {
                ivec2 p = ivec2(gl_GlobalInvocationID.xy);
                vec2 uv = (vec2(p) + 0.5) / vec2(imageSize(canvas));
                imageStore(canvas, p, vec4(uv, 0.25, 1.0));
            }
        """)
        code = self.import_file(source, "import_compute", "glsl")
        self.assertIn("textureStore", code)
        self.assertIn("252x255", (self.out / "import_compute.loft").read_text())
        self.check_scene("import_compute", ("import_compute", "import_present"))

    def test_spirv(self):
        source = self.source("source.frag", """#version 450
            layout(location=0) in vec2 uv;
            layout(location=0) out vec4 result;
            void main() { result = vec4(uv, fract(gl_FragCoord.x * 0.02), 1.0); }
        """)
        binary = self.work / "source.spv"
        run(tool("naga"), "--input-kind", "glsl", "--shader-stage", "frag", source, binary)
        code = self.import_file(binary, "import_spirv")
        self.assertIn("@builtin(position)", code)
        self.assertIn("struct ImportVertexOutput", code)
        self.check_scene("import_spirv", ("import_present",))

    def test_glsl_vertex(self):
        source = self.source("positions.vert", """
            void main() {
                vec2 points[3] = vec2[3](vec2(-0.8,-0.8), vec2(0.8,-0.8), vec2(0.,0.8));
                gl_Position = vec4(points[gl_VertexID], 0., 1.);
            }
        """)
        code = self.import_file(source, "import_vertex", "glsl")
        self.assertIn("@builtin(vertex_index)", code)
        self.check_scene("import_vertex", ("import_present",))

    def test_unity_material(self):
        code = self.import_file(FIXTURES / "import_copper.shadergraph", "import_copper", "unity-graph")
        self.assertRegex(code, r"sg_voronoi\(node_\d+\.xy \* 13\.0")
        self.assertRegex(code, r"sg_gradient\(node_\d+\.xy \* 46\.0")
        self.assertIn("import_copper_height_0(p + tangent", code)
        for field in ("normal", "height_m", "metallic", "roughness", "micro_ao", "coat", "coat_rough", "emission"):
            self.assertIn(f"surface.{field} =", code)
        self.check_scene("import_copper_micro_studio", ("bake_relief", "bake_horizons", "photograph"))
        self.check_scene("import_copper_lighting_study", ("bake_study_relief", "light_specimen"))

    def test_invalid_shader_does_not_publish(self):
        source = self.source("bad.frag", "void main() { not_glsl; }")
        with self.assertRaisesRegex(ValueError, "naga failed"):
            self.import_file(source, "invalid_glsl")
        self.assertFalse((self.out / "invalid_glsl.loft").exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
