// SPDX-License-Identifier: Apache-2.0
//@import "iron_gorget.wgsl"
// Optional relief over the iron gorget. Two overlapping shoulder lames per
// side, a welt around the neck and a 64-segment smooth diagonal leather harness.
// Draw these in the shadow passes too. All strips terminate inside the mantle.
const GORGET_PLATES_COUNT = (4u*32u+96u+64u)*8u*6u;

// C1 cubic Catmull-Rom interpolation across mantle sections eliminates linear
// polygon faceting where the diagonal harness crosses horizontal section rows.
fn gorget_offset(a: f32, row: f32, lift: f32) -> vec3f {
    let i = u32(row);
    let t = fract(row);
    let p0 = gorget_point(a,i-1u);
    let p1 = gorget_point(a,i);
    let p2 = gorget_point(a,i+1u);
    let p3 = gorget_point(a,i+2u);
    let c = .5*(p2-p0);
    let b = p0-2.5*p1+2.*p2-.5*p3;
    let d = .5*(p3-p0)+1.5*(p1-p2);
    let pos = p1+t*(c+t*(b+t*d));
    let down = c+t*(2.*b+3.*t*d);
    let side = mix(gorget_point(a+.004,i)-gorget_point(a-.004,i),
                   gorget_point(a+.004,i+1u)-gorget_point(a-.004,i+1u),t);
    return pos+lift*normalize(cross(down,side));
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
    let id = select(block,select(4u,5u,block>=7u),block>=4u);
    let width = select(32u,select(96u,64u,id==5u),id>=4u);
    let start = select(block,select(4u,7u,id==5u),id>=4u)*256u;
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
    // Smooth-bottomed hammered forge-peen dimples + localized battle scratches + pebbled leather.
    let peen_a = bcc_noise(p/9.2,911u);
    let grit = bcc_noise(p/1.15,897u);
    let pebble = bcc_noise(p/.78,947u);
    let scour_a = bcc_noise(p*vec3f(.20,2.35,.55),919u);
    let soot_zone = smoothstep(-.16,.48,bcc_noise(p/34.,929u).x);
    let edge = chart.y;
    let keep = 1.-smoothstep(.22,.82,fp);
    let keep_fine = 1.-smoothstep(.12,.48,fp);

    // Concave hammered dimples without white contour-ring artifacts.
    let peen_grad = peen_a.yzw*(.55+.45*peen_a.x);
    let scuff_zone = smoothstep(.18,.68,age.x+.42*peen_a.x);
    let gouge_a = (1.-smoothstep(.014,.058+.035*fp,abs(scour_a.x-.16)))*keep*scuff_zone;
    let oxide = smoothstep(.14,.68,age.x+.32*grit.x-.18*peen_a.x);
    let wear = saturate((1.-smoothstep(1.2,5.2,edge))*(1.-.72*oxide)*(1.-.38*soot_zone)+.55*gouge_a);
    // Chalky Isengard ash dust trapped inside concave hammer hollows & seam bevels.
    let ash_trap = smoothstep(.18,.72,-peen_a.x+.35*soot_zone-.42*wear)*smoothstep(-.15,.48,age.x);
    let seam_ash = smoothstep(5.8,1.2,edge)*smoothstep(.12,.62,soot_zone+.35*age.x)*(1.-wear);
    let ash = saturate(.46*ash_trap+.64*seam_ash);

    // Deep oiled blackened forged iron (NOT bright satin blue steel).
    let iron = mix(vec3f(.019,.022,.026),vec3f(.058,.027,.014),oxide);
    let darkened = iron*mix(1.,.54,soot_zone);
    let burnish = mix(darkened,vec3f(.23,.23,.215),wear);
    let metal_col = mix(burnish,vec3f(.125,.120,.112),.48*ash);

    // Real 3D normal-mapped saddle-stitching & cracked pebbled leather grain.
    let u_hat = normalize(cross(vec3f(0,1,0),n+vec3f(1e-4,0.,0.)));
    let v_hat = cross(n,u_hat);
    let stitch_u = (fract(chart.x/6.2)-.5)*6.2;
    let d_groove = edge-3.8;
    let groove_env = exp(-d_groove*d_groove/.55)*keep;
    let hole_d = length(vec2f(stitch_u,d_groove));
    let hole = (1.-smoothstep(.36,.78+fp,hole_d))*keep;
    let span = vec2f(max(0.,1.35-abs(stitch_u)),d_groove);
    let thread_d = length(span);
    let thread = (1.-smoothstep(.24,.56+fp,thread_d))*keep;
    let groove_n = (d_groove/.55)*groove_env*v_hat*.42;
    let hole_n = (vec2f(stitch_u,d_groove)/max(.15,hole_d))*hole*.45;
    let thread_n = (-span/max(.12,thread_d))*thread*.55;
    let stitch_grad = groove_n + (hole_n.x*u_hat+hole_n.y*v_hat) + (thread_n.x*u_hat+thread_n.y*v_hat);
    let cord_wear = .42+.52*smoothstep(-.34,.52,age.x+.45*grit.x);
    let edge_rub = (1.-smoothstep(.8,3.2,edge))*(.45+.55*age.x);
    let leather_base = vec3f(.034,.021,.014)*(.78+.38*age.x+.28*pebble.x*keep_fine);
    let leather_worn = mix(leather_base,vec3f(.066,.042,.028),.44*edge_rub);
    let leather_dust = mix(leather_worn,vec3f(.105,.098,.088),.26*groove_env*soot_zone);
    let cord = mix(leather_dust,vec3f(.125,.092,.058)*cord_wear,thread)*(1.-.66*hole-.22*groove_env);

    let metal_n = normalize(n+.115*peen_grad+.042*age.yzw+.082*keep*grit.yzw+.095*gouge_a*scour_a.yzw);
    let leather_n = normalize(n+.055*age.yzw+.11*keep_fine*pebble.yzw+.07*keep*grit.yzw+stitch_grad);
    let final_n = normalize(mix(metal_n,leather_n,chart.z));

    let metal_alpha = clamp(.38+.18*oxide+.14*soot_zone+.20*ash-.24*wear,.15,.74);
    let leather_alpha = clamp(.56+.12*groove_env-.16*edge_rub-.10*thread,.34,.72);
    let alpha = mix(metal_alpha,leather_alpha,chart.z);
    let metal = saturate(.90-.52*oxide-.20*soot_zone-.42*ash+.22*wear)*(1.-chart.z);
    return GorgetFinish(mix(metal_col,cord,chart.z),final_n,alpha,metal);
}
