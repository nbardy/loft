// SPDX-License-Identifier: Apache-2.0
//@import "ravine_rest.wgsl"
//@import "../../stdlib/botany/compound_foliage.wgsl"
//@import "../../stdlib/botany/understory.wgsl"
//@import "../../stdlib/botany/epiphytes.wgsl"
//@import "../../stdlib/botany/cuticle.wgsl"
//@import "../../stdlib/botany/washed_leaf.wgsl"

// Only the legacy instanced draws bind these slots. The procedural root
// reads its own two site arrays here without importing this file.
struct PlantInst { pos_scale:vec4f, fwd_wind:vec4f, up_offset:vec4f }
@group(1) @binding(1) var<storage, read> InstRead: array<PlantInst>;
@group(2) @binding(1) var<storage, read_write> InstWrite: array<PlantInst>;
@group(1) @binding(0) var<storage, read> FloraRead: array<FloraVertex>;
@group(2) @binding(0) var<storage, read_write> FloraWrite: array<FloraVertex>;

// The first nine pairs frame the opening above the falls.
struct Fork { base:vec3f, joint:vec3f, a:vec3f, b:vec3f }
fn fork_at(i:u32) -> Fork {
    let parents = array(16u,17u,18u,19u,20u,21u,4u,6u,9u,0u,1u,2u,3u,5u,7u,8u,10u,11u,12u,13u,14u,15u);
    let tips = array(
        vec3f(-1.201,6.832,-8.2),vec3f(-.619,6.193,-8.0),vec3f(-.024,6.797,-7.8),vec3f(.595,6.612,-8.1),
        // Three alternating tips cross the saddle. Their vines share the moving fork endpoints.
        vec3f(-1.630,7.759,-9.8),vec3f(.51,7.912,-9.9),vec3f(-.083,6.824,-10.2),vec3f(.860,7.843,-10.2),
        vec3f(.92,6.79,-13.5),vec3f(-.13,6.35,-13.38),vec3f(-.56,7.02,-11.86),vec3f(.75,7.87,-12.1),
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
    let r = branch_radius(i);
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
fn branch_radius(i:u32) -> f32 {
    return (.13+.05*rnd(i+17u))*select(1.,.60,i>=2u && i<=5u);
}
fn flex(i:u32) -> f32 { return select(.55,1.,i<9u); }
fn limb(q:u32,c:vec2f) -> FloraVertex {
    let i = q/108u;
    let j = (q/6u)%18u;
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
    let pt = rs_limb_n(ring,ring,q%6u,6u,c);
    let wind = flex(i)*smoothstep(0.,8.,select(f32(stop),7.,lateral && stop==13u));
    let params = vec4f(wind,.84,ring.radius/2.5,1.-smoothstep(0.,.25,ring.arc));
    return rs_pack(pt,ring.axis,rs_pack_tag(14u,i,u32(round(255.*branch_radius(i)))),params);
}

// Each species has its own template count in Flora and instance count in the draw.
// Keep the two offsets distinct. Epiphyte fan triangulations have no quad address.
const RV_EP_VERTS = 32u*EPIPHYTE_VERTICES;
const RV_LITTER = 22u*18u*6u;
const RV_NEAR = RV_LITTER+96u*(WL_VERTICES/6u);
const RV_MID = RV_NEAR+3u*1872u;
const RV_VINE = RV_MID+4u*504u;
const RV_SPRAY = RV_VINE+6u*120u;
const RV_TUFT = RV_SPRAY+12u*25u;
const RV_FEATHER = RV_TUFT+6u*45u;

struct LeafV {
    @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
    @location(2) uv:vec2f, @location(3) attr:vec4f, @location(4) @interpolate(flat) tag:u32,
}

fn run_cell(q:u32,first:u32,size:u32) -> vec2u { return vec2u(first+q/size,q%size); }
fn plant_cell(q:u32) -> vec2u {
    if q<83400u  { return run_cell(q-RV_NEAR,32u,1872u); } // 40 near sword ferns
    if q<155976u { return run_cell(q-83400u,72u,504u); }   // 144 mid ferns
    if q<175176u { return run_cell(q-155976u,216u,120u); } // 160 hanging vines
    if q<189576u { return run_cell(q-175176u,376u,25u); }  // 576 canopy sprays
    if q<227016u { return run_cell(q-189576u,952u,45u); }  // 832 moss colonies
    return run_cell(q-227016u,1784u,68u);                 // 512 trailing shoots
}

fn plant_vertex(i:u32) -> LeafV {
    if i<RV_EP_VERTS {
        let j=i/EPIPHYTE_VERTICES;
        let site=InstRead[j];
        let a=epiphyte_vertex(i%EPIPHYTE_VERTICES,u32(site.up_offset.w),hash_u(431u+j),
                              site.pos_scale.xyz,site.up_offset.xyz,site.pos_scale.w,rav_time());
        let tag=rs_pack_tag(u32(a.kind),j,u32(round(255.*a.age)));
        return LeafV(sun_clip(a.p),a.p,a.n,a.uv,vec4f(0,1,a.tone,0),tag);
    }
    var q=(i-RV_EP_VERTS)/6u; var salt=0u;
    var inst=PlantInst(vec4f(0,0,0,1),vec4f(1,0,0,0),vec4f(0,1,0,0));
    if q>=RV_NEAR {
        let cell=plant_cell(q); inst=InstRead[cell.x];
        q=u32(inst.up_offset.w)+cell.y; salt=(hash_u(cell.x)&65535u)<<8u;
    }
    let row=FloraRead[4u*q+array(0u,1u,2u,0u,2u,3u)[i%6u]];
    let d=inst.fwd_wind.xyz; let y=inst.up_offset.xyz;
    let basis=mat3x3f(d,y,cross(d,y));
    // Explicitly unpack storage float3 before a Metal matrix product.
    let p=inst.pos_scale.xyz+inst.pos_scale.w*(basis*vec3f(row.p.x,row.p.y,row.p.z));
    let attr=unpack4x8unorm(row.attr);
    let b=rs_bent(p,basis*rs_oct_unpack(row.normal_oct),UP,
                  saturate(attr.x+inst.fwd_wind.w),rav_time());
    return LeafV(sun_clip(b.p),b.p,b.n,unpack2x16unorm(row.uv16),attr,row.tag^salt);
}

@vertex fn leaf_shadow_vs(@builtin(vertex_index) i:u32) -> LeafV { return plant_vertex(i); }
@vertex fn leaf_vs(@builtin(vertex_index) i:u32) -> LeafV {
    var leaf=plant_vertex(i);
    let c=rav_camera();
    var shown=leaf.p;
    shown.y=sr_apparent_lift_y(c.eye.y,leaf.p.y,distance(c.eye.xz,leaf.p.xz));
    leaf.clip=rav_project(c,shown);
    return leaf;
}
@vertex fn mirror_leaf_vs(@builtin(vertex_index) i:u32) -> LeafV {
    var leaf=plant_vertex(i);
    leaf.clip=pm_clip(rav_mirror(),leaf.p);
    return leaf;
}

// Only the coarser pinnae need a cutout. The near mesh already has three teeth per side.
fn fern_edge(organ:u32,uv:vec2f,du:vec2f) -> bool {
    if organ!=1u { return false; }
    let aa=max(du.x,3.*du.y);
    let mask=cf_fern_tooth_alpha(uv,1.,CF_FERN_TEETH,3.,aa);
    return mix(mask,1.,smoothstep(.31,.83,aa))<.5;
}
@fragment fn leaf_shadow_fs(i:LeafV) {
    if fern_edge(i.tag&255u,i.uv,fwidth(i.uv)) { discard; }
}

fn leaf_skin(i:LeafV,organ:u32,key:u32,age:f32,du:vec2f,under:bool,world_fp:f32) -> Cuticle {
    let fp=max(du.y,.22*du.x);
    let tone=rnd(key+6u);
    let uv=i.uv;
    switch organ {
        case 0u,1u: {
            let blade=us_fern_tissue(uv,age,tone,fp,under);
            var c=cuticle(blade,uv,0u,age,tone,du,under);
            let forest=mix(vec3f(.038,.066,.022),vec3f(.092,.128,.038),tone);
            // Retain the veins, spore cases and senescent margins in the calibrated pigment.
            c.tissue.albedo=mix(c.tissue.albedo*vec3f(.82,.56,.86),forest,.38);
            c.tissue.transmission*=vec3f(.67,.53,.87);
            return c;
        }
        case 4u,5u: {
            let vine=organ==4u;
            let vein=us_stripe(uv.x-.5,.032,du.x);
            let base=select(vec3f(.028,.050,.021),vec3f(.048,.085,.032),vine);
            let pigment=base*(.72+.48*tone+.27*vein+.14*uv.y);
            let through=.42*exp(-vec3f(7.7,4.15,11.8)*(.29+.10*age+.21*vein));
            return cuticle(UnderstoryLeaf(pigment,through,.48,vein),uv,4u,age,tone,du,under);
        }
        case 6u,7u,8u,9u: {
            // cuticle reconstructs the shield's vein-free pigment from this exact input.
            let blade=epiphyte_leaf(uv,f32(organ),age,i.attr.z,fp);
            var c=cuticle(blade,uv,organ,age,i.attr.z,du,under);
            let jade=mix(vec3f(.026,.056,.028),vec3f(.052,.088,.038),i.attr.z);
            c.tissue.albedo=mix(c.tissue.albedo*vec3f(.59,.46,.83),jade,.36);
            c.tissue.transmission*=vec3f(.72,.57,.93);
            return c;
        }
        case 11u: {
            let tip=i.attr.w;
            let base=mix(vec3f(.025,.044,.014),vec3f(.119,.177,.046),tip)*(.80+.36*tone);
            return Cuticle(UnderstoryLeaf(base,tip*vec3f(.027,.052,.014),.61,0.),vec2f(0),.058*tip);
        }
        case 14u: {
            let g=rs_bark_fibers(uv.x,32.*uv.y,2.5*i.attr.z,age,world_fp,key);
            let bark=vec3f(.092,.056,.031)*(.79+.41*g.z);
            return Cuticle(UnderstoryLeaf(bark,vec3f(0),.80,0.),(1.-i.attr.w)*g.xy,0.);
        }
        case 16u: {
            let umber=vec3f(.116,.060,.021)*mix(vec3f(.56,.48,.38),vec3f(.82,.70,.50),rnd(key+3u));
            let dry=UnderstoryLeaf(umber,vec3f(.029,.013,.004),.76,0.);
            return cuticle(dry,uv,0u,age,tone,du,under);
        }
        case 22u: { return washed_leaf_skin(uv,age,i.attr.z,du,under,i.attr.w); }
        default: { // Rachises and liana
            let color=select(vec3f(.056,.073,.026),vec3f(.052,.030,.016),organ==19u);
            return Cuticle(UnderstoryLeaf(color*(.8+.37*tone),vec3f(0),.62,0.),vec2f(0),0.);
        }
    }
}

fn leaf_radiance(i:LeafV,c:SrCam,mirror:bool) -> vec4f {
    // Establish both tangent directions before the first coverage or water-plane exit.
    let dx=dpdx(i.p); let dy=dpdy(i.p);
    let ux=dpdx(i.uv); let uy=dpdy(i.uv);
    let du=abs(ux)+abs(uy);
    let organ=i.tag&255u;
    if (mirror && i.p.y<0.) || fern_edge(organ,i.uv,du) { discard; }
    let key=(i.tag>>8u)&65535u;
    let age=f32(i.tag>>24u)/255.;
    let v=unit(c.eye-i.p);
    let under=dot(i.n,v)<0.;
    let n=unit(select(i.n,-i.n,under));
    let skin=leaf_skin(i,organ,key,age,du,under,max(length(dx),length(dy)));
    let sign_uv=select(-1.,1.,ux.x*uy.y>=ux.y*uy.x);
    let across=rs_side(n,sign_uv*(dx*uy.y-dy*ux.y));
    let along=rs_side(n,sign_uv*(dy*ux.x-dx*uy.x));
    var rho=skin.tissue.albedo;
    var through=skin.tissue.transmission;
    if organ<=8u {
        if under { rho*=vec3f(1.06,1.04,.86); }
        // Keep Beer transmission and reflectance within the same blue-green gamut.
        rho.b=max(rho.b,rho.g/4.2);
        through.b=max(through.b,through.g/4.2);
    }
    let sample_leaf=CfOrganSample(rho,through,max(.35,skin.tissue.rough),skin.slope,skin.film,.069);
    let normal=cf_organ_normal(sample_leaf,n,across,along);
    let a=cg_sample(Bounce,Opening,Linear,i.p+.02*n,n);
    let b=cg_sample(Bounce,Opening,Linear,i.p-.02*n,-n);
    let vis=rav_vis(i.p,select(n,-n,dot(n,SUN)<0.));
    let front=RS_PI*(gorge_light(a,n)+sandbar_bounce(i.p,n))*i.attr.y;
    let back_l=RS_PI*(gorge_light(b,-n)+sandbar_bounce(i.p,-n))*i.attr.y;
    let rgb=cf_shade_thin_leaf(sample_leaf,normal,v,SUN,SOLAR*vis,front,back_l);
    return vec4f(rgb,distance(c.eye,i.p));
}
@fragment fn leaf_fs(i:LeafV) -> @location(0) vec4f {
    return leaf_radiance(i,rav_camera(),false);
}
@fragment fn mirror_leaf_fs(i:LeafV) -> @location(0) vec4f {
    return leaf_radiance(i,rav_mirror().cam,true);
}
