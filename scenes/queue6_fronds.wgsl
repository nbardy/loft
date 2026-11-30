{{FOLIAGE}}

struct CanopyRow { root_width: vec4f, delta: vec4f, bend: vec4f, across: vec4f }
@group(1) @binding(0) var<storage,read> Canopy: array<CanopyRow>;

const FIRST_LEAF = 14u; // Bough and thirteen shoots precede the leaf rows.
const FIRST_PETIOLE = FIRST_LEAF+78u;
const RESERVOIR = FIRST_PETIOLE+78u;
const VENT_CAP = RESERVOIR+1u;
const CHIMNEY = RESERVOIR+2u;
const FIRST_GUARD = RESERVOIR+3u;
const BAIL = FIRST_GUARD+4u;
const HANGER = BAIL+1u;
const BACKDROP = HANGER+3u;
const LAMP = vec3f(0.23,-0.48,-0.26);
const EYE = vec3f(0,0,1);
const KEY = vec3f(-0.510,0.760,0.403);
const TAU_SCENE = 6.2831853;
struct Specimen {
    @builtin(position) clip:vec4f,
    @location(0) p:vec3f, @location(1) uv:vec2f,
    @location(2) n:vec3f, @location(3) across:vec3f, @location(4) along:vec3f,
    @location(5) @interpolate(flat) organ:u32, @location(6) @interpolate(flat) panel:u32,
}
fn center(r:CanopyRow,t:f32) -> vec3f { return r.root_width.xyz + r.delta.xyz*t + r.bend.xyz*t*(1.0-t); }
fn axis(r:CanopyRow,t:f32) -> vec3f { return normalize(r.delta.xyz+r.bend.xyz*(1.0-2.0*t)); }
fn half_width(r:CanopyRow,t:f32) -> f32 {
    return r.root_width.w * pow(max(0.0,sin(3.14159265*t)),0.74)*(1.15-0.33*t);
}
fn blade_point(r:CanopyRow,uv:vec2f) -> vec3f {
    let t=uv.y; let x=2.0*uv.x-1.0;
    let d=axis(r,t);
    let a0=normalize(r.across.xyz-d*dot(d,r.across.xyz));
    let n0=cross(a0,d);
    let twist=r.across.w*(t-0.32)*r.bend.w;
    let a=a0*cos(twist)+n0*sin(twist);
    let n=cross(a,d);
    let w=half_width(r,t);
    let camber=(0.29+0.18*sin(4.9*t+r.delta.w))*x*x+0.16*x*x*x*sin(8.0*t+5.0*r.delta.w);
    let skew=0.11*sin(4.1*t+4.0*r.delta.w);
    let sweep=0.37*r.across.w*sin(3.14159*t)*sin(3.8*t+r.delta.w);
    return center(r,t)+r.delta.xyz*0.085+w*((x*(1.0+skew*x)+sweep)*a+camber*n);
}
fn tube(at:vec3f,d:vec3f,radius:f32,angle:f32) -> vec3f {
    let frame3=leaf_basis(normalize(d));
    return at + radius*(frame3[0]*cos(angle)+frame3[1]*sin(angle));
}
fn wood_point(id:u32,uv:vec2f) -> vec3f {
    if id<FIRST_LEAF {
        let r=Canopy[id]; let t=uv.y;
        let radius=r.root_width.w*mix(1.0,select(0.095,0.18,id==0u),t)*(1.0+0.055*sin(t*41.0));
        return tube(center(r,t),axis(r,t),radius,TAU_SCENE*uv.x);
    }
    let r=Canopy[id-FIRST_PETIOLE+FIRST_LEAF];
    return tube(r.root_width.xyz+r.delta.xyz*(uv.y*0.085),r.delta.xyz,
        mix(0.0041,0.0025,uv.y),TAU_SCENE*uv.x);
}
// Radial profiles of the rolled brass reservoir, ventilator and glass chimney.
fn profile(part:u32,i:u32) -> vec2f {
    if part==RESERVOIR {
        return array<vec2f,9>(vec2f(0.002,-0.251),vec2f(0.100,-0.251),vec2f(0.114,-0.242),
          vec2f(0.112,-0.231),vec2f(0.105,-0.226),vec2f(0.121,-0.185),
          vec2f(0.113,-0.150),vec2f(0.085,-0.137),vec2f(0.084,-0.117))[i];
    }
    if part==VENT_CAP {
        return array<vec2f,9>(vec2f(0.110,0.120),vec2f(0.133,0.129),vec2f(0.135,0.139),
          vec2f(0.104,0.150),vec2f(0.088,0.172),vec2f(0.074,0.176),
          vec2f(0.066,0.204),vec2f(0.080,0.210),vec2f(0.009,0.224))[i];
    }
    return array<vec2f,9>(vec2f(0.078,-0.131),vec2f(0.092,-0.119),vec2f(0.113,-0.091),
        vec2f(0.120,-0.048),vec2f(0.116,-0.005),vec2f(0.103,0.047),
        vec2f(0.093,0.09),vec2f(0.094,0.119),vec2f(0.098,0.130))[i];
}
fn wire_center(part:u32,t:f32) -> vec3f {
    if part<BAIL {
        let angle=1.5707963*f32(part-FIRST_GUARD)+0.47+0.39*sin(3.14159*t);
        let r=0.103+0.048*sin(3.14159*t);
        return LAMP+vec3f(r*cos(angle),mix(-0.177,0.145,t),r*sin(angle));
    }
    if part==BAIL { // Rolled wire bail arch, anchored to the cap at both ends.
        let a=t*3.14159;
        return LAMP+vec3f(0.141*cos(a),0.141+0.221*sin(a),0.024*cos(a));
    }
    if part==HANGER {
        return mix(LAMP+vec3f(0,0.362,0),center(Canopy[0],0.596),t)+vec3f(-0.032,0,0)*sin(3.14159*t);
    }
    // Crossed wire guards cradle the glass in front of the flame.
    let side=select(-1.0,1.0,part==HANGER+2u);
    let a=mix(-0.70,0.70,t)*side;
    let r=0.097+0.035*sin(3.14159*t);
    return LAMP+vec3f(sin(a)*r,mix(-0.134,0.128,t),cos(a)*r);
}
fn fixture_point(part:u32,uv:vec2f) -> vec3f {
    if part<FIRST_GUARD {
        let k=min(7u,u32(uv.x*8.0));
        let rz=mix(profile(part,k),profile(part,k+1u),uv.x*8.0-f32(k));
        let angle=TAU_SCENE*uv.y;
        return LAMP+vec3f(rz.x*cos(angle),rz.y,rz.x*sin(angle));
    }
    let t=uv.y;
    let d=wire_center(part,t+0.001)-wire_center(part,t-0.001);
    let radius=select(0.0048,0.0032,part>=HANGER);
    return tube(wire_center(part,t),d,radius,TAU_SCENE*uv.x);
}

const PATCH_VERTICES=1536u; // 8 transverse by 32 longitudinal quads
const PANEL_VERTICES=BACKDROP*PATCH_VERTICES+6u;
@vertex fn vs_specimen(@builtin(vertex_index) i:u32) -> Specimen {
    let panel=i/PANEL_VERTICES; let index=i%PANEL_VERTICES; let organ=index/PATCH_VERTICES;
    let corner=array<vec2u,6>(vec2u(0,0),vec2u(1,0),vec2u(1,1),vec2u(0,0),vec2u(1,1),vec2u(0,1))[i%6u];
    let quad=(index%PATCH_VERTICES)/6u;
    var uv=vec2f(vec2u(quad%8u,quad/8u)+corner)/vec2f(8,32);
    var p:vec3f; var a=vec3f(1,0,0); var d=vec3f(0,1,0); var n=EYE;
    if organ==BACKDROP {
        uv=vec2f(corner); p=vec3f(4.0*uv-2.0,-1.8);
    } else if organ>=FIRST_LEAF && organ<FIRST_PETIOLE {
        let r=Canopy[organ];
        p=blade_point(r,uv);
        // Differentiate on the open blade: exactly at the petiole and tip its
        // transverse span collapses. Keep the one-sided endpoint frame finite.
        let at=vec2f(uv.x,clamp(uv.y,0.001,0.999));
        a=normalize(blade_point(r,at+vec2f(0.001,0))-blade_point(r,at-vec2f(0.001,0)));
        d=normalize(blade_point(r,at+vec2f(0,0.0005))-blade_point(r,at-vec2f(0,0.0005)));
        n=normalize(cross(a,d)); a=normalize(cross(d,n));
    } else if organ<RESERVOIR {
        p=wood_point(organ,uv);
    } else { p=fixture_point(organ,uv); }
    let aspect=0.5*f32(frame.size.x)/f32(frame.size.y);
    let screen=vec2f(p.x/(1.02*aspect),p.y/1.02);
    let clip=vec4f(0.5*screen.x+f32(panel)-0.5,screen.y,0.50-0.18*p.z,1);
    return Specimen(clip,p,uv,n,a,d,organ,panel);
}
fn noise2d(q:vec2f) -> f32 {
    let i=vec2i(floor(q)); let f=fract(q); let t=f*f*(3.0-2.0*f);
    var v:array<f32,4>;
    for(var k=0u;k<4u;k++) {
        let p=bitcast<vec2u>(i+vec2i(i32(k&1u),i32(k>>1u)));
        var h=(p.x*1664525u+p.y*1013904223u)^2246822519u;
        h=(h^(h>>16u))*2246822519u;
        v[k]=f32(h>>8u)/16777216.0;
    }
    return mix(mix(v[0],v[1],t.x),mix(v[2],v[3],t.x),t.y);
}
fn sky_hemi(n:vec3f) -> vec3f {
    return mix(vec3f(0.033,0.066,0.047),vec3f(0.26,0.39,0.59),saturate(0.48+0.49*n.y-0.10*n.x));
}
fn background(p:vec2f) -> vec3f {
    let canopy=0.68*noise2d(2.2*p+4.5)+0.25*noise2d(4.2*p)+0.07*noise2d(8.3*p);
    let gap=smoothstep(0.22,0.87,canopy+0.18*p.y+0.06*p.x);
    let dusk=mix(vec3f(0.012,0.024,0.034),vec3f(0.052,0.079,0.116),gap);
    let air=exp(-7.5*distance(p,LAMP.xy));
    return dusk+vec3f(0.23,0.077,0.008)*air;
}
// The vent cap blocks the flame from the overhead branches. Nearby blades
// projecting towards the camera can see the flame through the side glass.
fn lantern_aperture(p:vec3f) -> f32 {
    let q=p-LAMP;
    if q.y<=0.137 {return 1.0;}
    let cap_radius=0.137*length(q.xz)/q.y;
    return mix(0.025,1.0,smoothstep(0.084,0.168,cap_radius));
}
// Angular area of the other blades gives contact AO. A soft ellipse shadow
// looks towards the finite flame; only blockers between tissue and glass count.
fn canopy_visibility(id:u32,p:vec3f,n:vec3f,l:vec3f,dist:f32) -> vec2f {
    var occ=0.0; var visibility=1.0;
    for (var k=FIRST_LEAF;k<FIRST_PETIOLE;k++) {
        if k==id { continue; }
        let r=Canopy[k]; let len=length(r.delta.xyz); let w=r.root_width.w;
        let d=normalize(r.delta.xyz); let a=r.across.xyz; let bn=cross(a,d);
        let offset=center(r,0.5)+0.085*r.delta.xyz-p;
        let d2=dot(offset,offset); let dir=offset*inverseSqrt(max(d2,1e-7));
        let area=0.46*w*len;
        occ+=area/(area+d2)*abs(dot(bn,dir))*(0.25+0.75*saturate(dot(n,dir)));
        let den=dot(l,bn);
        if abs(den)>0.02 {
            let t=dot(offset,bn)/den;
            if t>0.012 && t<dist-0.02 {
                let hit=t*l-offset;
                let et=vec2f(dot(hit,a)/w,dot(hit,d)/(0.46*len));
                visibility*=mix(0.24,1.0,smoothstep(0.68,1.12,length(et)));
            }
        }
    }
    return vec2f(max(0.055,exp(-2.4*occ)),visibility);
}
fn opaque_light(n:vec3f,l:vec3f,color:vec3f,base:vec3f,rough:f32) -> vec3f {
    let nl=dot(n,l); if nl<=0.0 {return vec3f(0);}
    let h=normalize(EYE+l);
    let f=leaf_fresnel(dot(EYE,h));
    return color*nl*((1.0-f)*LEAF_INV_PI*base+f*{{GGX_DV}}(saturate(dot(n,h)),max(n.z,0.0001),nl,rough));
}
fn leaf_color(in:Specimen,front:bool,footprint:f32) -> vec3f {
    let r=Canopy[in.organ]; let uv=in.uv;
    let width_ratio=half_width(r,uv.y)/length(r.delta.xyz);
    let tissue=leaf_blade(uv,width_ratio,footprint);
    let jitter=2.0*r.delta.w-1.0;
    let mat={{MATERIAL}}();
    // Pigment mottling follows mesophyll cells. Warm lamina is exclusively BTDF.
    let mottle=0.88+0.17*noise2d(uv*vec2f(6,10)+r.delta.w)+0.06*noise2d(uv*vec2f(25,38));
    var m=mat;
    let cells=noise2d(uv*vec2f(10,20)+vec2f(6.0*r.delta.w,r.delta.w));
    let edge=smoothstep(0.72,1.0,abs(uv.x*2.0-1.0))+smoothstep(0.82,1.0,uv.y);
    let age=vec3f(1.0+0.19*edge,1.0-0.09*edge,1.0-0.18*edge);
    m.albedo_top*=mottle*age; m.albedo_bottom*=mottle*age;
    m.trans_tint*=vec3f(0.82+0.36*cells,0.81+0.25*cells,0.91)*age;
    m.roughness_top+=0.07*(cells-0.5);
    let n=normalize(in.n);
    var proxy=normalize(vec3f(in.p.x*0.35,0.48+0.60*(in.p.y-0.5),0.80));
    if dot(proxy,n)<0.0 {proxy=-proxy;}
    let s={{SURFACE}}(m,n,normalize(in.across),normalize(in.along),proxy,front,tissue,jitter,EYE);
    let vdir=LAMP-in.p; let dist=length(vdir); let l=vdir/dist;
    let contact=canopy_visibility(in.organ,in.p,select(-n,n,front),l,dist);
    let warm=vec3f(8.6,3.9,0.82)*contact.y*lantern_aperture(in.p)/(0.045+dist*dist);
    let skylight=vec3f(0.53,0.78,1.16)*mix(0.12,1.0,contact.x);
    if in.panel==0u {
        let face=select(-n,n,front); let f=leaf_fresnel(face.z);
        let base=m.albedo_top*(vec3f(1)+jitter*vec3f(0.12,0.08,-0.10));
        return (base*(1.0-f)+f)*sky_hemi(face)*contact.x
            +opaque_light(face,KEY,skylight,base,m.roughness_top)+opaque_light(face,l,warm,base,m.roughness_top);
    }
    let front_sky=sky_hemi(s.n_macro);
    let back_sky=sky_hemi(-s.n_macro)*mix(0.22,1.0,contact.x);
    return {{IBL}}(s,front_sky,back_sky,contact.x)
        +{{DIRECT}}(s,EYE,KEY,skylight)+{{DIRECT}}(s,EYE,l,warm);
}
fn fixture_color(in:Specimen,n:vec3f) -> vec3f {
    let q=in.p-LAMP;
    let f=pow(1.0-saturate(n.z),4.0);
    if in.organ==CHIMNEY {
        // Integrate the apparent wick/flame behind the curved, fluted glass.
        let glass_local=q.xy+0.005*n.xy*sin(36.0*atan2(q.z,q.x));
        let t=saturate((glass_local.y+0.078)/0.161);
        let wick_x=glass_local.x-0.014*t*t+0.005*sin(5.0*t);
        let flame_width=0.003+0.020*pow(max(0.0,sin(3.14159*t)),0.72)*(1.32-0.65*t);
        let flame=(1.0-smoothstep(0.65,1.0,abs(wick_x)/flame_width))*smoothstep(0.0,0.045,t)*(1.0-smoothstep(0.97,1.0,t));
        let d=length(vec2f(glass_local.x,0.83*(glass_local.y+0.034)));
        let inner=vec3f(1.7,0.46,0.043)*exp(-22.0*d)+vec3f(6.5,2.9,0.62)*flame;
        let wick=(1.0-smoothstep(0.037,0.043,abs(q.x)))*(1.0-smoothstep(-0.090,-0.082,q.y));
        let sky_strip=pow(saturate(dot(n,normalize(vec3f(-0.86,0.12,0.48)))),18.0);
        return mix(background(in.p.xy)*0.82+inner,vec3f(0.27,0.11,0.026),wick)
            +sky_hemi(n)*(0.025+0.65*f+0.55*sky_strip);
    }
    let wear=0.75*noise2d(in.p.xy*vec2f(43,27))+0.25*noise2d(in.p.xy*vec2f(140,250));
    let brass=mix(vec3f(0.035,0.030,0.021),vec3f(0.18,0.098,0.038),0.27+0.53*wear);
    let light=normalize(-q);
    let warm=vec3f(1.5,0.75,0.24)*saturate(dot(n,light));
    let sh=pow(saturate(dot(n,normalize(EYE+KEY))),26.0);
    let glint=pow(saturate(dot(n,normalize(EYE+light))),12.0);
    return brass*(sky_hemi(n)+warm+0.6*saturate(dot(n,KEY)))+vec3f(0.50,0.57,0.59)*sh
        +vec3f(1.5,0.76,0.18)*glint+f*vec3f(0.11,0.13,0.14);
}

@fragment fn fs_specimen(in:Specimen,@builtin(front_facing) front:bool) -> @location(0) vec4f {
    let branch_n=normalize(cross(dpdx(in.p),dpdy(in.p)));
    let n=select(-branch_n,branch_n,branch_n.z>0.0);
    let r=Canopy[clamp(in.organ,FIRST_LEAF,FIRST_PETIOLE-1u)];
    let ratio=half_width(r,in.uv.y)/length(r.delta.xyz);
    let footprint=fwidth(leaf_vein_phase(in.uv,ratio));
    let right_panel=u32(in.clip.x)>=frame.size.x/2u;
    if right_panel!=(in.panel==1u) {discard;}
    if in.organ==BACKDROP {return vec4f(background(in.p.xy),1);}
    if in.organ>=FIRST_LEAF && in.organ<FIRST_PETIOLE {
        let margin=0.995-0.034*fract(in.uv.y*27.0+0.5*sign(in.uv.x-0.5))*sin(3.14159*in.uv.y);
        if abs(in.uv.x*2.0-1.0)>margin {discard;}
        return vec4f(leaf_color(in,front,footprint),1);
    }
    if in.organ<RESERVOIR {
        let fibre=noise2d(in.uv*vec2f(29,51));
        let bark=mix(vec3f(0.034,0.031,0.021),vec3f(0.15,0.12,0.070),fibre);
        let l=LAMP-in.p;
        let col=bark*(sky_hemi(n)+saturate(dot(n,KEY))*0.64
            +vec3f(0.81,0.42,0.13)*saturate(dot(n,normalize(l)))/(0.14+dot(l,l)));
        return vec4f(col,1);
    }
    var fixture_n=n;
    if in.organ<=CHIMNEY {
        // The rolled edges retain their creases, the glass and spun brass are
        // round between them. Interpolate the radial normal around the lathe.
        let radial=normalize((in.p-LAMP).xz);
        fixture_n=normalize(vec3f(radial.x*length(n.xz),n.y,radial.y*length(n.xz)));
        if fixture_n.z<0.0 {fixture_n=-fixture_n;}
    }
    return vec4f(fixture_color(in,fixture_n),1);
}
