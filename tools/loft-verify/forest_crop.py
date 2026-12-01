"""Render a native sensor window with the same rays, lens and Sobol keys as the 4K exposure."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess

ORIGIN = (1510, 270)
WIDTH = 1200


def use_film_kernel(root, work, kernel):
    # Loft resolves stdlib imports from the checkout owning the entry point.
    # Mark this isolated tree so the diagnostic shader shadows the installed film.
    marker = work / "Cargo.toml"
    if not marker.exists():
        marker.symlink_to(root / "Cargo.toml")
    library = work / "stdlib"
    if library.is_symlink():
        library.unlink()
    (library / "engines").mkdir(parents=True, exist_ok=True)
    for source in (root / "stdlib").iterdir():
        dest = library / source.name
        if source.name != "engines" and not dest.exists():
            dest.symlink_to(source)
    for source in (root / "stdlib/engines").iterdir():
        dest = library / "engines" / source.name
        if source.name == "film_reconstruct.wgsl":
            if dest.is_symlink():
                dest.unlink()
            dest.write_text(kernel)
        elif source.name == "studio_pathtrace_4k.loft":
            # Relative draw shaders are resolved beside the canonical schedule.
            if dest.is_symlink():
                dest.unlink()
            shutil.copyfile(source, dest)
        elif not dest.exists():
            dest.symlink_to(source)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--loft-tools', default='loft-tools')
    parser.add_argument('--work', type=Path, required=True)
    parser.add_argument('--spp', type=int, choices=range(8, 65, 8), default=24)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    work = args.work.resolve()
    scene = work / 'scenes/north_shore_showcase'
    shutil.copytree(root / 'scenes/north_shore_showcase', scene, dirs_exist_ok=True)
    # Keep the full sensor's pixel spread function when resolving a square window.
    kernel = (root / "stdlib/engines/film_reconstruct.wgsl").read_text()
    if "f32(frame.size.y)/2160." not in kernel:
        raise ValueError("unrecognized sensor reconstruction")
    use_film_kernel(root, work, kernel.replace("f32(frame.size.y)/2160.", "1."))
    tracer = scene / 'trace.wgsl'
    source = tracer.read_text()
    changes = {
        'let key=hash_u(px.x+px.y*frame.size.x);':
            f'let sensor=px+vec2u({ORIGIN[0]},{ORIGIN[1]});let key=hash_u(sensor.x+sensor.y*3840u);',
        'loft_ray(vec2f(px)+sub)':
            'loft_ray((vec2f(sensor)+sub-vec2f(840,0))*(f32(frame.size.y)/2160.0))',
        '.79/f32(frame.size.y)': '.79/2160.0',
    }
    for old, new in changes.items():
        if source.count(old) != 1:
            raise ValueError(f'unrecognized camera expression {old!r}')
        source = source.replace(old, new)
    tracer.write_text(source)
    steps = []
    for spp in range(8, args.spp + 1, 8):
        steps.append(dict(id=f'spp_{spp}', tool='render', after=[steps[-1]['id']] if steps else [],
                          args=dict(size=f'{WIDTH}x{WIDTH}', t=0, out='crop.png')))
    graph = work / 'crop.json'
    graph.write_text(json.dumps(dict(scene=str(scene / 'main_4k.loft'), out_dir=str(work), steps=steps), indent=2))
    subprocess.run([args.loft_tools, 'run', str(graph)], check=True)


if __name__ == '__main__':
    main()
