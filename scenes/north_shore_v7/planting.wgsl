// SPDX-License-Identifier: Apache-2.0
//@import "site_common.wgsl"
//@import "../../stdlib/botany/compound_foliage.wgsl"
//@import "../../stdlib/noise/bcc_field.wgsl"
//@import "../../stdlib/botany/understory.wgsl"
//@import "../../stdlib/botany/cuticle.wgsl"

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
    let height = 2.34+1.55*f32(tier)+.93*rnd(key)+select(0.,.76,tree==0u || tree==6u || tree==16u);
    let level = select(min(height/tr.height,.68),.39+.22*f32(tier),tree==5u);
    let v = timber_v(tree,level);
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

// Path 1 reuses the entire last primary ring, including its hexagonal seam.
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
    let r_primary = f.radius*(1.-.42*t)*(1.+.14*flare);
    // The first daughter station is t=.25. Ease across two intervals so its
    // radius still carries half the parent's collar at that station.
    let r_fork1 = mix(.58*f.radius,mix(collar,.008,t),smoothstep(0.,.50,t));
    let r_fork2 = mix(collar,.008,t)*(1.+.25*flare);
    let radius = select(select(r_fork1,r_fork2,branch==2u),r_primary,branch==0u);
    return RsBranchEnd(p,axis,rs_across(RS_Y,axis),radius,join*length(primary)+t*scale);
}
fn limb(q: u32, c: vec2f) -> FloraVertex {
    let f = branch_fork(q/84u);
    let j = (q%84u)/6u;
    let path = u32(j>=6u)+u32(j>=10u);
    let k = j-select(0u,2u+4u*path,path>0u);
    let t_local = (f32(k)+c.y)/select(4.,6.,path==0u);
    let a = station(f,path,k);
    let b = station(f,path,k+1u);
    let pt = rs_limb_n(a,b,q%6u,6u,c);
    let tag = rs_pack_tag(14u,f.key,u32(round(255.*f.radius)));
    let r = mix(a.radius,b.radius,c.y);
    // Shade both sides of the shared primary/daughter ring alike.
    let collar_t = select(t_local,min(t_local,1.-t_local),path==0u);
    let ao = mix(.62,.94,smoothstep(0.,.28,collar_t));
    return rs_pack(pt,mix(a.axis,b.axis,c.y),tag,vec4f(.20*32.*pt.uv.y,ao,clamp(r/.25,0.,1.),0.));
}
// Each row describes one contiguous batch in both the draw and the bank.
// (first drawn quad, first stored quad, first placement, quads per prototype)
// 24 prototypes per family except salal (32). The 60 forks and 38 leaders
// each carry three fans at every graft, in the same order as inject_cs.
const CEDAR=vec4u(46334,46334,0,37);
const REDWOOD=vec4u(176870,47222,3528,25);
const SWORD=vec4u(244670,47822,6240,84);
const SALAL=vec4u(389822,49838,7968,45);
fn batch(q:u32)->vec4u {
    if q<REDWOOD.x { return CEDAR; }
    if q<SWORD.x { return REDWOOD; }
    if q<SALAL.x { return SWORD; }
    return SALAL;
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
        pt=cf_cedar_spray(d,wing,1.,key,k,c);
    } else {
        pt=cf_redwood_bough(d,wing,1.,key,k,c);
    }
    let wind=.155*length(pt.p);
    if k<9u {
        let r=select(mix(.011,.002,pt.uv.y),.006*(1.-.70*pt.uv.y),cedar);
        let axis=select(d-.34*pt.uv.y*RS_Y,d,cedar);
        return stem_tissue(vec3f(0),pt,axis,15u,key,rnd(key+1u),wind,r);
    }
    if cedar && (k-9u)%7u==0u {
        // A flat petiole has half-width = chord/2. Mark it before packing
        // so it remains solid through both the needle mask and the eye clamp.
        return tissue(vec3f(0),pt,d,15u,key,rnd(key+1u),wind,vec2f(0.,1.));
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
    let cells=select(312u,SWORD.w,mid);
    let part=q%cells;
    let stride=select(11u,8u,mid);
    let i=q/(stride*cells);
    let j=(q/cells)%stride;
    var root=Site(vec3f(0),RS_Y);
    if !mid { root=fern_site(i); }
    let key=hash_u(0x8124u+73u*i+131u*j);
    let spent = !mid && (j==10u || (j==9u && i%3u==0u));
    let age = (f32(j)+rnd(key))/f32(stride);
    var yaw = RS_TAU*rnd(i+9u)+2.399963*f32(j);
    // Open the two framing rosettes into fans. Keep the shrine's rachises
    // on the outside of the plinth, including the two sagging oldest blades.
    let turn = (f32((4u*j+2u)%11u)-5.)*.235;
    if i==0u { yaw=turn-.58; }
    if i==2u { yaw=turn+atan2(root.p.z-NS_SHRINE_BASE.z,root.p.x-NS_SHRINE_BASE.x); }
    let a = azimuth(select(yaw+.23*(rnd(key+1u)-.5),0.,mid));
    let d = rs_unit(a-select(0.,.25,spent)*RS_Y);
    let span = .91+.41*rnd(i+11u);
    let l = select(select(span,select(1.08,.67,i==2u),i==0u || i==2u)*(.82+.22*rnd(key+2u)),1.,mid);
    let wing = rs_across(RS_Y,d);
    var pt=cf_sword_frond(d,wing,l,age,key,part,c,mid);
    // Reuse the generator's pinna station. Interpolate the two displaced stem
    // nodes so the terminal curl cannot pull a dry blade away from the rachis.
    let count = select(24u,12u,mid);
    let stem = part<count;
    let rows = f32(count/3u);
    var t = pt.uv.y;
    if !stem {
        let k = (part-count)/select(12u,6u,mid);
        if spent && rnd(key+790u+k)<.26 { return rs_empty_vertex(); }
        t=.061+.87*(f32(k/2u)+.46+.31*rs_hand(k)+.25*rnd(hash_u(key+131u*k)))/(.5*f32(count));
    }
    let u = (floor(t*rows)+vec2f(0,1))/rows;
    let sag = smoothstep(vec2f(.75),vec2f(1),u);
    if spent { pt.p-=.16*l*mix(sag.x*sag.x,sag.y*sag.y,fract(t*rows))*RS_Y; }
    let amplitude = .68*u*(.339+.661*u);
    let wind = mix(amplitude.x,amplitude.y,fract(t*rows))+select(.18*pt.uv.y*pt.uv.y,0.,stem);
    let o = root.p-.002*root.n;
    if stem { return stem_tissue(o,pt,d,18u,key,select(1./255.,1.,spent),wind,l*.0044*(1.-.72*t)); }
    // Organ 1 has a geometric tooth. Only the coarser 2x3 pinnae need the mask.
    return tissue(o,pt,d,select(select(1u,2u,mid),16u,spent),key,age,wind,l*vec2f(.151,.041));
}
fn salal(q:u32,c:vec2f)->FloraVertex {
    let k=q%SALAL.w;
    let key=hash_u(0x9e3779b9u+q/SALAL.w);
    let d=.75*vec3f(.31+.40*rnd(key+1u),.23+.51*rnd(key+2u),0);
    let wing=rs_across(RS_Y,d);
    let l=length(d);
    let arch=4.*(.10+.13*rnd(key))*RS_Y;
    var pt=cf_salal_cane(d,wing,l,key,k,c);
    if k<9u {
        let axis=d+(1.-2.*pt.uv.y)*arch;
        return stem_tissue(vec3f(0),pt,axis,15u,key,rnd(key+7u),.56*length(pt.p),l*mix(.010,.003,pt.uv.y));
    }
    // Scale about the drawn chord so the wider blade stays grafted.
    let j=(k-9u)/6u;
    let base=rs_chord(d+arch,-arch,(f32(j)+.40)/7.1);
    pt.p=base+1.35*(pt.p-base);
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
    var o=bank_site(z,rs_hand(i),.43+1.31*rnd(seed)).p-.018*RS_Y;
    if o.x>.8 && z>=-2.4 && z<=1.2 {
        o=bank_site(z-2.1,1.,2.48+rnd(seed)).p-.018*RS_Y;
    }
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
    let pt=blade_grid(s*v,d,.14+.092*rnd(key+leaf+56u),key,(part-6u)%8u,c);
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
    if i>=32u {
        let z=-.32-2.12*(f32(i-32u)+rnd(key));
        o=bed(vec2f(4.52+1.71*rnd(key+1u),z)).p;
        return vec4f(o-.065*RS_Y,3.2+2.2*rnd(key+2u));
    } else if i>=28u {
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
    // Check the whole spine. An arm rooted outside the lens envelope can
    // still cross the near plane when the parent leans towards the camera.
    let nearest=clamp(dot(NS_CAM2_EYE-p,x),0.,span);
    let d_cam2=distance(p+nearest*x,NS_CAM2_EYE);
    x=rs_unit(x+.57*(1.-smoothstep(.72,2.35,d_cam2))*RS_Y);
    let up=rs_side(x,RS_Y);
    let y=rs_turn(up,cross(x,up),1.22*(rnd(key+8u)-.5));
    // Prune towards the same shaft used by the fork search and light bake.
    let reach=min(gap(p),gap(p+.64*span*x));
    let clear=smoothstep(.65,1.35,d_cam2);
    let max_span=.68+1.4*smoothstep(3.5,4.7,d_cam2);
    let size=min(max_span,span*(.62+.30*rnd(key+6u))*mix(.31,1.,smoothstep(.54,1.65,reach)))*clear;
    return pose(p,x,y,size,wind,first);
}
fn crown(i:u32,cedar:bool)->PlantPose {
    let key=hash_u(1163u+i);
    let first=select(REDWOOD.y+REDWOOD.w*(key%24u),CEDAR.y+CEDAR.w*(key%24u),cedar);
    // Three staggered fans along each support. Keep the first cedar fan in
    // the original row order so inject_cs still samples every host once.
    let local_i=i-select(REDWOOD.z,0u,cedar);
    let hosts=select(904u,1176u,cedar);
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
    } else if clump>=wild+select(80u,72u,fern) {
        // Two staggered uphill rows, 24 fern and 24 salal clumps.
        let rank=clump-wild-select(80u,72u,fern);
        let z=-.22-1.16*(f32(rank%12u)+rnd(bush+1u));
        let x=4.03+1.2*f32(rank/12u)+.96*rnd(bush+2u);
        site=bed(vec2f(x,z));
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
    let first=select(SALAL.y+SALAL.w*cane,SWORD.y+SWORD.w*frond,fern);
    return pose(site.p-.015*site.n,rs_side(normal,azimuth(yaw)),normal,scale,0.,first);
}
fn placing(i:u32)->PlantPose {
    if i<SWORD.z { return crown(i,i<REDWOOD.z); }
    if i<SALAL.z { return undergrowth(i-SWORD.z,true); }
    return undergrowth(i-SALAL.z,false);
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
    if pair<5040u  { return limb(pair,c); }                 // 60 x 14 x 6
    if pair<5724u  { return sapling(pair-5040u,c); }         // 38 x 18
    if pair<33180u { return sword(pair-5724u,c,false); }     // 8 x 11 x 312
    if pair<40764u { return alder(pair-33180u,c); }
    if pair<41556u { return vine(pair-40764u,c); }
    if pair<43476u { return deadfall(pair-41556u,c); }
    if pair<44238u { return litter(pair-43476u,c,false); }
    if pair<45566u { return litter(pair-44238u,c,true); }
    if pair<CEDAR.y { return bloom(pair-45566u,c); }
    if pair<REDWOOD.y { return spray(pair-CEDAR.y,c,true); }
    if pair<SWORD.y { return spray(pair-REDWOOD.y,c,false); }
    if pair<SALAL.y { return sword(pair-SWORD.y,c,true); }
    return salal(pair-SALAL.y,c);
}
