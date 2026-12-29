// SPDX-License-Identifier: Apache-2.0
//@import "iron_gorget.wgsl"
// Optional relief over the iron gorget. Two overlapping shoulder lames per
// side, a welt around the neck and a diagonal harness. Draw these in the
// shadow passes too. All strips terminate inside the underlying mantle.
const GORGET_PLATES_COUNT = (4u*32u+96u+32u)*8u*6u;

// Sample the same piecewise-linear meridian as the mantle. A smoothed
// shell normal carries the offset across the lip of the breastplate.
fn gorget_offset(a: f32, row: f32, lift: f32) -> vec3f {
    let i = u32(row);
    let p = gorget_point(a,i);
    let q = gorget_point(a,i+1u);
    let down = mix(q-gorget_point(a,i-1u),gorget_point(a,i+2u)-p,fract(row));
    let side = gorget_point(a+.004,i)-gorget_point(a-.004,i);
    return mix(p,q,fract(row))+lift*normalize(cross(down,side));
}

fn gorget_strip(id: u32, uv: vec2f) -> vec3f {
    let u = uv.x;
    let v = uv.y;
    let ends = smoothstep(0.,.054,min(u,1.-u));
    let roll = smoothstep(0.,.12,min(v,1.-v));
    switch id {
        case 4u: {
            let a = 4.8*(u-.5);
            return gorget_offset(a,5.1+1.6*v,-1.3+ends*4.2*sin(3.14159265*v));
        }
        case 5u: {
            let a = mix(.81,.093,u)+(v-.5)*mix(.154,.106,u);
            let row = mix(10.65,17.1,u)+.23*(v-.5);
            // The strap sits on the higher of the two overlapping lames.
            let bed = mix(8.1,4.7,smoothstep(14.8,15.84,row));
            return gorget_offset(a,row,-2.+ends*(bed+5.1*roll));
        }
        default: {
            let inner = id%2u==0u;
            let side = select(-1.,1.,id>=2u);
            let a = side*(.13+2.24*u+.114*v+.045*sin(5.6*u));
            let cut = .35*sin(6.*u+side)+.28*(1.-u);
            let row = select(13.72+3.68*v,10.81+4.22*v,inner)+cut;
            let crown = select(5.9,9.7,inner)+.68*sin(9.*u+side);
            return gorget_offset(a,row,-2.1+ends*roll*crown);
        }
    }
}

fn gorget_plate_vertex(i: u32) -> GorgetVertex {
    let cell = i/6u;
    let block = cell/256u;
    let id = select(block,select(4u,5u,block==7u),block>=4u);
    let width = select(32u,96u,id==4u);
    let start = select(block,4u,id==4u)*256u;
    let corner = array<vec2u,6>(vec2u(0),vec2u(1,0),vec2u(1),vec2u(1),vec2u(0,1),vec2u(0))[i%6u];
    let uv = vec2f(vec2u((cell-start)%width,(cell-start)/width)+corner)/vec2f(f32(width),8);
    let along = vec2f(.004,0);
    let down = vec2f(0,.045);
    let a = gorget_strip(id,uv+along)-gorget_strip(id,uv-along);
    let b = gorget_strip(id,uv+down)-gorget_strip(id,uv-down);
    let n = normalize(cross(b,a));
    let p = gorget_strip(id,uv);
    let leather = id>=4u;
    let length_mm = select(380.,select(162.,480.,id==4u),leather);
    let width_mm = select(48.,select(19.,14.,id==4u),leather);
    let edge = select(1.-uv.y,min(uv.y,1.-uv.y),leather);
    return GorgetVertex(p,n,vec3f(length_mm*uv.x,width_mm*edge,select(0.,1.,leather)));
}

fn gorget_plate_finish(p: vec3f, n: vec3f, chart: vec3f, fp: f32) -> GorgetFinish {
    let age = bcc_noise(p/26.,895u);
    let grit = bcc_noise(p/1.63,897u);
    let edge = chart.y;
    let keep = 1.-smoothstep(.26,.86,fp);
    let oxide = smoothstep(.03,.61,age.x+.29*grit.x);
    let wear = (1.-smoothstep(1.9,6.4,edge))*(1.-.86*oxide);
    let steel = mix(vec3f(.038,.045,.051),vec3f(.092,.037,.017),oxide);
    let burnish = mix(steel,vec3f(.24,.223,.192),wear);
    // Recessed awl holes straddle a waxed thread. Filter by world pitch.
    let stitch = vec2f((fract(chart.x/5.7)-.5)*5.7,edge-3.8);
    let hole = 1.-smoothstep(.46,.79+fp,length(stitch));
    let span = vec2f(max(0.,.95-abs(stitch.x)),stitch.y);
    let thread = 1.-smoothstep(.21,.47+fp,length(span));
    let leather = vec3f(.042,.023,.016)*(.91+.34*age.x+.36*grit.x);
    let cord = mix(leather,vec3f(.151,.102,.062),keep*thread)*(1.-.79*hole*keep);
    let normal = normalize(n+.046*age.yzw+.073*keep*grit.yzw);
    return GorgetFinish(mix(burnish,cord,chart.z),normal,
                        mix(.41+.15*oxide-.21*wear,.57,chart.z),(.84-.69*oxide)*(1.-chart.z));
}
