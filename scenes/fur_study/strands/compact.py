"""A named, sampleable surface in ordinary Loft, using the existing body's field."""
from surface import adapter

def chart(src,animal):
    source=adapter(src,animal)
    start=source.index('fn field(')
    end=source.index('fn chart(')
    field=source[start:end]
    # The fixture already declares el/rbox/smax and imports smin.
    lo,hi=(.225,.6726) if animal else (-.09995,.25995)
    cy=('mix(-0.032,0.061,smoothstep(0.26,0.52,x))' if animal else
        'mix(0.11,0.07,smoothstep(0.055,0.16,x))')
    visible=('root.y > 0.001 && root.x < 0.668 && length((root-[0.6034,0.0717,0.0469]@World).xyz) > 0.0105 && length((root-[0.6034,0.0717,-0.0469]@World).xyz) > 0.0105' if animal else 'root.y > 0.0002')
    dye=('mix([0.125,0.082,0.056],[0.34,0.30,0.24],1.0-smoothstep(0.016,0.052,p.y-0.12*(p.x-0.52)))' if animal else '[0.14,0.09,0.057]')
    return field+f'fn center_y(x: f) -> f {{ {cy} }}\n'+f'fn pigment(p: rgb) -> rgb {{ {dye} }}\n'+'''
# Intersect a radial ray at each station of the long axis. Implicit
# differentiation of field(root)=0 gives both tangent spans from one gradient.
fn pelt_cell(i: u) -> frame@World {
  let u = (f32(i % 32)+0.5)/32.0
  let phase = (f32(i / 32)+0.5)*0.19634954
  let x = '''+f'{lo} + {hi-lo:.6f}*(0.5-0.5*cos(3.14159265*u))'+'''
  let cy = center_y(x)
  let er = [0.0,cos(phase),sin(phase)]
  let et = [0.0,0.0-er.z,er.y]
  var lo = 0.0
  var hi = 0.16
  for j in 0..10 {
    let r = (lo+hi)*0.5
    let d = field([x,cy+r*er.y,r*er.z]@World)
    if d > 0.0 { hi = r } else { lo = r }
  }
  let root = [x,cy+lo*er.y,lo*er.z]@World
  let zero = [0,0,0]@World
  if lo < 0.0005 || !('''+visible+''') {
    return frame_axes(root,zero-zero,zero-zero,zero-zero)
  }
  let h = 0.0002
  let d = field(root)
  let g = normalize([field(root+[h,0,0])-d,field(root+[0,h,0])-d,field(root+[0,0,h])-d]+rgb(1e-12))
  let base = [1.0,(center_y(x+h)-cy)/h,0.0]
  let den = max(dot(g,er),0.10)
  let dx = (base-er*(dot(g,base)/den))*('''+f'{hi-lo:.6f}*0.049087385*sin(3.14159265*u))'+'''
  let dv = (et-er*(dot(g,et)/den))*(lo*0.19634954)
  return frame_axes(root,[dx.x,dx.y,dx.z]@World-zero,[g.x,g.y,g.z]@World-zero,[dv.x,dv.y,dv.z]@World-zero)
}

build fn pelt(flow: rgb, density: f, wet: f) {
  build for i in 0..1024 {
    let cell = pelt_cell(i)
    groom(cell,flow,density,wet,pigment(cell.origin.xyz))
  }
}
'''
