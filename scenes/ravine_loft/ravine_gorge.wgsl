// SPDX-License-Identifier: Apache-2.0
//@import "ravine_common.wgsl"
//@import "../../stdlib/noise/bcc_field.wgsl"

// Each Rest record is (position, moss cover) followed by (normal, contact AO).
// Spheres share two pole records. The last pair per longitude submits both cap triangles.
struct Chart { first:u32, base:u32, size:vec2u }
struct Record { p:vec4f, n:vec4f }
fn rock_slot(i:u32) -> u32 { // Self-inverse for chart_id. Rocks 4 and 6 both get 40×33.
    return array(0u,1u,2u,3u,4u,6u,5u,7u,8u,9u,10u,11u,12u,13u,14u,15u,16u,17u)[i];
}
fn chart(id:u32) -> Chart {
    if id==0u { return Chart(0,0,vec2u(176,224)); }
    if id<3u { return Chart(39424u+9600u*(id-1u),39825u+9801u*(id-1u),vec2u(120,80)); }
    if id==3u { return Chart(58624,59427,vec2u(64)); }
    if id==4u { return Chart(62720,63652,vec2u(48,32)); }
    if id>=23u { return Chart(78080u+96u*(id-23u),79129u+98u*(id-23u),vec2u(12,9)); }
    let j = rock_slot(id-5u);
    if j<6u { return Chart(64256u+1280u*j,65269u+1282u*j,vec2u(40,33)); }
    return Chart(71936u+512u*(j-6u),72961u+514u*(j-6u),vec2u(32,17));
}
fn chart_id(k:u32,record:bool) -> u32 {
    if k<select(39424u,39825u,record) { return 0u; }
    if k<select(58624u,59427u,record) { return 1u+u32(k>=select(49024u,49626u,record)); }
    if k<select(62720u,63652u,record) { return 3u; }
    if k<select(64256u,65269u,record) { return 4u; }
    if k<select(71936u,72961u,record) { return 5u+rock_slot((k-select(64256u,65269u,record))/select(1280u,1282u,record)); }
    if k<select(78080u,79129u,record) { return 5u+rock_slot(6u+(k-select(71936u,72961u,record))/select(512u,514u,record)); }
    return 23u+(k-select(78080u,79129u,record))/select(96u,98u,record);
}
fn record_at(ch:Chart,ij:vec2u,sphere:bool) -> u32 {
    if !sphere { return ch.base+ij.x+ij.y*(ch.size.x+1u); }
    if ij.y==0u { return ch.base; }
    if ij.y==ch.size.y { return ch.base+1u; }
    return ch.base+2u+(ij.y-1u)*ch.size.x+ij.x%ch.size.x;
}
fn rest_px(k:u32) -> vec2i { return vec2i(i32(2u*(k%256u)),i32(k/256u)); }
fn pos(k:u32) -> vec4f { return textureLoad(Rest,rest_px(k),0); }
fn normal_ao(k:u32) -> vec4f { return textureLoad(Rest,rest_px(k)+vec2i(1,0),0); }
fn vertex_record(id:u32,i:u32) -> u32 {
    let ch = chart(id);
    let q = i/6u-ch.first;
    let ij = vec2u(q%ch.size.x,q/ch.size.x);
    let c = vec2u(quad_uv(i));
    if id<5u { return record_at(ch,ij+c,false); }
    if ij.y+2u<ch.size.y { return record_at(ch,ij+c+vec2u(0,1),true); }
    let bottom = i%6u>=3u;
    if i%3u==0u { return ch.base+u32(bottom); }
    return record_at(ch,vec2u(ij.x+u32((i%3u==1u)==bottom),select(1u,ch.size.y-1u,bottom)),true);
}

const FLOOR_MIN = vec2f(-5,-19);
const FLOOR_SPAN = vec2f(10.5,25.4);
fn bed_uv(xz:vec2f) -> vec2f { return (xz-FLOOR_MIN)/FLOOR_SPAN; }
fn weights(f:vec2f) -> vec3f { return vec3f(1.-max(f.x,f.y),abs(f.x-f.y),min(f.x,f.y)); }
fn support(id:u32,uv:vec2f) -> Record {
    let ch = chart(id);
    let st = saturate(uv)*vec2f(ch.size);
    let ij = min(vec2u(st),ch.size-1u);
    let f = st-vec2f(ij);
    let a = record_at(ch,ij,id>=5u);
    let b = record_at(ch,ij+select(vec2u(0,1),vec2u(1,0),f.x>=f.y),id>=5u);
    let d = record_at(ch,ij+1u,id>=5u);
    let w = weights(f);
    let p = w.x*pos(a)+w.y*pos(b)+w.z*pos(d);
    return Record(p,w.x*normal_ao(a)+w.y*normal_ao(b)+w.z*normal_ao(d));
}
fn floor_site(xz:vec2f) -> vec3f { return support(0u,bed_uv(xz)).p.xyz; }
fn bed_at(xz:vec2f) -> vec3f {
    let st = saturate(bed_uv(xz))*vec2f(176,224);
    let ij = min(vec2u(st),vec2u(175,223));
    let f = st-vec2f(ij);
    let a = ij.x+177u*ij.y;
    let heights = vec3f(pos(a).y,pos(a+select(177u,1u,f.x>=f.y)).y,pos(a+178u).y);
    // The second triangle visits Z before X. Match the meniscus to its plane.
    let slope = heights.yz-heights.xy;
    return vec3f(dot(weights(f),heights),select(slope.yx,slope,f.x>=f.y)*vec2f(176,224)/FLOOR_SPAN);
}

// Fixed centres establish the footprints before the sand is banked.
fn stone(i:u32) -> vec4f {
    let h = unpack4x8unorm(hash_u(893u+i));
    let z = select(-9.8+13.4*h.x,-13.5+16.3*h.x,i>=48u);
    let x = creek(z)+select(1.06+1.62*h.y+.24*sin(.55*z),-1.35+2.8*h.y,i>=48u);
    let r = select(.08+.16*h.z*h.z,.16+.26*h.z,i>=48u);
    return vec4f(x,z,r*(1.15+.33*h.w),r*(.86+.28*h.z));
}
fn beach(xz:vec2f) -> f32 {
    let dx = xz.x-creek(xz.y)+.13*sin(2.8*xz.y);
    return smoothstep(.72,1.65,dx)*(1.-smoothstep(2.35,3.26,dx))*(1.-smoothstep(2.,5.,xz.y));
}
fn bed_node(uv:vec2f) -> vec4f {
    let xz = FLOOR_MIN+FLOOR_SPAN*uv;
    let z = xz.y;
    let dx = xz.x-creek(z);
    let pool = bell((z+15.8)/4.2);
    let u = dx/(1.67+.38*smoothstep(-10.,3.,z)+1.00*pool);
    let shore = smoothstep(.54,1.88,dx);
    let sand = -.33+.60*smoothstep(.78,2.48,dx)+.87*smoothstep(2.47,4.,dx);
    var y = mix(-(1.04+1.52*pool)*bell(u*1.14)+1.33*smoothstep(.71,1.57,-u),sand,shore);
    // Keep a shoulder of exposed sand visible through the bridge over the full dolly.
    let bar = bell((z+13.65)/1.12)*smoothstep(1.36,2.72,dx);
    y += .83*bar+2.8*(1.-smoothstep(-19.,-17.5,z));
    y += (.54*(cw_fbm2(.72*xz)-.49)+.15*(grain3(vec3f(2.7*xz,4))-.5))*(1.-.63*beach(xz));
    var ao = 1.;
    var delta = 0.;
    for(var i=0u;i<90u;i++) {
        var s:vec4f;
        if i<72u { s=stone(i); }
        else { let b=rock(i-72u); s=vec4f(b.xz,b.w*vec2f(1.14,1.03)); }
        if any(abs(xz-s.xy)>1.75*s.zw) { continue; }
        let r = min(s.z,s.w);
        let bank = ri_bank(xz,s.xy,s.zw,vec2f(.09,1));
        let pit = min(.032,.15*r)*(1.-smoothstep(.4,1.,length((xz-s.xy)/s.zw)));
        if abs(bank-pit)>abs(delta) { delta=bank-pit; }
        ao = min(ao,ri_contact_ao(xz,s.xy,s.zw+min(.34,.68*r)));
    }
    return vec4f(xz.x,y+delta,z,ao);
}
fn cobble(i:u32,d:vec3f) -> RsPoint {
    let s = stone(i);
    let st = bed_uv(s.xy)*vec2f(176,224);
    let ij = floor(st);
    let f = fract(st);
    let right = f.x>=f.y;
    // No read from a neighbouring workgroup. Replay the three owning bed nodes exactly.
    let a = bed_node(ij/vec2f(176,224)).xyz;
    let b = bed_node((ij+select(vec2f(0,1),vec2f(1,0),right))/vec2f(176,224)).xyz;
    let c = bed_node((ij+1.)/vec2f(176,224)).xyz;
    let n = unit(cross(c-a,b-a)*select(-1.,1.,right));
    let t = rs_side(n,vec3f(1,0,0));
    let frame3 = mat3x3f(t,n,cross(t,n));
    let span = vec3f(s.z,s.w*(.49+.15*rnd(9u*i)),s.w);
    let seat = mat3x3f(a,b,c)*weights(f);
    let burial = .50+.12*rnd(481u+i);
    let p = seat+(1.-2.*burial)*span.y*n+frame3*(span*d);
    return RsPoint(p,unit(frame3*(d/span)),vec2f(0));
}

fn stratum(p:vec3f,d:vec3f) -> vec3f {
    let phase = dot(p,vec3f(.22,3.35,-.18))+.72*bcc_noise(.95*p,41u).x;
    let seam = 1.-smoothstep(0.,.24,abs(2.*fract(.5*phase)-1.));
    let h_raw = .032*sin(RS_PI*phase)-.058*seam*seam+.058*(.5-wh_ridge_sq_grad(3.55*p).x);
    let h = .075*h_raw*inverseSqrt(.075*.075+h_raw*h_raw);
    return p+d*smoothstep(.02,.36,sqrt(p.y*p.y+.002))*h;
}
fn spine(t:f32) -> vec3f {
    let a = mix(vec3f(1.12,-1.45,-10.66),vec3f(.93,2.58,-10.72),t);
    let b = mix(vec3f(.93,2.58,-10.72),vec3f(1.62,3.20,-11.31),t);
    let c = mix(vec3f(1.62,3.20,-11.31),vec3f(5.44,3.50,-11.46),t);
    return mix(mix(a,b,t),mix(b,c,t),t);
}
fn arch(uv:vec2f) -> vec3f {
    let t = uv.x;
    let d = unit(spine(t+.001)-spine(t-.001));
    let a = RS_TAU*fract(uv.y);
    let side = unit(cross(vec3f(0,0,1),d));
    let n = side*cos(a)+cross(d,side)*sin(a);
    let crag = grain3(vec3f(5.8*t,1.6*cos(a),1.6*sin(a)))-.5;
    let radius = .53+.21*abs(2.*t-1.)+.23*crag+.068*sin(3.*a+8.5*t);
    return stratum(spine(t)+n*radius*vec3f(.91,1.12,1.17),n);
}
fn radial(uv:vec2f) -> vec3f {
    if uv.y<=0. { return UP; }
    if uv.y>=1. { return -UP; }
    return heading(RS_TAU*fract(uv.x))*sin(RS_PI*uv.y)+cos(RS_PI*uv.y)*UP;
}
// The voxel inverse chart needs the same raised shoulder as the mesh.
fn rock_axes(i:u32) -> vec3f { return vec3f(1.16,select(.72,.84,i==6u),1.06); }
fn boulder(i:u32,d:vec3f) -> vec3f {
    let b = rock(i);
    let r = rock_axes(i)*b.w;
    let t = heading(RS_TAU*rnd(i+16u)); let a = dot(t,d);
    // Smooth both the positive cap and the L4 denominator to avoid plane creases.
    let z_raw = 1.31*d.y+.18*a;
    let z_pos = .5*(z_raw+sqrt(z_raw*z_raw+.04));
    let f = vec3f(a+.24*d.y,dot(cross(t,UP),d)-.16*d.y,z_pos);
    let k = sqrt(sqrt(dot(f*f,f*f)+1e-6));
    let k_clamped = .5*(k+.65+sqrt(wh_sq(k-.65)+.008));
    let fractured = mix(1.,1./k_clamped,.73)+.25*(grain3(2.85*d+b.xyz)-.5);
    let y_fade = smoothstep(.02,.36,sqrt(wh_sq(b.y+r.y*d.y)+.002));
    let p = b.xyz+r*d*mix(1.,fractured,.78*y_fade);
    return stratum(p,unit(d/r));
}
fn surface(id:u32,uv:vec2f) -> vec4f {
    let y = -2.+14.*uv.y;
    let z = -19.+25.4*uv.x;
    switch id {
        case 0u: { return bed_node(uv); }
        case 1u,2u: {
            let side = select(-1.,1.,id==2u);
            return vec4f(stratum(vec3f(wall(side,y,z),y,z),vec3f(-side,0,0)),1.);
        }
        case 3u: {
            let x = 12.*uv.x-6.;
            let h = -3.+uv.y*rear_height(x);
            return vec4f(x,h,back(x,h),1.);
        }
        case 4u: { return vec4f(arch(uv),1.); }
        default: { return vec4f(boulder(id-5u,radial(uv)),1.); }
    }
}
fn moss(p:vec3f,n:vec3f,curve:f32,id:u32) -> f32 {
    let wet = .62+.24*exp(-.78*max(p.y,0.))+.18*bell(distance(p,plunge())/2.6);
    let mat = rs_moss_edge(p,n,p.y,.46+.23*n.y,wet,1.);
    let land = smoothstep(.01,.19,p.y)*smoothstep(-.77,-.1,n.y);
    if id==0u { return land*mat.y*(1.-smoothstep(.16,.78,beach(p.xz)+.75*(grain3(4.1*p)-.5))); }
    let retain = .25+.67*smoothstep(-.36,.87,.78*n.y+.51*curve+.80*(mat.w-.5));
    let shelf = id==5u || id==7u || (id==3u && distance(p,LIP)<.98);
    let nap = select(0.,.18,shelf)*smoothstep(-.42,.42,n.y+.67*(mat.w-.5));
    return land*saturate(mix(retain,mat.y,.24)+nap);
}
fn bake_corner(k:u32) -> Record {
    let id = chart_id(k,true);
    let ch = chart(id);
    let index = k-ch.base;
    let j = select(index,max(index,2u)-2u,id>=5u);
    let stride = ch.size.x+u32(id<5u);
    let step_uv = 1./vec2f(ch.size);
    var uv = vec2f(vec2u(j%stride,j/stride+u32(id>=5u)))/vec2f(ch.size);
    let pole = id>=5u && index<2u;
    if pole { uv=vec2f(0,f32(index)); }
    if id>=23u {
        let d = radial(uv);
        let s = cobble(id-23u,d);
        return Record(vec4f(s.p,0.),vec4f(s.n,.63+.37*smoothstep(-.1,.6,d.y)));
    }
    let p = surface(id,uv);
    var n = radial(uv);
    var curve = 0.;
    if !pole {
        let lo = select(max(vec2f(0),uv-step_uv),uv-step_uv,vec2(id>=5u,id==4u));
        let hi = select(min(vec2f(1),uv+step_uv),uv+step_uv,vec2(id>=5u,id==4u));
        let a = surface(id,vec2f(hi.x,uv.y)).xyz; let b = surface(id,vec2f(lo.x,uv.y)).xyz;
        let d = surface(id,vec2f(uv.x,hi.y)).xyz; let e = surface(id,vec2f(uv.x,lo.y)).xyz;
        n = unit(cross(a-b,d-e))*select(1.,-1.,id==0u || id==1u || id==4u);
        curve = clamp(dot(n,a+b+d+e-4.*p.xyz)/max(.04,.28*(distance(a,b)+distance(d,e))),-1.,1.);
    }
    let cover = moss(p.xyz,n,curve,id);
    return Record(vec4f(p.xyz,cover),vec4f(n,p.w));
}

struct SolidV {
    @builtin(position) clip:vec4f, @location(0) p:vec4f, @location(1) n:vec4f,
    @location(2) @interpolate(flat) id:u32,
}
@vertex fn solid_shadow_vs(@builtin(vertex_index) i:u32) -> @builtin(position) vec4f {
    return sun_clip(pos(vertex_record(chart_id(i/6u,false),i)).xyz);
}
@fragment fn depth_fs() {}
@vertex fn solid_vs(@builtin(vertex_index) i:u32) -> SolidV {
    let id = chart_id(i/6u,false);
    let k = vertex_record(id,i);
    let p = pos(k);
    let c = rav_camera();
    var shown = p.xyz;
    shown.y = sr_apparent_lift_y(c.eye.y,p.y,distance(c.eye.xz,p.xz));
    return SolidV(rav_project(c,shown),p,normal_ao(k),id);
}

@fragment fn solid_fs(i:SolidV) -> @location(0) vec4f {
    let c = rav_camera();
    let p = i.p.xyz;
    let n = unit(i.n.xyz);
    let v = unit(c.eye-p);
    let range_m = distance(c.eye,p);
    let fp = hp_footprint(dot(p-c.eye,c.fwd),c.tan_half_fov,f32(frame.size.y),dot(n,v));
    let bed = i.id==0u;
    // Take derivatives before any coverage branch. This cross product is an
    // area in m², small enough to hit unit()'s fallback on sub-mm footprints.
    let n_geo_px = cross(dpdx(p),dpdy(p));
    let area2 = dot(n_geo_px,n_geo_px);
    let facing = select(-1.,1.,dot(n_geo_px,n)>=0.);
    let n_tri = select(n,n_geo_px*(facing*inverseSqrt(max(area2,1e-24))),i.id>=4u && area2>1e-24);
    let g = cg_sample(Bounce,Opening,Linear,p,n);
    var m:HpWorldSample;
    var cover = 0.;
    if i.p.w>.012 {
        m = hp_read_biplanar(Pigment,Relief,Linear,2u,p,n_tri,v,fp,.69);
        // Keep the colony boundary in world space as the page mip changes.
        let colony = .5+.5*bcc_noise(p*4.5,7u).x;
        let tuft = .5*bcc_noise(p*36.,19u).x;
        cover = smoothstep(.28,.73,i.p.w+.62*(colony-.5)+.28*tuft+.16*(n_tri.y-.2));
        m.albedo *= moss_tint(colony+.11*n.y);
    }
    if cover<=.97 {
        // Karst repeats over 512 mm. Scale the footprint with the chart.
        let scale_p = select(2.,1.,bed);
        var base = hp_read_biplanar(Pigment,Relief,Linear,select(0u,3u,bed),
                                    p*scale_p,n_tri,v,fp*scale_p,select(.78,.26,i.id>=23u));
        let micro_fade = 1.-smoothstep(.002,.009,fp);
        if micro_fade>0. && !bed {
            let b1 = bcc_noise(p*42.,11u);
            let b2 = bcc_noise(p*110.,29u);
            let grad = .042*b1.yzw+.022*b2.yzw;
            base.n_shaded = unit(base.n_shaded-micro_fade*(grad-n*dot(n,grad)));
            base.albedo *= 1.+micro_fade*(.20*b1.x+.12*b2.x);
            base.rough = saturate(base.rough-micro_fade*.07*b2.x);
        }
        let t = cover/.97;
        m = HpWorldSample(mix(base.albedo,m.albedo,t),mix(base.ao,m.ao,t),
                          unit(mix(base.n_shaded,m.n_shaded,t)),
                          mix(base.rough,m.rough,t),mix(base.height,m.height,t));
        if bed && p.y<.22 {
            let gravel = ri_pebble3d(p,n,fp,1.-smoothstep(-.14,.22,p.y),m.albedo);
            m.albedo = gravel.albedo;
            m.n_shaded = unit(mix(m.n_shaded,gravel.n_shaded,gravel.cover));
            m.rough = mix(m.rough,gravel.rough,gravel.cover);
        }
        if i.id>=23u { m.albedo *= mix(vec3f(.40,.53,.62),vec3f(1.43,1.32,1.2),rnd(i.id)); }
    }
    var h = p.y;
    if h<.49 { h-=ri_level(Wave,p.xz,ORIGIN,STEP,0.)*(1.-smoothstep(.35,.49,h)); }
    let spray = .48*bell(distance(p,plunge())/2.12)+.63*bell(distance(p,LIP)/1.08);
    var wet = ri_wet_shelf(h,m.height,spray,1.);
    // Feather only the air coat at the moving waterline. Pore wetness is continuous.
    let edge = smoothstep(0.,.025,h);
    wet.y *= edge;
    var l = SUN;
    var entry = p;
    var flux = SOLAR;
    var bias_n = n;
    if h<0. {
        let flat = refract(-SUN,UP,CW_ETA_AIR_TO_WATER);
        // h is negative below water. Backtrack opposite to the descending sun ray.
        let q = p.xz-h*flat.xz/flat.y;
        let f = ri_eval_field(Wave,q,ORIGIN,STEP,0.,0.);
        let wn = unit(vec3f(-f.grad.x,1,-f.grad.y));
        l = -refract(-SUN,wn,CW_ETA_AIR_TO_WATER);
        let sun_leg = max(0.,f.h-p.y)/max(.1,l.y);
        entry = p+sun_leg*l;
        bias_n = UP;
        let transmitted_sun = (1.-f.cover)*(1.-sr_fresnel_water(dot(SUN,wn)));
        flux *= transmitted_sun*exp(-sun_leg*cw_absorption(.85))*max(0.,SUN.y-dot(SUN.xz,f.grad))/max(.1,l.y);
    }
    let vis = rav_vis(entry,bias_n);
    if h<0. && vis>0. { flux *= ri_caustic(Wave,p,n,SUN,ORIGIN,STEP,0.,0.,fp); }
    let material = HpSample(m.albedo,m.ao*i.n.w,vec2f(0),m.rough,m.height);
    let indirect = RS_PI*(gorge_light(g,n)+sandbar_bounce(p,n));
    var edge_match = vec3f(0);
    if wet.y>0. {
        let r_wet = reflect(-v,unit(mix(n,m.n_shaded,.25)));
        let sky_up = smoothstep(-.05,.22,r_wet.y);
        let wet_crown = mix(vec3f(.024,.042,.018),vec3f(.11,.14,.045),saturate(.35+g.opening));
        let wet_env = (wet_crown+.30*g.bounce+SKY*(cg_sky(g,r_wet)*sky_up))*material.ao;
        edge_match = mix(gorge_light(g,UP)*.45,wet_env,edge);
    }
    let rgb = hp_lit(material,m.n_shaded,n,v,l,vis*flux,indirect,edge_match,1.,wet);
    return vec4f(rgb,range_m);
}

// Fine occupancy uses signed distances to the same rest charts. The bridge is a curved
// solid around the sampled spine, so the window transmits sky and rear-bank bounce.
fn bridge_gap(p:vec3f) -> vec2f {
    var t = 0.;
    var best = 1e6;
    var a = spine(0.);
    for(var j=0;j<24;j++) {
        let b = spine(f32(j+1)/24.);
        let s = saturate(dot(p-a,b-a)/max(1e-12,dot(b-a,b-a)));
        let r = distance(p,mix(a,b,s));
        if r<best { best=r; t=(f32(j)+s)/24.; }
        a=b;
    }
    let center = spine(t);
    let d = unit(spine(t+.001)-spine(t-.001));
    let side = unit(cross(vec3f(0,0,1),d));
    let v = unit(p-center);
    let angle = atan2(dot(v,cross(d,side)),dot(v,side)+1e-8);
    let rim = support(4u,vec2f(t,fract(angle/RS_TAU))).p;
    return vec2f(best-distance(rim.xyz,center),rim.w);
}
fn geology(p:vec3f) -> vec4f {
    let bed = support(0u,bed_uv(p.xz)).p;
    let wall_uv = vec2f((p.z+19.)/25.4,(p.y+2.)/14.);
    let east = p.x>creek(p.z);
    let w = support(select(1u,2u,east),wall_uv).p;
    let rear = support(3u,vec2f((p.x+6.)/12.,(p.y+3.)/rear_height(p.x))).p;
    var donor = vec2f(select(p.x-w.x,w.x-p.x,east),w.w);
    let dr = d_rear(p,rear.z);
    if dr<donor.x { donor=vec2f(dr,rear.w); }
    if abs(p.z+11.)<1.7 && p.x>0. && p.y<4.6 {
        let r = bridge_gap(p);
        if r.x<donor.x { donor=r; }
    }
    if p.y<3. {
        for(var i=0u;i<18u;i++) {
            let s = rock(i);
            let d = p-s.xyz;
            if dot(d,d)>wh_sq(1.75*s.w+.2) { continue; }
            let v = unit(d/rock_axes(i));
            let uv = vec2f(fract(atan2(v.z,v.x+1e-8)/RS_TAU),acos(clamp(v.y,-1.,1.))/RS_PI);
            let shell = support(5u+i,uv).p;
            let r = length(d)-distance(s.xyz,shell.xyz);
            if r<donor.x { donor=vec2f(r,shell.w); }
        }
    }
    let sand = p.y-bed.y<donor.x;
    if sand { donor=vec2f(p.y-bed.y,bed.w); }
    if donor.x>=.17 { return vec4f(0); }
    // Filter the same linear pigments over the voxel footprint, including the resting moss mat.
    let st = select(p.xy+p.zy*.7,p.xz,sand);
    let mineral = hp_read(Pigment,Relief,Linear,select(0u,3u,sand),st,CG_PITCH).albedo;
    let mat = hp_read(Pigment,Relief,Linear,2u,st,CG_PITCH).albedo;
    let wet = ri_wet_shelf(p.y,.5,0.,1.);
    let albedo = mix(mineral,mat,donor.y)*(1.-.58*wet.x);
    return vec4f(albedo,1.)*(1.-smoothstep(-.17,.17,donor.x));
}
fn segment(i:u32,j:u32) -> Record {
    let k = 86272u+18u*i+j;
    return Record(pos(k),normal_ao(k));
}
fn canopy_voxel(p:vec3f) -> vec4f {
    var wood = 0.;
    var trans = 1.;
    for(var i=0u;i<22u;i++) {
        if distance(p,segment(i,7u).n.xyz)>3.6 { continue; }
        for(var j=0u;j<18u;j++) {
            let ab = segment(i,j);
            let d = ab.n.xyz-ab.p.xyz;
            let f = saturate(dot(p-ab.p.xyz,d)/max(1e-12,dot(d,d)));
            let r = distance(p,ab.p.xyz+f*d)-mix(ab.p.w,ab.n.w,f);
            wood = max(wood,(1.-smoothstep(-.16,.16,r))*min(1.,7.*ab.p.w));
            if j==12u || j==17u {
                let cluster = (p-ab.n.xyz+UP*.12)/vec3f(1.04,.90,1.06);
                let ap = canopy_aperture(ab.n.xyz);
                trans *= 1.-select(.09,.24,i<9u)*(1.-.90*ap)*(1.-smoothstep(.21,1.18,length(cluster)));
            }
        }
    }
    let green = (1.-wood)*(1.-trans);
    return vec4f(wood*vec3f(.105,.061,.024)+green*vec3f(.059,.123,.022),wood+green);
}
@compute @workgroup_size(8,8,1) fn inject_cs(@builtin(global_invocation_id) id:vec3u) {
    let p = cg_center(cg_unaddr(id.xy,CG_DIMS));
    var vox = geology(p);
    if p.y>3.5 && vox.a<1. { vox+=(1.-vox.a)*canopy_voxel(p); }
    if p.y<LIP.y+.15 && p.y>-.3 {
        let tau = ri_fall_tau(max(0.,LIP.y-p.y),.21);
        let d = p-ri_fall_pos(LIP,fall_vel(),tau);
        let sheet = (1.-smoothstep(.10,.31,abs(d.z)))*(1.-smoothstep(-.14,.14,abs(d.x)/WIDTH-fall_radius(tau)));
        let foam = bell(length((p-plunge())/vec3f(.87,.35,.52)));
        let alpha = max(.48*sheet,.74*foam);
        // The return pass treats linear RGB in excess of opacity as emitted whitewater.
        vox = vec4f(alpha*vec3f(1.33,1.51,1.48),alpha)+(1.-alpha)*vox;
    }
    textureStore(VoxOut,id.xy,vox);
}
