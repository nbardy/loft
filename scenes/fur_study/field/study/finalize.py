"""Build four sibling study scenes using only the two exported fur functions."""
from pathlib import Path
from extract import coat_module

def write_round(directory, source_round, looks, geometry, pigment, endpoints):
    directory.mkdir(exist_ok=True)
    study = Path(__file__).resolve().parent
    source = (study/'shell.loft').read_text()
    material = (study/pigment).read_text()
    lobe = (study/'guard.loft').read_text()
    library = coat_module(source,geometry,material,('groomed' if pigment=='groom.loft' else 'fur_coat'),lobe,endpoints)
    (directory/'fur.loft').write_text(library)
    for name in ('a_otter', 'b_ball'):
        (directory/f'{name}.loft').write_text((source_round/f'{name}.loft').read_text())
    for kind,prefix in [('ball','c'),('otter','d')]:
        for wet,look,original in [(1,'wet',looks[1]),(0,'dry',looks[0])]:
            scene=(source_round/f'{prefix}_{kind}_{original}.loft').read_text()
            label = f"# {look} {kind}, {endpoints[wet]*1000:g} mm tufts and a combed coat"
            scene=label+'\n'+scene.split('\n',1)[1]
            import_line=next(line for line in scene.splitlines() if 'use self::fur::' in line)
            original_field,original_coat=import_line.split('{')[1].split('}')[0].split(', ')
            scene=scene.replace(import_line,'use self::fur::{fur_field, fur_coat}')
            scene=scene.replace(original_coat+'(', 'fur_coat(')
            scene=scene.replace(original_field+'(', 'fur_field(')
            old=next(line for line in scene.splitlines() if 'fur_field(' in line)
            # Only the experimental field takes explicit height and pitch.
            import re
            new=re.sub(r'(, [dq], [01]\.0), [0-9.]+, [0-9.]+\)', r'\1)',old)
            if new==old:
                raise ValueError(f'cannot locate field parameters in {old}')
            scene=scene.replace(old,new)
            scene=scene.replace('ggx(Black, 0.26, 0.0), nose)', 'fur(Black, [0.9962, 0.0872, 0.0], 0.0, 1.0, rgb(0.0)), nose)')
            (directory/f'{prefix}_{kind}_{look}.loft').write_text(scene)
