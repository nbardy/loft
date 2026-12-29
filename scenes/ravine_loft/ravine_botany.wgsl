// SPDX-License-Identifier: Apache-2.0
//@import "ravine_gorge.wgsl"

// The first nine pairs frame the opening above the falls.
struct Fork { base:vec3f, joint:vec3f, a:vec3f, b:vec3f }
fn fork_at(i:u32) -> Fork {
    let parents = array(16u,17u,18u,19u,20u,21u,4u,6u,9u,0u,1u,2u,3u,5u,7u,8u,10u,11u,12u,13u,14u,15u);
    let tips = array(
        vec3f(-1.201,6.832,-8.2),vec3f(-.619,6.193,-8.0),vec3f(-.024,6.797,-7.8),vec3f(.595,6.612,-8.1),
        vec3f(-1.630,7.759,-9.8),vec3f(-.680,7.912,-9.9),vec3f(-.083,6.824,-10.2),vec3f(.860,7.843,-10.2),
        vec3f(-1.244,8.017,-12.),vec3f(-.534,7.189,-11.9),vec3f(.110,8.519,-12.3),vec3f(.567,7.867,-12.1),
        vec3f(-2.055,7.380,-7.5),vec3f(-1.671,7.976,-8.9),vec3f(-1.043,8.844,-10.3),vec3f(-.092,8.145,-9.1),
        vec3f(.689,7.828,-8.4),vec3f(1.462,8.425,-9.3));

    let id = parents[i];
    let side = -rs_hand(id);
    var y = 5.7+2.48*rnd(913u+id);
    var z = -14.5+17.5*(f32(id)+.45*rnd(124u+id))/16.;
    var f:Fork;
    if i<9u {
        f.a = part_gap_tip(tips[2u*i]);
        f.b = part_gap_tip(tips[2u*i+1u]);
        let mid = .5*(f.a+f.b);
        z = mid.z;
        y = mid.y-.42;
        f.joint = mid+side*vec3f(.82,0,-.18)+.14*UP;
    }
    // Interpolate the wall on its actual 00→11 split before burying the first ring.
    let g = vec2f((z+19.)/25.4,(y+2.)/14.)*vec2f(120,80);
    let st = fract(g);
    let ij = floor(g);
    let face = 1u+id%2u;
    let a = surface(face,ij/vec2f(120,80)).xyz;
    let b = surface(face,(ij+select(vec2f(0,1),vec2f(1,0),st.x>=st.y))/vec2f(120,80)).xyz;
    let c = surface(face,(ij+1.)/vec2f(120,80)).xyz;
    f.base = mat3x3f(a,b,c)*weights(st)+vec3f(.12*side,0,0);
    if i>=9u {
        f.joint = f.base+vec3f(-side*(1.2+rnd(id+38u)),.26,.96*(rnd(id)-.5));
        f.a = f.joint+vec3f(-.78*side,.35,-.71-.36*rnd(id+5u));
        f.b = f.joint+vec3f(-.91*side,-.24,.57+.33*rnd(id+47u));
    }
    return f;
}
fn bend_span(a:vec3f,b:vec3f,t:f32,phi:f32) -> vec3f {
    if t==0. { return a; }
    if t==1. { return b; }
    let s = RS_PI*t;
    let across = rs_across(UP,unit(b-a));
    return mix(a,b,t)+distance(a,b)*(UP*(.105*sin(s)+.035*sin(3.*s))+.052*across*sin(2.*s+phi)*sin(s));
}
fn branch_segment(s:u32) -> Record {
    let i = s/18u;
    let j = s%18u;
    let f = fork_at(i);
    let r = .13+.05*rnd(i+17u);
    let phase = f32(i)*2.1;
    if j<8u {
        let t = f32(j)/8.;
        return Record(vec4f(bend_span(f.base,f.joint,t,phase),r*(1.-.42*t)),
                      vec4f(bend_span(f.base,f.joint,t+.125,phase),r*(1.-.42*(t+.125))));
    }
    let lateral = j>=13u;
    let end = select(f.a,f.b,lateral);
    let start = select(f.joint,bend_span(f.base,f.joint,.875,phase),lateral);
    let fraction = .50+.10*rnd(i+713u);
    let child = .58*r*sqrt(select(fraction,1.-fraction,lateral));
    let t = f32((j-8u)%5u)/5.;
    let foot = select(mix(child,.008,t),.58*r,!lateral && j==8u);
    return Record(vec4f(bend_span(start,end,t,phase),foot),vec4f(bend_span(start,end,t+.2,phase),mix(child,.008,t+.2)));
}
fn branch_tip(i:u32) -> vec3f { return segment(i/2u,12u+5u*(i%2u)).n.xyz; }
fn flex(i:u32) -> f32 { return select(.55,1.,i<9u); }
fn limb(q:u32,c:vec2f) -> FloraVertex {
    let i = q/72u;
    let j = (q/4u)%18u;
    let lateral = j>=13u;
    let stop = j+u32(c.y);
    var ring:RsBranchEnd;
    // Replay the same transported seam up to each station. The secondary leaves one station early.
    for(var h=0u;h<=stop;h++) {
        if lateral && h>=7u && h<13u { continue; }
        let end = h==18u || (h==13u && !lateral);
        let ab = segment(i,h-u32(end));
        let point = select(ab.p,ab.n,end);
        let d = ab.n.xyz-ab.p.xyz;
        var axis = unit(d);
        if h>0u && !end && h!=13u { axis=unit(axis+ring.axis); }
        if h==0u { ring.seam=rs_side(axis,UP); }
        else {
            let v = cross(ring.axis,axis);
            let w = cross(v,ring.seam);
            ring.seam=rs_side(axis,ring.seam+w+cross(v,w)/max(1e-8,1.+dot(ring.axis,axis)));
            ring.arc+=distance(point.xyz,ring.center);
        }
        ring.center=point.xyz;
        ring.axis=axis;
        ring.radius=point.w;
    }
    let pt = rs_limb(ring,ring,q%4u,c);
    let wind = flex(i)*smoothstep(0.,8.,select(f32(stop),7.,lateral && stop==13u));
    let params = vec4f(wind,.37,ring.radius/2.5,1.-smoothstep(0.,.25,ring.arc));
    return rs_pack(pt,ring.axis,rs_pack_tag(14u,i,u32(round(255.*(.13+.05*rnd(i+17u))))),params);
}

fn plant(pt:RsPoint,root:vec3f,axis:vec3f,organ:u32,key:u32,age:f32,wind:f32,len:f32,width:f32) -> FloraVertex {
    let tag = rs_pack_tag(organ,key,u32(round(255.*saturate(age))));
    let attr = vec4f(wind,.72+.28*smoothstep(0.,.6,pt.uv.y),len/2.5,width);
    return rs_pack(RsPoint(root+pt.p,pt.n,pt.uv),axis,tag,attr);
}
// Keep each spray attached to its fork as the tips move apart.
fn crown(q:u32,c:vec2f) -> FloraVertex {
    let i = q/250u; let k = q/25u%10u; let key = 4096u+192u*i+12u*k;
    let d = unit(heading(RS_TAU*rnd(100u+i)+2.39996323*f32(k))+UP*(-.88+1.73*rnd(key)));
    let pt = rs_bough(d,unit(cross(UP,d)),.59+.43*rnd(key+1u),key,q%25u,c);
    let stem = q%25u<9u;
    return plant(pt,branch_tip(i),d,select(8u,18u,stem),key,select(.47,8./255.,stem),1.,.38,.24);
}

struct LeafV {
    @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f, @location(2) axis:vec3f,
    @location(3) uv:vec2f, @location(4) attr:vec4f, @location(5) @interpolate(flat) tag:u32,
}
// Draw in species runs. Only the first 9284 pairs are already in world space.
fn run_cell(q:u32,first:u32,size:u32) -> vec2u { return vec2u(first+q/size,q%size); }
fn plant_cell(q:u32) -> vec2u {
    if q<73796u  { return run_cell(q-9284u,0u,1008u); }
    if q<129092u { return run_cell(q-73796u,64u,216u); }
    if q<143428u { return run_cell(q-129092u,320u,112u); }
    if q<156388u { return run_cell(q-143428u,448u,90u); }
    if q<170788u { return run_cell(q-156388u,592u,90u); }
    if q<193828u { return run_cell(q-170788u,752u,120u); }
    if q<205028u { return run_cell(q-193828u,944u,25u); }
    if q<213028u { return run_cell(q-205028u,1392u,25u); }
    if q<305188u { return run_cell(q-213028u,1712u,45u); }
    return run_cell(q-305188u,3760u,68u);
}
fn plant_vertex(i:u32) -> LeafV {
    var q=i/6u; var salt=0u;
    var inst=PlantInst(vec4f(0,0,0,1),vec4f(1,0,0,0),vec4f(0,1,0,0));
    if q>=9284u {
        let cell=plant_cell(q); inst=InstRead[cell.x];
        q=u32(inst.up_offset.w)+cell.y; salt=(hash_u(cell.x)&65535u)<<8u;
    }
    let row=FloraRead[4u*q+array(0u,1u,2u,0u,2u,3u)[i%6u]];
    let d=inst.fwd_wind.xyz; let y=inst.up_offset.xyz;
    let basis=mat3x3f(d,y,cross(d,y)); let scale=inst.pos_scale.w;
    // Explicitly unpack storage float3 before a Metal matrix product.
    let p=inst.pos_scale.xyz+scale*(basis*vec3f(row.p.x,row.p.y,row.p.z));
    var attr=unpack4x8unorm(row.attr);
    if (row.tag&255u)!=11u { attr.z*=scale; attr.w*=scale; }
    let b=rs_bent(p,basis*rs_oct_unpack(row.normal_oct),basis*rs_oct_unpack(row.axis_oct),
                  saturate(attr.x+inst.fwd_wind.w),rav_time());
    return LeafV(sun_clip(b.p),b.p,b.n,b.axis,unpack2x16unorm(row.uv16),attr,row.tag^salt);
}
@vertex fn leaf_shadow_vs(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return plant_vertex(i).clip;
}
@vertex fn leaf_vs(@builtin(vertex_index) i:u32) -> LeafV {
    var leaf=plant_vertex(i);
    leaf.clip=rav_project(rav_camera(),leaf.p);
    return leaf;
}
@fragment fn leaf_fs(i:LeafV) -> @location(0) vec4f {
    let c = rav_camera();
    let range_m = distance(c.eye,i.p);
    let v = unit(c.eye-i.p);
    let n = unit(i.n);
    let front = select(n,-n,dot(n,v)<0.);
    let a = cg_sample(Bounce,Opening,Linear,i.p+.02*front,front);
    let b = cg_sample(Bounce,Opening,Linear,i.p-.02*front,-front);
    let vis = rav_vis(i.p,select(n,-n,dot(n,SUN)<0.));
    let fp = hp_footprint(dot(i.p-c.eye,c.fwd),c.tan_half_fov,f32(frame.size.y),dot(n,v));
    let light = GfLight(v,SUN,SOLAR,vis,unit(a.moment),SKY,a.opening,
                        RS_PI*(gorge_light(a,front)+sandbar_bounce(i.p,front)),
                        RS_PI*(gorge_light(b,-front)+sandbar_bounce(i.p,-front)),fp);
    let organ = i.tag&255u; let key = (i.tag>>8u)&65535u; let age = f32(i.tag>>24u)/255.;
    var normal = n; var tint = vec3f(1);
    if organ==14u {
        let g = rs_bark_fibers(i.uv.x,32.*i.uv.y,2.5*i.attr.z,age,fp,key);
        normal = unit(n-(1.-i.attr.w)*(g.x*cross(n,i.axis)+g.y*i.axis));
        tint *= .91+.18*g.z;
    }
    let lit = gf_leaf_light(organ,key,age,i.uv,normal,unit(i.axis),i.attr,light);
    if organ==2u || organ==3u {
        let leaf_h = rnd(key+6u);
        let warm = mix(vec3f(.86,1.04,.78),vec3f(1.16,1.05,.74),saturate(.45*leaf_h+.25*age));
        let vein_rib = 1.-smoothstep(.02,.12,abs(2.*i.uv.x-1.));
        let rough_leaf = mix(.26,.48,.5*vein_rib+.5*i.uv.y);
        let gloss = .14*vis*SOLAR*gf_ggx_spec(normal,v,SUN,rough_leaf,.028);
        return vec4f(lit.rgb*warm+gloss*(1.-.5*vein_rib),range_m);
    }
    if organ==15u {
        let node = 1.-smoothstep(.005,.065,abs(fract(8.*i.uv.y+.5)-.5));
        tint = mix(vec3f(.95,1.28,.58),vec3f(1.42,1.65,.95),node);
    }
    if organ==16u { tint=mix(vec3f(1.26,.94,.66),vec3f(2.24,2.31,1.57),rnd(key+3u)); }
    if organ==11u { tint=moss_tint(grain3(3.73*i.p)+.11*i.axis.y); }
    if organ<11u {
        let gold = saturate(.36*rnd(key+6u)+.16*age+vis*abs(dot(n,SUN))*(.24+.38*i.uv.y));
        tint = mix(vec3f(.77,1.,1.03),vec3f(1.37,1.06,.87),gold);
        if dot(n,v)<0. { tint *= vec3f(1.26,1.16,.64); }
        let sss = pow(saturate(dot(-v,SUN)),3.)*vis*(.25+.75*a.opening);
        tint += vec3f(.65,.72,.16)*sss;
    }
    return vec4f(tint*lit.rgb,range_m);
}
