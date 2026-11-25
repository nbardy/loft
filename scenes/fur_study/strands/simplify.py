"""Keep the selected single-lock representation; wetness sets coalescence."""
def single_locks(s, wet_density=11500, dry_density=17000):
    start=s.index('# A reflected sun')
    end=s.index('# dx and dv',start)
    s=s[:start]+s[end:]
    s=s.replace('  let bundle = u32(mix(1.0,1.0,wet)+0.5)',f'  let follicles = density*mix(1.0,{wet_density/dry_density:.8f},wet)')
    s=s.replace('floor(density*length(surface)','floor(follicles*length(surface)')
    start=s.index('    let site = root+')
    end=s.index('\n  }\n}',start)
    return s[:start]+'''    let follicle = root+[shift.x,shift.y,shift.z]
    let variation = fract(sin(z*12.68)*871.3)
    let lift = fract(sin(z*62.87)*871.3)
    let bend = sin(follicle.x*59.0+follicle.y*74.0+sin(follicle.z*92.0))
    let comb = flow-n*dot(n,flow)+cross(n,flow)*(0.29*bend+0.30*(variation-0.5))
    let t = normalize(comb+n*(0.18+0.20*lift+0.20*(1.0-wet)))
    let recess = n*gauge*0.65
    let base = follicle-[recess.x,recess.y,recess.z]
    # Translation and yaw are poses. Only the 33 local pitches and four
    # lengths enter the shape proof, regardless of follicle count.
    let sy = floor(t.y*16.0+0.5)/16.0
    let sx = sqrt(max(0.0,1.0-sy*sy))
    let len = span*(0.72+0.14*floor(4.0*lift))
    let tint = dye*mix(1.48,0.8,wet)*(0.50+1.07*variation)
    let film = wet*(0.18+0.82*smoothstep(0.64,0.86,variation))
    emit Strand(pose: place(base,atan2(0.0-t.z,t.x)), b: [sx*len,sy*len,0]@HairSpace,
                ra: gauge, rb: gauge*0.10, dye: tint, wet: film, flow_axis: t)'''+s[end:]

def scene_sun(s):
    s=s.replace('end: f, n: rgb','end: f, sun: rgb, n: rgb').replace('dot(l,[0.55,0.62,0.56])','dot(l,sun)')
    s=s.replace('ra: m, rb: m, dye:', 'ra: m, dye:').replace('b,ra,rb)', 'b,ra,ra*0.10)')
    s=s.replace('wet: f, flow_axis: rgb)', 'wet: f, flow_axis: rgb, sunlight: rgb)')
    s=s.replace('),flow_axis,wet,end)', '),flow_axis,wet,end,sunlight)')
    s=s.replace('wet: f, dye: rgb) {', 'wet: f, dye: rgb, sun: rgb) {')
    return s.replace('ra: gauge, rb: gauge*0.10, dye: tint, wet: film, flow_axis: t)',
                     'ra: gauge, dye: tint, wet: film, flow_axis: t, sunlight: normalize(sun))')

def bind_sun(src,animal):
    if not animal:
        src=src.replace('const Flow =','const SunDir = [0.55,0.62,0.56]\nconst Flow =')
    src=src.replace('wet,pigment(cell.origin.xyz))','wet,pigment(cell.origin.xyz),SunDir)')
    return src.replace('sun: [0.55, 0.62, 0.56]','sun: SunDir')
