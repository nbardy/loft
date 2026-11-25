from pathlib import Path
import sys
from surface import adapter

HERE = Path(__file__).resolve().parent
OUT = Path.home()/'git/loft/out/meta/fur/strands'
BALL = (HERE/'start/ball.loft').read_text()
OTTER = (HERE/'start/otter.loft').read_text()

def write(folder, name, label, src):
    (folder/(name+'.loft')).write_text('# '+label+'\n'+src.split('\n',1)[1])

def ball(n, wet, length, width):
    src = BALL.replace('use stdlib::integrators', 'use self::fur::{groom, Strand}\nuse stdlib::integrators',1)
    calls = []
    for center, radii, count in [('[0,0.11,0]', '[0.10,0.10,0.10]', n*2//3),('[0.15,0.07,0]', '[0.11,0.065,0.075]', n-n*2//3)]:
        calls.append(f'groom({center}@World, {radii}, [-1,0,0], {count}, {wet}, {length}, {width}, [0.15,0.09,0.05])')
    return src.replace('emit Floor()', 'emit Floor()\n  '+'\n  '.join(calls)).replace('(Pelt, Floor)', '(Pelt, Floor, Strand)')

def generate(rnd):
    folder = HERE/'rounds'/rnd
    folder.mkdir(parents=True, exist_ok=True)
    (folder/'fur.loft').write_text((HERE/'history'/(folder.name+'.loft')).read_text())
    write(folder,'a_ball','bare shape',BALL)
    for i,(count,wet,length,width) in enumerate([(1000,0,.010,.00032),(10000,0,.010,.00032),(100000,0,.010,.00032),(1000,1,.016,.0015),(10000,1,.016,.0015)]):
        write(folder,f'b{i+1}',f'{count} '+('wet locks' if wet else 'fine fibres'),ball(count,wet,length,width))
    return folder

def covered(animal, density, wet, span, gauge, bundle, bed=True, nap=None):
    src = OTTER if animal else BALL
    name = 'otter' if animal else 'ball'
    src = src.replace('use stdlib::integrators', f'use self::{name}_surface::{{pelt}}\nuse self::fur::{{Strand, undercoat}}\nuse stdlib::integrators',1)
    subject = 'emit Otter()' if animal else 'emit Pelt()'
    src = src.replace(subject, subject+f'\n  pelt([-1,-0.09,0], {density}, {wet}, {span}, {gauge}, {bundle})')
    group = 'Otter, Water, Whisker, Bead' if animal else 'Pelt, Floor'
    src = src.replace('('+group+')','('+group+', Strand)')
    if bed and animal:
        src = src.replace('c = mix(c, Black, nose)',f'c = mix(undercoat(p.xyz,c,{wet}), Black, nose)')
    elif bed:
        src=src.replace('lambert(Fur)',f'lambert(undercoat(p.xyz,Fur,{wet}))')
    if nap is not None:
        src=src.replace('Strand, undercoat','Strand, undercoat, nap_color').replace(f'undercoat(p.xyz,c,{wet})',f'nap_color(p.xyz,c,{wet},{nap})').replace(f'undercoat(p.xyz,Fur,{wet})',f'nap_color(p.xyz,Fur,{wet},{nap})')
    return src

def setup(folder):
    folder.mkdir(parents=True,exist_ok=True)
    (folder/'fur.loft').write_text((HERE/'history'/(folder.name+'.loft')).read_text())
    for name,src in [('ball',BALL),('otter',OTTER)]:
        if folder.name in ('r01','r02'):
            surface = adapter(src,name=='otter')
        else:
            from atlas import module
            surface = module(src,name=='otter')
        (folder/(name+'_surface.loft')).write_text(surface)

if __name__ == '__main__':
    if sys.argv[1]=='r01':
        print(generate('r01'))
    else:
        from recipes import rounds
        folder=HERE/'rounds'/sys.argv[1]
        setup(folder)
        for stem,label,animal,params in rounds[sys.argv[1]]:
            src=covered(animal,*params) if params else (OTTER if animal else BALL)
            write(folder,stem,label,src)
