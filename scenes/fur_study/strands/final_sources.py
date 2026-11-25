"""Specialize the study's selected wet/dry numbers, then expose the same API for both scenes."""
from generate import BALL, OTTER, HERE, write
from compact import chart

def final_library(study, dry, wet):
    # Drop experiment-only knobs from the user interface after the visual vote.
    s=study[:study.index('pub fn undercoat')]+study[study.index('# dx and dv'):]
    s=s.replace('pub build fn plant','build fn plant')
    start=s.index('pub build fn patch(')
    end=s.index('  let surface = cross',start)
    params=('pub build fn groom(site: frame@World, flow: rgb, density: f, wet: f, dye: rgb) {\n'
            '  let root = site.origin\n  let dx = site.tangent.xyz\n  let dv = site.binormal.xyz\n'
            '  let seed = 1.0+fract(dot(root.xyz,[17.23,97.11,39.16]))*1487.0\n')
    for k,j in [('span',2),('gauge',3)]:
        params+=f'  let {k} = mix({dry[j]},{wet[j]},wet)\n'
    params+=f'  let bundle = u32(mix({float(dry[4])},{float(wet[4])},wet)+0.5)\n'
    s=s[:start]+params+s[end:]
    s=s.replace('pub fn nap_color(p: rgb, tint: rgb, wet: f, strength: f) -> rgb {',
                f'pub fn undercoat(q: rgb, flow: rgb, tint: rgb, wet: f) -> rgb {{\n  let axis = normalize(0.0-flow)\n  let helper = select([0,1,0],[0,0,1],abs(axis.y)>0.9)\n  let side_axis = normalize(helper-axis*dot(helper,axis))\n  let p = [dot(q,axis),dot(q,side_axis),dot(q,cross(axis,side_axis))]\n  let strength = mix({dry[6]},{wet[6]},wet)')
    return s.replace("let n = normalize(surface)","let n = site.normal.xyz")

def final_scene(animal,density,wet):
    src = OTTER if animal else BALL
    adapter=chart(src,animal)
    prefix,rest=src.split('trace(p) {',1)
    _,rest=rest.split('\n  }',1)
    src=prefix+('trace(p) = max(field(p),0.0-p.y)' if animal else 'trace(p) = field(p)')+rest
    src=src.replace('use stdlib::integrators','use self::fur::{groom, Strand, undercoat}\nuse stdlib::integrators',1)
    settings = f'const Flow = [-1,-0.09,0]\nparam Wetness: f = {wet} in 0..1\nparam Density: f = {density} in 0..200000\n'
    src=src.replace('camera View {',settings+adapter+'\ncamera View {')
    # The input tint on the head is the existing anatomical pigment.
    if animal:
        src=src.replace('c = mix(c, Black, nose)',f'c = mix(undercoat(p.xyz,Flow,c,Wetness), Black, nose)')
    else:
        src=src.replace('lambert(Fur)',f'lambert(undercoat(p.xyz,Flow,Fur,Wetness))')
    token='emit Otter()' if animal else 'emit Pelt()'
    src=src.replace(token,token+f'\n  pelt(Flow, Density, Wetness)')
    group='Otter, Water, Whisker, Bead' if animal else 'Pelt, Floor'
    return src.replace('('+group+')','('+group+', Strand)')

def fine_pelt(s):
    start=s.index('  let bend =',s.index('pub fn undercoat'))
    return s[:start]+'''  let bend = 0.52*sin(67.0*p.x+43.0*p.y) + 0.32*sin(41.0*p.x-53.0*p.z)
  let family = vnoise([p.x*66.0,p.y*270.0+bend,p.z*270.0-bend])
  let cross_pitch = mix(1540.0,920.0,wet)
  let fine = vnoise([p.x*mix(325.0,135.0,wet),p.y*cross_pitch+1.6*family+bend,p.z*cross_pitch-1.6*family+bend])
  let ridge = smoothstep(0.34,0.75,fine)
  let shade = (0.38+1.70*ridge)*(1.0+wet*0.38*(family-0.5))
  let pigment = mix(tint,rgb(dot(tint,[0.2126,0.7152,0.0722])),0.16)
  return pigment*mix(1.42,0.75,wet)*mix(1.0,shade,strength)
}
'''
