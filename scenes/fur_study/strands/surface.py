"""Derive a radial chart from the harness's own field. Distances stay in Loft."""
def adapter(src, animal):
    field = src.split('trace(p) {',1)[1].split('\n  }',1)[0]
    if animal:
        field = field.replace('max(whole, 0.0 - p.y)', 'whole')
    helpers = src[src.index('fn el('):src.index('const Choc')] if animal else ''
    # Each chart ray starts on the long axis and ends outside. The first and
    # last stations lie just inside the tapered tips. The water clips the neck.
    axis = ('let x = mix(0.225,0.6726,u)\n  let cy = mix(-0.032,0.061,smoothstep(0.26,0.52,x))'
            if animal else 'let x = mix(-0.09995,0.25995,u)\n  let cy = mix(0.11,0.07,smoothstep(0.055,0.16,x))')
    wetmask = 'root.y > 0.001 && length((root-[0.6034,0.0717,0.0469]@World).xyz) > 0.0097 && length((root-[0.6034,0.0717,-0.0469]@World).xyz) > 0.0097 && root.x < 0.669' if animal else 'root.y > 0.0002'
    tint = ('let bib = 1.0-smoothstep(0.016,0.052,root.y-0.12*(root.x-0.52))\n        let dye = mix([0.125,0.082,0.056],[0.34,0.30,0.24],bib)' if animal else 'let dye = [0.14,0.09,0.057]')
    return '''use stdlib::sdf::solid::{smin}
use self::fur::{plant}
'''+helpers+'\nfn field(p: p3@World) -> f {'+field+'''
}

fn chart(u: f, phase: f) -> p3@World {
  '''+axis+'''
  var lo = 0.0
  var hi = 0.16
  for j in 0..12 {
    let r = (lo+hi)*0.5
    let d = field([x,cy+r*cos(phase),r*sin(phase)]@World)
    if d > 0.0 { hi = r } else { lo = r }
  }
  return [x,cy+lo*cos(phase),lo*sin(phase)]@World
}

pub build fn pelt(flow: rgb, density: f, wet: f, span: f, gauge: f, bundle: u) {
  build for i in 0..32 {
    build for j in 0..36 {
      let u = (f32(i)+0.5)/32.0
      let v = (f32(j)+0.5)*0.174532925
      let root = chart(u,v)
      if '''+wetmask+''' {
        let dx = chart(u+0.0155,v)-chart(u-0.0155,v)
        let dv = chart(u,v+0.086)-chart(u,v-0.086)
        let n = normalize(cross(dv,dx).xyz + rgb(0.0000000001))
        let area = length(cross(dv,dx))
        let seed = f32(i*36+j)+1.0
        let total = u32(floor(density*area+fract(sin(seed*7.71)*953.123)))
        '''+tint+'''
        build for k in 0..total {
          let z = f32(k) + seed*1.728
          let a = fract(sin(z*23.43)*8723.2)-0.5
          let b = fract(sin(z*15.29)*6381.1)-0.5
          let site = root + dx*a + dv*b
          plant(site,n,flow,dye,wet,span,gauge,bundle,z)
        }
      }
    }
  }
}
'''
