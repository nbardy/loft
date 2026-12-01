"""Measure five material-masked pinhole patches before either display curve."""
import argparse
import json
import shutil
import subprocess
from pathlib import Path

import numpy as np
from PIL import Image


SIZE = (960, 540)
# Bounds are fixed in the initial orbit pose. The material ID excludes sky,
# other species and silhouettes from the median. Sill pieces 5 and 6 form its bevel.
PATCHES = {
    "lit fern": ((740, 280, 948, 430), 6, None),
    "shaded fern": ((140, 280, 325, 525), 6, None),
    "cedar trunk": ((775, 110, 900, 285), 5, None),
    "quiet pool": ((350, 425, 700, 536), 9, None),
    "lamp sill": ((545, 217, 666, 247), 10, (5, 6)),
}


def instrument(work):
    root = Path(__file__).resolve().parents[2]
    scene = work / "scenes/north_shore_showcase"
    shutil.copytree(root / "scenes/north_shore_showcase", scene, dirs_exist_ok=True)
    # Keep demodulation and the denoiser, then sample the central remodulated
    # radiance. Both pinhole cameras now bypass their optical spread function.
    from forest_crop import use_film_kernel
    sensor = (root / "stdlib/engines/film_reconstruct.wgsl").read_text().split("@fragment")[0]
    use_film_kernel(root, work, sensor + """
@fragment fn present(@builtin(position) px:vec4f)->@location(0) vec4f {
    let p=vec2i(px.xy);
    return vec4f({{GRADE}}(textureLoad(FilmB,p,0).rgb*textureLoad(FilmGuide,p,0).rgb),1);
}
""")
    look = scene / "look.loft"
    look.write_text("""pub fn forest_film(c:rgb)->rgb = wgsl(c:rgb)->rgb {
      let Y=dot(max(c,vec3f(0)),vec3f(.2126,.7152,.0722));
      let q=clamp((log2(max(Y,.000001))+15)/21,0,1);
      let bits=u32(round(q*65535));
      let bytes=vec2f(f32(bits>>8u),f32(bits&255u))/255;
      let linear=select(pow((bytes+.055)/1.055,vec2f(2.4)),bytes/12.92,bytes<=vec2f(.04045));
      return vec3f(linear,0);
    }
""")
    tracer = scene / "trace.wgsl"
    text = tracer.read_text()
    if ")*.012;" not in text:
        raise ValueError("unrecognized lens setup")
    tracer.write_text(text.replace(")*.012;", ")*0.0;"))
    # Read the pinhole radiance before optical reconstruction in both cameras.
    # Preserve the label in blue on the same centre ray as the energy measurement.
    scheduler = scene / "main.loft"
    text = scheduler.read_text()
    film = text.index("  pass film reads [FrameUniform,SensorInput]")
    scheduler.write_text(text[:film].replace("writes [SensorInput]", "writes [Swapchain]").replace(
        '"display",vertices: 3', '"display",grade: forest_film,vertices: 3') + "}\n")
    present = scene / "present.wgsl"
    text = present.read_text()
    hook = "return vec4f(mist_color(pos,rd,depth,ao.rgb),depth);"
    if hook not in text:
        raise ValueError("unrecognized atmosphere resolve")
    present.write_text(text.replace("vec4f(env_radiance(frame.eye.xyz,loft_ray(in.pos.xy)),80)",
                                    "vec4f({{GRADE}}(env_radiance(frame.eye.xyz,loft_ray(in.pos.xy))).rg,0,1)").replace(hook, """
      let code=u32(round(textureLoad(hdr_tex,p,0).a));
      let label=f32(select(code%16u,32u+code/16u,code%16u==CARVED))/255;
      let id=select(pow((label+.055)/1.055,2.4),label/12.92,label<=.04045);
      return vec4f({{GRADE}}(mist_color(pos,rd,depth,ao.rgb)).rg,id,1);"""))
    return scene


def render(binary, scene, work, mode, batches):
    steps = []
    for i in range(batches):
        steps.append(dict(id=f"batch_{i+1}", tool="render",
                          after=[steps[-1]["id"]] if steps else [],
                          args=dict(size="960x540", t=0, out=f"{mode}.png")))
    graph = work / f"{mode}.json"
    graph.write_text(json.dumps(dict(scene=str(scene), out_dir=str(work), steps=steps)))
    subprocess.run([binary, "run", str(graph)], check=True)


def score(work, output):
    rt = np.asarray(Image.open(work / "rt.png").convert("RGB"))
    pt = np.asarray(Image.open(work / "pt.png").convert("RGB"))
    rows = {}
    for name, (bounds, material, pieces) in PATCHES.items():
        x, y, x1, y1 = bounds
        a, b = rt[y:y1, x:x1], pt[y:y1, x:x1]
        labels = [32 + piece for piece in pieces] if pieces else [material]
        mask = np.isin(a[..., 2], labels)
        if mask.sum() < 15:
            raise ValueError(f"{name} contains only {mask.sum()} matching samples")
        codes = [(im[..., 0].astype(np.uint16) << 8) | im[..., 1] for im in (a, b)]
        ev = [float(np.median(code[mask]) * (21/65535) - 15) for code in codes]
        rows[name] = dict(bounds=bounds, pixels=int(mask.sum()), rt_log2_Y=ev[0],
                          pt_log2_Y=ev[1], delta_EV=ev[0] - ev[1], passed=abs(ev[0]-ev[1]) <= .3)
    output.write_text(json.dumps(dict(size=SIZE, spp=48, aperture_m=0, step_EV=21/65535, patches=rows),
                                 indent=2) + "\n")
    return all(row["passed"] for row in rows.values())


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--loft-tools", default="loft-tools")
    p.add_argument("--work", type=Path, required=True)
    p.add_argument("--out", type=Path, required=True)
    a = p.parse_args()
    work = a.work.resolve()
    scene = instrument(work)
    render(a.loft_tools, scene / "main.loft", work, "rt", 1)
    render(a.loft_tools, scene / "main_4k.loft", work, "pt", 6)
    return int(not score(work, a.out))


if __name__ == "__main__":
    raise SystemExit(main())
