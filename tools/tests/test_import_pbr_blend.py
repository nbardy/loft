# /// script
# dependencies = ["pillow", "numpy", "materialx"]
# ///
"""End-to-end Blender, prebuilt Loft and optional Metal proof."""
import argparse
from io import BytesIO
import json
import os
from pathlib import Path
import struct
import subprocess
import sys
from zipfile import ZipFile

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
BIN = ROOT.parent / "loft-v1-rc/target/lab"
AGENT_BUILD = Path.home() / ".local/bin/agent-build"
FIXTURE = """
import bpy
import sys

bpy.ops.mesh.primitive_plane_add()
material = bpy.data.materials.new("Voronoi Moss")
material.use_nodes = True
bpy.context.object.data.materials.append(material)
tree = material.node_tree
s = tree.nodes.get("Principled BSDF")
def set_input(node, name, value):
    if isinstance(value, bpy.types.NodeSocket):
        tree.links.new(value, node.inputs[name])
    else:
        node.inputs[name].default_value = value

uv = tree.nodes.new("ShaderNodeTexCoord").outputs["UV"]
cells = tree.nodes.new("ShaderNodeTexVoronoi")
set_input(cells, "Vector", uv)
set_input(cells, "Scale", 7.)
noise = tree.nodes.new("ShaderNodeTexNoise")
set_input(noise, "Vector", uv)
set_input(noise, "Scale", 31.)
blend = tree.nodes.new("ShaderNodeMath")
blend.operation = 'MULTIPLY_ADD'
set_input(blend, 0, noise.outputs["Fac"])
set_input(blend, 1, .22)
set_input(blend, 2, cells.outputs["Distance"])
ramp = tree.nodes.new("ShaderNodeValToRGB")
ramp.color_ramp.elements[0].position = .25
ramp.color_ramp.elements[0].color = (.035,.085,.016,1.)
ramp.color_ramp.elements[1].position = .70
ramp.color_ramp.elements[1].color = (.37,.26,.16,1.)
ramp.color_ramp.elements.new(.51).color = (.13,.15,.058,1.)
set_input(ramp, "Fac", blend.outputs[0])
set_input(s, "Base Color", ramp.outputs["Color"])
set_input(s, "Roughness", noise.outputs["Fac"])
bump = tree.nodes.new("ShaderNodeBump")
set_input(bump, "Distance", .012)
set_input(bump, "Strength", .65)
set_input(bump, "Height", blend.outputs[0])
set_input(s, "Normal", bump.outputs[0])
plain = bpy.data.materials.new("Plain")
plain.use_nodes = True
plain.use_fake_user = True
tree = plain.node_tree
plain_shader = tree.nodes.get("Principled BSDF")
rgb = tree.nodes.new("ShaderNodeRGB")
rgb.outputs[0].default_value = (.2,.4,.6,1)
set_input(plain_shader, "Base Color", rgb.outputs[0])
value = tree.nodes.new("ShaderNodeValue")
value.outputs[0].default_value = .7
scale = tree.nodes.new("ShaderNodeMath")
scale.operation = "MULTIPLY"
scale.use_clamp = True
set_input(scale, 0, value.outputs[0])
set_input(scale, 1, .5)
set_input(plain_shader, "Roughness", scale.outputs[0])
bpy.ops.wm.save_as_mainfile(filepath=sys.argv[sys.argv.index("--")+1])
"""


def run(*args):
    subprocess.run([str(a) for a in args], check=True, cwd=ROOT)


def check_archive(out):
    path = out / "fixture.zip"
    with ZipFile(path, "w") as archive:
        def image(name, data):
            buf = BytesIO()
            Image.fromarray(np.array(data,dtype=np.uint8)).save(buf,format="PNG")
            archive.writestr("nested/"+name+".png",buf.getvalue())
        image("asset_Color", [[[0,0,0],[255,255,255]]]*2)
        image("asset_nor_dx", [[[128,210,226],[128,46,226]]]*2)
        image("asset_ARM", [[[192,64,32],[192,64,32]]]*2)
    pack = out / "archive"
    run(sys.executable,"tools/import_pbr_pack.py",path,"--out-dir",pack,
        "--name","archive","--untile","--thickness-mm",".2")
    header = (pack/"archive_header.bin").read_bytes()
    assert struct.unpack("<4I8f",header)[:4] == (2,2,2,1)
    rows = np.fromfile(pack/"archive_texels.bin",dtype=np.uint8).reshape(-1,4,4)
    assert rows.shape[0] == 5+2*256
    assert rows[0,1,1] < 128 < rows[1,1,1], "DirectX green was not flipped"
    assert rows[0,2].tolist() == [32,192,255,0], "packed ARM or default thickness mismatched"
    assert rows[4,0,0] == 188, "sRGB midpoint must represent linear .5"
    assert rows[4,1,3] > 64, "normal variance must widen the coarse specular lobe"


def check_bake(out, blender, resolution):
    script = out / "make_fixture.py"
    script.write_text(FIXTURE)
    blend = out / "moss.blend"
    run(blender,"--background","--factory-startup","--threads","4","--python-exit-code","1",
        "--python",script,"--",blend)
    run(sys.executable,"tools/import_blend.py",blend,"--out-dir",out,"--material","Voronoi Moss",
        "--mode","bake","--res",resolution,"--tile-mm",150,"--height-mm",3,
        "--thickness-mm",.25,"--blender",blender)
    for name in ("albedo","normal_gl","roughness","height"):
        pixels = np.asarray(Image.open(out/"maps"/f"{name}.png"))
        assert pixels.shape[:2] == (resolution,resolution), name
        assert pixels[...,0].std() > 1, f"{name} bake was flat"
    texels = (out/"moss_texels.bin").read_bytes()
    header = (out/"moss_header.bin").read_bytes()
    graph = json.loads((out/"moss_render.json").read_text())
    for step in graph["steps"]:
        tables = step["args"]["tables"]
        assert b"".join(struct.pack("<I", word["u32"]) for word in tables["PbrPackTexels"]) == texels
        header_words = tables["PbrPackHeaderTable"]
        assert struct.pack("<4I8f", *(w["u32"] for w in header_words[:4]), *header_words[4:]) == header
        run(BIN/"loft","check",step["scene"])
    run(BIN/"loft","check","scenes/smoke_pbr_pack.loft")
    run("uv","run","--script","tools/check_loft_grammar.py","stdlib/materials/pbr_pack.loft",
        "scenes/smoke_pbr_pack.loft",*(step["scene"] for step in graph["steps"]))
    run(sys.executable,"tools/import_blend.py",blend,"--out-dir",out,"--material","Plain",
        "--mode","mtlx","--blender",blender)
    import MaterialX as mx
    document = mx.createDocument()
    mx.readFromXmlFile(document, str(out/"Plain.mtlx"))
    library = mx.createDocument()
    mx.loadLibraries(mx.getDefaultDataLibraryFolders(), mx.getDefaultDataSearchPath(), library)
    document.importLibrary(library)
    valid, message = document.validate()
    assert valid, message
    return graph


def proof(out, graph):
    studio, lighting = (step["args"] for step in graph["steps"])
    studio.update(out="studio_cells.png",size=[300,300],cols=3,sheet=[
        {"label": f"{span} mm {label}", "live": {"pack_window_mm": span, "pack_untile": toggle}}
        for toggle,label in ((0,"tiled"),(1,"untiled")) for span in (96,480,1800)
    ])
    lighting.update(out="lighting_cell.png",size=[460,600])
    path = out/"proof_render.json"
    path.write_text(json.dumps(graph,separators=(",",":")))
    result = subprocess.run([str(AGENT_BUILD),"--gpu-burst","--max-wait","5","--max-minutes","4",
                             "six imported material studies and a 3D specimen",str(BIN/"loft-tools"),
                             "run",str(path)],cwd=ROOT)
    if result.returncode == 69:
        print("Metal proof skipped: GPU burst did not acquire a slot in five minutes")
        return
    result.check_returncode()
    cells = Image.open(out/"studio_cells.png").convert("RGB")
    specimen = Image.open(out/"lighting_cell.png").convert("RGB")
    canvas = Image.new("RGB",(cells.width+specimen.width,646),"#181a19")
    tiles = np.asarray(cells,dtype=np.float32)
    correlations = {}
    for row, mode in enumerate(("tiled","untiled")):
        for column, span in enumerate((96,480,1800)):
            tile = tiles[row*300:(row+1)*300,column*300:(column+1)*300]
            if span == 1800:
                crop = tile[20:280,20:280].mean(axis=-1)
                correlations[mode] = float(np.corrcoef(crop[:,:-25].ravel(),crop[:,25:].ravel())[0,1])
            y = row*323
            canvas.paste(cells.crop((column*300,row*300,(column+1)*300,(row+1)*300)),(column*300,y+23))
            ImageDraw.Draw(canvas).text((column*300+10,y+5),f"{span} mm  /  {mode}",fill="#f1f1e9")
    (out/"period_correlation.json").write_text(json.dumps(correlations,indent=2)+"\n")
    canvas.paste(specimen,(cells.width,23))
    ImageDraw.Draw(canvas).text((cells.width+10,5),"3D lighting study",fill="#f1f1e9")
    canvas.save(out/"pbr_blend_import_proof.webp",quality=95)
    assert correlations["tiled"] > .85, correlations
    assert correlations["untiled"] < correlations["tiled"]-.20, correlations


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir",type=Path,required=True)
    parser.add_argument("--blender",default=os.environ.get("LOFT_BLENDER","/opt/homebrew/bin/blender"))
    parser.add_argument("--res",type=int,default=64)
    parser.add_argument("--no-gpu",action="store_true")
    args = parser.parse_args()
    out = args.out_dir.resolve()
    out.mkdir(parents=True,exist_ok=True)
    check_archive(out)
    graph = check_bake(out,args.blender,args.res)
    if not args.no_gpu:
        proof(out,graph)


if __name__ == "__main__":
    main()
