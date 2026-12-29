// SPDX-License-Identifier: Apache-2.0
//@import "site_common.wgsl"

fn azimuth(a: f32) -> vec3f { return vec3f(cos(a),0,sin(a)); }
fn tissue(o: vec3f, pt: RsPoint, axis: vec3f, organ: u32, seed: u32, age: f32, wind: f32, size: vec2f) -> FloraVertex {
    let params = vec4f(wind,.72+.28*smoothstep(0.,.60,pt.uv.y),size*vec2f(.4,1));
    return rs_pack(RsPoint(o+pt.p,pt.n,pt.uv),axis,rs_pack_tag(organ,seed,u32(round(255.*age))),params);
}
fn stem_tissue(o: vec3f, pt: RsPoint, axis: vec3f, organ: u32, seed: u32, age: f32, wind: f32, r_m: f32) -> FloraVertex {
    // The tube normal is the exact radial even on curled stems. Keep the growth
    // axis perpendicular to it so leaf_vs can widen the tube along that radial.
    let params=vec4f(wind,.72+.28*smoothstep(0.,.60,pt.uv.y),clamp(r_m/.05,0.,1.),0.);
    return rs_pack(RsPoint(o+pt.p,pt.n,pt.uv),rs_side(pt.n,axis),rs_pack_tag(organ,seed,u32(round(255.*age))),params);
}

// Each fork starts inside the triangulated skin. Score *whole* headings, including both
// daughter tips. Pushing individual sprays aside would break their woody connections.
struct Fork { root: vec3f, yaw: f32, span: f32, radius: f32, key: u32 }
fn fork_delta(f: Fork, path: u32) -> vec3f {
    if path==0u { return f.span*(azimuth(f.yaw)+(.26*rnd(f.key+11u)-.08)*RS_Y); }
    let yaw = f.yaw+rs_hand(path)*(.46+.36*rnd(f.key+path+15u));
    return (.66+.78*rnd(f.key+path+9u))*(azimuth(yaw)+(.47*rnd(f.key+path+4u)-.19)*RS_Y);
}
fn branch_fork(i: u32) -> Fork {
    let tree = i%20u;
    let tr = ns_tree(tree);
    let key = hash_u(0x47d52a9u+i);
    let tier = i/20u;
    let height = 2.34+1.55*f32(tier)+.93*rnd(key)+select(0.,.76,tree==0u || tree==6u);
    let level = select(min(height/tr.height,.68),.39+.22*f32(tier),tree==5u);
    let v = (sqrt(.0484+3.12*level)-.22)/1.56;
    let creek = ns_creek_x(tr.base.z);
    let base_yaw = select(RS_PI,0.,tr.base.x<creek);
    let right_upper = tr.base.x>creek && tier>=1u;
    let yaw = select(base_yaw+1.86*(rnd(key+1u)-.5)+.84*rs_hand(tree+tier)*f32(tier),
                     RS_PI*f32((tree+tier)&1u)+2.2*(rnd(key+1u)-.5),right_upper);
    let r = min(.08+.04*rnd(key+2u),.49*tr.radius);
    let span = (1.32+1.19*rnd(key+3u))*clamp(4.2*tr.radius,.58,1.);
    var best: Fork;
    var score = -1.;
    for(var j=0u; j<5u; j++) {
        let a = yaw+rs_hand(j)*.45*f32((j+1u)/2u);
        let skin = timber(tree,vec2f(fract(a/RS_TAU),v));
        let f = Fork(skin.p-1.15*r*rs_unit(skin.n),a,span,r,key);
        let elbow = f.root+fork_delta(f,0u);
        let tips = min(gap(elbow+fork_delta(f,1u)),gap(elbow+fork_delta(f,2u)));
        let clearance = min(min(gap(mix(f.root,elbow,.58)),gap(elbow)),tips);
        if clearance>score { best=f; score=clearance; }
        if score>1.58 { break; }
    }
    return best;
}

// Path 1 reuses the entire last primary ring, including its four-sided seam.
// Path 2 starts one station back, with its collar buried in wood.
fn station(f: Fork, path: u32, k: u32) -> RsBranchEnd {
    let primary = fork_delta(f,0u);
    let continuation = path==1u && k==0u;
    let branch = select(path,0u,continuation);
    let t = select(f32(k)/select(4.,6.,branch==0u),1.,continuation);
    let join = select(select(1.,5./6.,branch==2u),0.,branch==0u);
    let v = fork_delta(f,branch);
    let scale = length(v);
    let origin = f.root+join*primary+select(0.,.058*length(primary),branch==2u)*RS_Y;
    let p = origin+t*v+(.116*scale*sin(RS_PI*t))*RS_Y;
    let primary_end_axis = rs_unit(primary-(.116*length(primary)*RS_PI)*RS_Y);
    let raw_axis = rs_unit(v+(.116*scale*RS_PI*cos(RS_PI*t))*RS_Y);
    let axis = select(raw_axis,rs_unit(mix(primary_end_axis,raw_axis,smoothstep(0.,.35,t))),branch==1u);
    let split = .4+.2*rnd(f.key+24u);
    let collar = .58*f.radius*sqrt(select(split,1.-split,branch==2u));
    let flare = pow(1.-smoothstep(0.,.22,t),2.);
    let r_primary = f.radius*(1.-.42*t)*(1.+.36*flare);
    // The first daughter station is t=.25. Ease across two intervals so its
    // radius still carries half the parent's collar at that station.
    let r_fork1 = mix(.58*f.radius,mix(collar,.008,t),smoothstep(0.,.50,t));
    let r_fork2 = mix(collar,.008,t)*(1.+.25*flare);
    let radius = select(select(r_fork1,r_fork2,branch==2u),r_primary,branch==0u);
    return RsBranchEnd(p,axis,rs_across(RS_Y,axis),radius,join*length(primary)+t*scale);
}
fn limb(q: u32, c: vec2f) -> FloraVertex {
    let f = branch_fork(q/56u);
    let j = (q%56u)/4u;
    let path = u32(j>=6u)+u32(j>=10u);
    let k = j-select(0u,2u+4u*path,path>0u);
    let t_local = (f32(k)+c.y)/select(4.,6.,path==0u);
    let a = station(f,path,k);
    let b = station(f,path,k+1u);
    let pt = rs_limb(a,b,q%4u,c);
    let tag = rs_pack_tag(14u,f.key,u32(round(255.*f.radius)));
    let r = mix(a.radius,b.radius,c.y);
    // Shade both sides of the shared primary/daughter ring alike.
    let collar_t = select(t_local,min(t_local,1.-t_local),path==0u);
    let ao = mix(.36,.86,smoothstep(0.,.28,collar_t));
    return rs_pack(pt,mix(a.axis,b.axis,c.y),tag,vec4f(.20*32.*pt.uv.y,ao,clamp(r/.25,0.,1.),0.));
}
// Each row describes one contiguous batch in both the draw and the bank.
// (first drawn quad, first stored quad, first placement, quads per prototype)
const CEDAR=vec4u(26498,26498,0,37);
const REDWOOD=vec4u(149042,27386,3312,25);
const SWORD=vec4u(213242,27986,5880,36);
const SALAL=vec4u(268538,28850,7416,45);
const TUFT=vec4u(323978,30290,8648,44);
const NEAR_BLADE=1.00;
fn batch(q:u32)->vec4u {
    if q<REDWOOD.x { return CEDAR; }
    if q<SWORD.x { return REDWOOD; }
    if q<SALAL.x { return SWORD; }
    if q<TUFT.x { return SALAL; }
    return TUFT;
}
fn pose(p:vec3f,x:vec3f,y:vec3f,size:f32,wind:f32,first:u32)->PlantPose {
    return PlantPose(vec4f(p,size),vec4f(x,wind),vec4f(y,f32(first)));
}
fn spray(q:u32,c:vec2f,cedar:bool)->FloraVertex {
    let cells=select(25u,37u,cedar);
    let k=q%cells;
    let key=hash_u(17198u+q/cells);
    let d=rs_unit(vec3f(1,.38*rnd(key)-.17,0));
    let wing=rs_across(RS_Y,d);
    var pt:RsPoint;
    if cedar {
        pt=rs_cedar_spray(d,wing,1.,key,k,c);
        if k>=9u {
            let part=(k-9u)%7u;
            if part==0u {
                // Green lateral stems share the needle material. Keep the strip
                // on the midrib so the cutout leaves both ends attached.
                pt.uv.x=.5;
            } else {
                let base=rs_cedar_spray(d,wing,1.,key,k,vec2f(0)).p;
                let delta=pt.p-base;
                let tip=rs_cedar_spray(d,wing,1.,key,k,vec2f(1)).p;
                let axial=pt.uv.y*(tip-base);
                let lateral=delta-axial;
                pt.p=base+1.28*axial+.68*lateral;
            }
        }
    } else {
        pt=rs_bough(d,wing,1.,(key&0xffffffu)|(10u<<24u),k,c);
        if k>=9u {
            let t=.22+.104*f32((k-9u)/2u);
            let base=rs_chord(d,-.17*RS_Y,t);
            pt.p=base+1.05*(pt.p-base);
        }
    }
    let wind=.155*length(pt.p);
    if k<9u {
        let r=select(mix(.011,.002,pt.uv.y),.0072*(1.-.65*pt.uv.y),cedar);
        let axis=select(d-.34*pt.uv.y*RS_Y,d,cedar);
        return stem_tissue(vec3f(0),pt,axis,15u,key,rnd(key+1u),wind,r);
    }
    return tissue(vec3f(0),pt,d,select(10u,9u,cedar),key,rnd(key+1u),wind,vec2f(.17,.049));
}

fn bank_site(z: f32, side: f32, extra: f32) -> Site {
    let x = ns_creek_x(z)+side*(ns_creek_half_width(z)+extra);
    // Clear the two views through the lantern. Short ground cover can reach the waterline.
    let bank = select(x,side*max(side*x,select(2.22,1.56,side>0.)+extra),z> -2.8 && extra>.54);
    return bed(vec2f(bank,z));
}
// Stagger both banks independently, with the broadest fans on the far wall.
fn thicket(i:u32,rows:u32,seed:u32)->Site {
    let side=rs_hand(i);
    let row=(i/2u)%rows;
    let layer=i/(2u*rows);
    let key=hash_u(i+seed);
    let z=3.30-22.85*(f32(row)+.10+.81*rnd(key))/f32(rows);
    let reach=array(.22,1.17,2.65,4.18)[layer]+rnd(key+1u)*select(1.26,.70,layer==0u);
    if z< -16.1 && layer==0u {
        let back=min(z,-18.18-.83*rnd(key+3u));
        return bed(vec2f(ns_creek_x(back)+side*(.18+1.03*rnd(key+2u)),back));
    }
    return bank_site(z,side,reach);
}
fn fern_site(i:u32)->Site {
    switch i {
        case 0u: { return rock(3u,vec2f(.041,.18)); }
        case 1u: { return rock(15u,vec2f(.77,.18)); }
        case 2u: { return rock(0u,vec2f(.07,.27)); }
        case 3u: { return rock(1u,vec2f(.52,.21)); }
        case 4u: { return rock(2u,vec2f(.42,.20)); }
        case 5u,6u: { return timber(20u,vec2f(.024,select(.26,.68,i==6u))); }
        default: { return bank_site(-.81,1.,1.49); }
    }
}
fn sword(q:u32,c:vec2f,mid:bool)->FloraVertex {
    let cells=select(168u,36u,mid);
    let part=q%cells;
    let stride=select(7u,8u,mid);
    let i=q/(stride*cells);
    let j=(q/cells)%stride;
    var root=Site(vec3f(0),RS_Y);
    if !mid { root=fern_site(i); }
    let key=hash_u(0x8124u+73u*i+131u*j);
    let spent = !mid && j==6u;
    let age = (f32(j)+rnd(key))/select(7.,8.,mid);
    var yaw = RS_TAU*rnd(i+9u)+2.399963*f32(j);
    let turn = (f32((3u*j+2u)%7u)-3.)*.36;
    if i==0u { yaw=turn-.58; }
    if i==2u { yaw=turn+.37; }
    let a = azimuth(select(yaw+.23*(rnd(key+1u)-.5),0.,mid));
    let d = rs_unit(a-select(0.,.25,spent)*RS_Y);
    let span = .91+.41*rnd(i+11u);
    let l = select(select(span,select(1.08,.67,i==2u),i==0u || i==2u)*(.82+.22*rnd(key+2u)),1.,mid);
    let wing = rs_across(RS_Y,d);
    // Scale each blade about the actual rachis station. The near grid has
    // six cells per pinna and the folded bank prototype has two.
    var pt: RsPoint;
    if mid {
        pt=rs_mid_frond(d,wing,l,age,key,part,c);
        if part>=12u {
            let base=rs_mid_frond(d,wing,l,age,key,part-(part%2u),vec2f(1,0)).p;
            pt.p=base+select(1.05*NEAR_BLADE,.86,i==2u)*(pt.p-base);
        }
    } else {
        pt=rs_frond(d,wing,l,age,key,part,c);
        if part>=24u {
            let base=rs_frond(d,wing,l,age,key,part-(part%6u),vec2f(1,0)).p;
            pt.p=base+NEAR_BLADE*(pt.p-base);
        }
    }
    // Reuse the generator's pinna station. Interpolate the two displaced stem
    // nodes so the terminal curl cannot pull a dry blade away from the rachis.
    let count = select(24u,12u,mid);
    let stem = part<count;
    let rows = f32(count/3u);
    var t = pt.uv.y;
    if !stem {
        let k = (part-count)/select(6u,2u,mid);
        if spent && rnd(key+790u+k)<.26 { return rs_empty_vertex(); }
        t=.061+.87*(f32(k/2u)+.46+.31*rs_hand(k)+.25*rnd(hash_u(key+131u*k)))/(.5*f32(count));
    }
    let u = (floor(t*rows)+vec2f(0,1))/rows;
    let sag = smoothstep(vec2f(.75),vec2f(1),u);
    if spent { pt.p-=.16*l*mix(sag.x*sag.x,sag.y*sag.y,fract(t*rows))*RS_Y; }
    let amplitude = .68*u*(.339+.661*u);
    let wind = mix(amplitude.x,amplitude.y,fract(t*rows))+select(.18*pt.uv.y*pt.uv.y,0.,stem);
    let o = root.p-.002*root.n;
    if stem { return stem_tissue(o,pt,d,18u,key,select(1./255.,1.,spent),wind,l*.0052*(1.-.72*t)); }
    return tissue(o,pt,d,select(1u,16u,spent),key,age,wind,l*vec2f(.151,.041));
}
fn salal(q:u32,c:vec2f)->FloraVertex {
    let k=q%45u;
    let key=hash_u(0x9e3779b9u+q/45u);
    let d=vec3f(.31+.40*rnd(key+1u),.23+.51*rnd(key+2u),0);
    let wing=rs_across(RS_Y,d);
    let l=length(d);
    let arch=4.*(.10+.13*rnd(key))*RS_Y;
    if k<9u {
        let pt=rs_salal_cane(d,wing,l,key,k,c);
        let axis=d+(1.-2.*pt.uv.y)*arch;
        return stem_tissue(vec3f(0),pt,axis,15u,key,rnd(key+7u),.56*length(pt.p),l*mix(.011,.0032,pt.uv.y));
    }
    // Six rounded blades, each with three longitudinal spans and a fixed petiole.
    let j=(k-9u)/6u;
    let v=(f32(((k-9u)%6u)/2u)+c.y)/3.;
    var pt=rs_salal_cane(d,wing,l,key,9u+4u*j+(k-9u)%2u,vec2f(c.x,2.*v));
    let base=rs_chord(d+arch,-arch,(f32(j)+.40)/7.1);
    pt.p=base+select(.98*NEAR_BLADE,.87,q/45u>=16u)*(pt.p-base);
    return tissue(vec3f(0),pt,d,4u,key,rnd(key+7u),.56*length(pt.p),vec2f(.17,.108));
}

// Alder and vine leaves start at the sampled arm or petiole, in its own growth frame.
fn blade_grid(o: vec3f, d: vec3f, l: f32, key: u32, part: u32, c: vec2f) -> RsPoint {
    let b = rs_across(RS_Y,d);
    let blade = RsBlade(o,o+l*d,b,cross(d,b),l,.32*l);
    let uv = (vec2f(vec2u(part%2u,part/2u))+c)/vec2f(2,4);
    return rs_grid(blade,4u,vec2f(.24,.85*(rnd(key)-.5)),key,uv,4.);
}
fn alder(q: u32, c: vec2f) -> FloraVertex {
    let i=q/316u;
    let k=q%316u;
    let seed=hash_u(i+593u);
    let z=-1.31-.76*(f32(i)+rnd(seed));
    let o=bank_site(z,rs_hand(i),.43+1.31*rnd(seed)).p-.018*RS_Y;
    let axis=(1.23+.95*rnd(seed+3u))*RS_Y+.31*azimuth(RS_TAU*rnd(seed+4u));
    if k<12u {
        let t=.25*(f32(k/3u)+c.y);
        let r=.019-.014*t;
        let pt=rs_tube(t*axis,axis,vec3f(1,0,0),r,t,k,c);
        return stem_tissue(o,pt,axis,15u,seed,.02,.31*t,r);
    }
    let j=(k-12u)/38u;
    let part=(k-12u)%38u;
    let key=hash_u(seed+j);
    let t=.26+.10*f32(j);
    let arm=azimuth(2.4*f32(j)+5.*rnd(seed));
    let v=(.24+.34*rnd(key))*(arm+.38*RS_Y);
    let wing=cross(RS_Y,arm);
    let root=o+t*axis;
    if part<6u {
        let s=.5*(f32(part/3u)+c.y);
        let r=.011-.007*s;
        let pt=rs_tube(v*s,v,wing,r,s,part,c);
        return stem_tissue(root,pt,v,15u,key,.01,.31*t+.19*s,r);
    }
    let leaf=(part-6u)/8u;
    let s=.24+.245*f32(leaf);
    let d=rs_unit(.62*arm+rs_hand(leaf)*wing+(.50-rnd(key+leaf))*RS_Y);
    let scale=mix(NEAR_BLADE,1.,smoothstep(6.,11.,-z));
    let pt=blade_grid(s*v,d,scale*(.14+.092*rnd(key+leaf+56u)),key,(part-6u)%8u,c);
    return tissue(root,pt,d,8u,key+leaf,.3,.31*t+.19*s+.1*pt.uv.y,vec2f(.17,.10));
}
fn vine(q: u32, c: vec2f) -> FloraVertex {
    let i=q/66u;
    let k=q%66u;
    let key=hash_u(73u+i);
    let host=station(branch_fork(i+2u),2u,2u);
    let l=.82+.78*rnd(key);
    let j=(max(k,24u)-24u)/7u;
    let t=select(f32(j+1u),f32(k/3u)+c.y,k<24u)*.125;
    let p=vec3f(.075*sin(5.*t),-l*t,.058*(cos(4.*t)-1.));
    let wind=.20*host.arc+.24*t;
    if k<24u {
        let a=vec3f(.375*cos(5.*t),-l,-.232*sin(4.*t));
        let r=.0075-.0038*t;
        return stem_tissue(host.center,rs_tube(p,a,vec3f(1,0,0),r,t,k,c),a,19u,key,.01,wind,r);
    }
    let d=azimuth(RS_TAU*rnd(key+21u)+3.55*f32(j));
    let stem=.035*d-.012*RS_Y;
    let part=(k-24u)%7u;
    if part<3u {
        let r=.0035;
        let pt=rs_tube(p+c.y*stem,stem,RS_Y,r,c.y,part,c);
        return stem_tissue(host.center,pt,stem,18u,key,7./255.,wind,r);
    }
    let pt=blade_grid(p+stem,rs_unit(d-.62*RS_Y),.061+.055*rnd(key+j),key+j,part-3u,vec2f(c.x,2.*c.y+f32((part-3u)/2u)));
    return tissue(host.center,pt,d,7u,key+j,.42,wind+.07*pt.uv.y,vec2f(.09,.054));
}

// A shade-tolerant second storey reaches down to the duff. Its lower sprays are
// longer, and each whorl is rooted at the interpolated centre of a leader ring.
fn leader(i:u32)->vec4f {
    let key=hash_u(i+873u);
    var o:vec3f;
    if i>=28u {
        o=bed(vec2f(-3.21+1.83*f32(i-28u),-18.6-.84*rnd(key))).p;
    } else if i>=18u && i<26u && (i&1u)==0u {
        // Four existing leaders screen the upper bank, one per depth band.
        let z=-1.5-10.5*(f32((i-18u)/2u)+rnd(key))*.25;
        let extra=2.8+2.1*rnd(key+1u);
        o=bed(vec2f(1.8+extra,z)).p;
    } else {
        let z=1.6-1.34*(f32(i/2u)+rnd(key));
        o=bank_site(z,rs_hand(i),1.52+2.73*rnd(key+1u)).p;
    }
    return vec4f(o-.065*RS_Y,2.38+2.26*rnd(key+2u));
}
fn sapling(q:u32,c:vec2f)->FloraVertex {
    let i=q/18u;
    let l=leader(i);
    let u=(f32((q%18u)/3u)+c.y)/6.;
    let r=.056-.050*u;
    let pt=rs_tube(l.w*u*RS_Y,RS_Y,vec3f(1,0,0),r,u,q,c);
    return stem_tissue(l.xyz,pt,RS_Y,15u,i,.5,.29*u,r);
}
fn hanging_spray(p:vec3f,yaw:f32,span:f32,wind:f32,first:u32,key:u32)->PlantPose {
    var x=rs_unit(azimuth(yaw)+(.11-.45*rnd(key+7u))*RS_Y);
    let d_cam2=min(distance(p,NS_CAM2_EYE),distance(p+.5*span*x,NS_CAM2_EYE));
    if d_cam2<1.25 { x=rs_unit(x+.28*RS_Y); }
    let up=rs_side(x,RS_Y);
    let y=rs_turn(up,cross(x,up),1.22*(rnd(key+8u)-.5));
    // Prune towards the same shaft used by the fork search and light bake.
    let reach=min(gap(p),gap(p+.64*span*x));
    let clear=smoothstep(.65,1.35,d_cam2);
    let size=span*(.62+.30*rnd(key+6u))*mix(.31,1.,smoothstep(.54,1.65,reach))*clear;
    return pose(p,x,y,size,wind,first);
}
fn crown(i:u32,cedar:bool)->PlantPose {
    let key=hash_u(1163u+i);
    let first=select(REDWOOD.y+25u*(key%24u),CEDAR.y+37u*(key%24u),cedar);
    // Three staggered fans along each support. Keep the first cedar fan in
    // the original row order so inject_cs still samples every host once.
    let local_i=i-select(REDWOOD.z,0u,cedar);
    let hosts=select(856u,1104u,cedar);
    let j=local_i%hosts;
    let fan=local_i/hosts;
    let sweep=select(rs_hand(fan)*(.48+.31*rnd(key+5u)),0.,fan==0u);
    let count=select(10u,12u,cedar);
    let tree=j/count;
    if tree>=60u {
        let local=j-60u*count;
        let per=select(8u,12u,cedar);
        let id=local/per;
        let l=leader(id);
        let h=.12+.86*(f32(local%per)+rnd(key+3u))/f32(per);
        let yaw=2.39996*f32(local%per)+RS_TAU*rnd(id)+select(1.74,0.,cedar)+sweep;
        let size=(1.46-.93*h)*(.83+.52*rnd(key+1u));
        return hanging_spray(l.xyz+h*l.w*RS_Y,yaw,size,.29*h,first,key);
    }
    let f=branch_fork(tree);
    let k=j%count;
    let main=k<4u;
    let path=select(1u+(k%2u),0u,main);
    let ring=select(1u+(max(k,4u)-4u)/2u,1u+k,main);
    let host=station(f,path,ring);
    let prev=station(f,path,ring-1u);
    let offset=f32(fan)*(.26+.14*rnd(key+3u));
    let root=mix(host.center,prev.center,offset);
    let wind=.20*mix(host.arc,prev.arc,offset);
    let side=rs_hand(k+u32(!cedar)+tree);
    let turn=select(.44,1.02,main)+.64*rnd(key+2u)+sweep;
    let yaw=atan2(host.axis.z,host.axis.x)+side*turn;
    let size=(.93+.73*rnd(key+1u))*(1.+.22*smoothstep(2.,10.,-host.center.z));
    return hanging_spray(root,yaw,size,wind,first,key);
}
// Fill the bench below the redwood, the forward shoulder of the tall rock
// behind the firebox, then the near rock gardens and the bank upstream.
fn bank_patch(i:u32,key:u32)->Site {
    let jitter=vec2f(rnd(key+3u),rnd(key+4u));
    if i<32u {
        let uv=(vec2f(vec2u(i%8u,i/8u))+jitter)/vec2f(8,4);
        return bed(vec2f(2.03,-.67)+uv*vec2f(1.84,1.16));
    }
    if i<42u {
        let uv=(vec2f(vec2u((i-32u)%5u,(i-32u)/5u))+jitter)/vec2f(5,2);
        return rock(16u,vec2f(.16,.14)+uv*vec2f(.25,.17));
    }
    if i<56u {
        let id=array(3u,1u,15u,3u,1u,6u,7u)[(i-42u)%7u];
        let u=select(.31,.085,id==3u || id==15u || id==6u);
        return rock(id,vec2f(fract(u+.34*(jitter.x-.5)),.11+.16*jitter.y));
    }
    let z=-1.07-.68*(f32((i-56u)%8u)+jitter.y);
    return bank_site(z,1.,1.45+1.35*(f32((i-56u)/8u)+jitter.x));
}
fn undergrowth(i:u32,fern:bool)->PlantPose {
    let stride=select(7u,8u,fern);
    let clump=i/stride;
    let j=i%stride;
    let key=hash_u(i+9031u);
    let bush=hash_u(clump+select(37u,581u,fern));
    let wild=select(96u,120u,fern);
    var site:Site;
    var spread=select(1.28+.78*rnd(bush),.97+.67*rnd(bush),fern);
    if clump<wild {
        site=thicket(clump,select(12u,15u,fern),bush);
    } else {
        let index=clump-wild;
        site=bank_patch(index,bush);
        let low=index>=32u && index<56u;
        spread*=select(.61+.28*rnd(bush+2u),.30+.22*rnd(bush+2u),low);
    }
    let yaw=RS_TAU*rnd(bush+1u)+2.399963*f32(j)+.29*rnd(key+1u);
    let normal=rs_unit(mix(RS_Y,site.n,.28));
    let scale=spread*(.84+.29*rnd(key+2u))*mix(.76,1.,smoothstep(.85,2.,distance(site.p.xz,NS_SHRINE_BASE.xz)));
    let near=site.p.z> -6.4;
    let cane=key%16u+select(16u,0u,near);
    let frond=j+8u*select(2u,key%2u,near);
    let first=select(SALAL.y+45u*cane,SWORD.y+36u*frond,fern);
    return pose(site.p-.015*site.n,rs_side(normal,azimuth(yaw)),normal,scale,0.,first);
}
fn moss_pose(i:u32)->PlantPose {
    let key=hash_u(0xdf95u+i);
    let fringe=i>=1408u;
    let on_log=!fringe && i%5u==0u;
    var id=array(0u,3u,1u,0u,2u,15u,3u,0u,7u,1u,5u,6u,8u,9u,16u,12u)[i%16u];
    if fringe { id=array(0u,1u,0u,3u,0u,15u)[i%6u]; }
    var best=Site(vec3f(0),RS_Y);
    var score=0.;
    for(var j=0u;j<7u;j++) {
        let u=rnd(key+3u*j);
        let v=rnd(key+3u*j+1u);
        var site:Site;
        if on_log { site=timber(20u,vec2f(fract(.41*(u-.5)),.02+.96*v)); }
        else if fringe {
            let face=select(.28,.08,id==3u || id==15u);
            site=rock(id,vec2f(fract(face+.54*(u-.5)),.18+.22*v));
        } else { site=rock(id,vec2f(u,.09+.34*v)); }
        if distance(site.p.xz,NS_SHRINE_BASE.xz)<.43 { continue; }
        let h=habitat(site.p,site.n,select(1.,.96,on_log));
        if h<.11 { continue; }
        let rim=1.-abs(dot(site.n,rs_unit(vec3f(-1.28,1.76,5.45)-site.p)));
        let weight=h*(.4+1.65*rim)+.59*h*(1.-h);
        if weight>score { best=site; score=weight; }
    }
    let x=rs_side(best.n,azimuth(RS_TAU*rnd(key+32u)));
    let size=select(0.,.78+.68*rnd(key+43u),score>0.);
    return pose(best.p-.0016*best.n,x,best.n,size,0.,TUFT.y+44u*(key%32u));
}
fn tuft(q:u32,c:vec2f)->FloraVertex {
    let k=q%44u;
    let key=hash_u(q/44u*13u+min(k/9u,3u));
    let d=azimuth(RS_TAU*rnd(key));
    var pt:RsPoint;
    var l=.019+.017*rnd(key+6u);
    if k>=27u {
        l=.045+.038*rnd(key);
        pt=rs_shoot(RS_Y,azimuth(RS_TAU*rnd(key+2u)),l,key,k-27u,c);
    } else { pt=rs_moss_leafy(RS_Y,d,l,.56,key,k%9u,c); }
    let tip=saturate(pt.p.y/l);
    return rs_pack(pt,RS_Y,rs_pack_tag(11u,key,0u),vec4f(.019*tip,.81,.70,tip));
}
fn placing(i:u32)->PlantPose {
    if i<SWORD.z { return crown(i,i<REDWOOD.z); }
    if i<SALAL.z { return undergrowth(i-SWORD.z,true); }
    if i<TUFT.z { return undergrowth(i-SALAL.z,false); }
    return moss_pose(i-TUFT.z);
}
fn deadfall(q:u32,c:vec2f)->FloraVertex {
    let i=q/24u;
    let key=hash_u(i+736u);
    let o=thicket(i,10u,206u).p;
    let dir=azimuth(RS_TAU*rnd(key));
    let t=(f32((q%24u)/3u)+c.y)/8.;
    let l=.62+1.42*rnd(key+1u);
    let xz=o.xz+l*(t*dir.xz+.094*sin(t*4.)*vec2f(dir.z,-dir.x));
    let s=bed(xz);
    let r=(.023+.036*rnd(key+2u))*(1.-.81*t);
    let axis=rs_side(s.n,dir);
    let pt=rs_tube(s.p+.43*r*s.n,axis,s.n,r,t,q,c);
    return stem_tissue(vec3f(0),pt,axis,15u,key,.93,0.,r);
}
fn litter(q: u32, c: vec2f, curled: bool) -> FloraVertex {
    let cells = select(6u,8u,curled);
    let i = q/cells;
    let part = q%cells;
    let key = hash_u(i+select(912u,231u,curled));
    let o = bank_site(4.48-9.7*rnd(key),rs_hand(i),.09+1.32*rnd(key+1u)).p;
    let d = azimuth(RS_TAU*rnd(key+2u));
    let l = .075+.12*rnd(key+3u);
    var pt: RsPoint;
    if curled {
        let uv = (vec2f(vec2u(part%2u,part/2u))+c)/vec2f(2,4);
        pt=rs_curled_leaf(RS_Y,d,l,key,uv);
    } else {
        let t=.5*(f32(part/3u)+c.y);
        let p=l*(t*d+.09*sin(RS_PI*t)*cross(RS_Y,d))+.0025*RS_Y;
        pt=rs_tube(p,d,RS_Y,.0045-.0013*t,t,part,c);
    }
    let floor_pt = bed(o.xz+pt.p.xz);
    if o.y<ns_water_mean_y(o.z) { return rs_empty_vertex(); }
    pt.p=pt.p.y*RS_Y;
    pt.n=rs_unit(pt.n+pt.n.y*(floor_pt.n-RS_Y));
    return tissue(floor_pt.p,pt,d,16u,key,1.,0.,vec2f(l,.05));
}
fn bloom(q: u32, c: vec2f) -> FloraVertex {
    let i=q/16u;
    let cell=q%16u;
    let key=hash_u(i+2072u);
    let patch_id=hash_u(i/3u+42u);
    let site=bank_site(-3.64+7.6*rnd(patch_id)+.21*rnd(key),rs_hand(i/3u),.57+1.17*rnd(patch_id+1u)+.13*rnd(key+1u));
    let axis=rs_unit(RS_Y+.34*azimuth(RS_TAU*rnd(key+11u)));
    let tip=(.087+.14*rnd(key+7u))*axis;
    if cell<6u {
        let t=.5*(f32(cell/3u)+c.y);
        let r=.0035;
        let pt=rs_tube(t*tip,axis,vec3f(1,0,0),r,t,cell,c);
        return stem_tissue(site.p,pt,axis,18u,key,4./255.,.16*t,r);
    }
    let d=rs_side(axis,azimuth(RS_TAU*(rnd(key)+.2*f32((cell-6u)/2u))));
    let l=.016+.017*rnd(key+63u);
    let b=RsBlade(tip,tip+l*(d+.42*axis),cross(axis,d),axis,l,.48*l);
    return tissue(site.p,rs_fold(b,cell%2u,rs_corner(c)),d,17u,key,.36,.16,vec2f(l,l));
}
fn plant(pair:u32,c:vec2f)->FloraVertex {
    if pair<3360u { return limb(pair,c); }
    if pair<3936u { return sapling(pair-3360u,c); }
    if pair<13344u { return sword(pair-3936u,c,false); }
    if pair<20928u { return alder(pair-13344u,c); }
    if pair<21720u { return vine(pair-20928u,c); }
    if pair<23640u { return deadfall(pair-21720u,c); }
    if pair<24402u { return litter(pair-23640u,c,false); }
    if pair<25730u { return litter(pair-24402u,c,true); }
    if pair<CEDAR.y { return bloom(pair-25730u,c); }
    if pair<REDWOOD.y { return spray(pair-CEDAR.y,c,true); }
    if pair<SWORD.y { return spray(pair-REDWOOD.y,c,false); }
    if pair<SALAL.y { return sword(pair-SWORD.y,c,true); }
    if pair<TUFT.y { return salal(pair-SALAL.y,c); }
    return tuft(pair-TUFT.y,c);
}
