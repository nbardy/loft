"""Make matching object masks through ordinary beauty passes for the sheet harness."""
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent

def mask(src, kind, expression):
    """Replace only the material body of one named kind, leaving its visibility intact."""
    decl = src.index('kind '+kind+' @')
    start = src.index('material(',decl)
    args_end = src.index(')',start)+1
    body = args_end
    while src[body].isspace(): body+=1
    if src[body]=='=':
        end=src.index('\n',body)
    else:
        depth=1
        end=body+1
        while depth:
            depth += (src[end]=='{')-(src[end]=='}')
            end+=1
    return src[:args_end]+' '+expression+src[end:]

def make(source, dest, names):
    dest.mkdir(parents=True,exist_ok=True)
    for f in source.glob('*.loft'):
        src=f.read_text()
        if '\nschedule ' not in src:
            if f.name=='fur.loft':
                src=mask(src,'Strand','= lambert([1.0,0.0,0.0])')
                src='use stdlib::materials::bsdf::{lambert}\n'+src
            (dest/f.name).write_text(src)
        elif f.stem in names:
            animal='kind Otter @' in src
            if animal:
                # Explicitly exclude exposed nose, near/far eyes and whiskers.
                block=src.split('kind Otter @',1)[1].split('material(p, n) {',1)[1].split('    let s1 =',1)[0]
                src=mask(src,'Otter','{'+block+'    lambert([1.0-nose,0.0,0.0])\n  }')
                src=mask(src,'Whisker','= lambert([0.0,1.0,0.0])')
                for k in ('Water','Bead'):
                    src=mask(src,k,'= lambert(rgb(0.0))')
            else:
                src=mask(src,'Pelt','= lambert([1.0,0.0,0.0])')
                src=mask(src,'Floor','= lambert(rgb(0.0))')
            # One fixed normal and light direction make every labelled pixel identical.
            src=src.replace('camera View {','fn mask_light(b: Bsdf, n: rgb, v: rgb, sun: rgb, shadow: f, ao: f) -> rgb {\n  return eval_bsdf(b,[0,1,0],[0,1,0],[0,1,0])\n}\n\ncamera View {').replace('light: sun_sky','light: mask_light')
            (dest/f.name).write_text(src)

if __name__=='__main__':
    src,dst,*names=sys.argv[1:]
    make(HERE/'rounds'/src,HERE/'rounds'/dst,names)

def append_masks(folder, names):
    """Include mask diagnostics in the same slot as the corresponding beauty."""
    from tempfile import TemporaryDirectory
    with TemporaryDirectory(dir=folder) as tmp:
        temp=Path(tmp)
        make(folder,temp,names)
        (folder/'fur_id.loft').write_text((temp/'fur.loft').read_text())
        for name in names:
            p=temp/(name+'.loft')
            src=p.read_text().replace('use self::fur::{','use self::fur_id::{')
            (folder/('z_'+name+'.loft')).write_text('# geometry mask / '+name+'\n'+src.split('\n',1)[1])
