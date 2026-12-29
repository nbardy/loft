// SPDX-License-Identifier: Apache-2.0
//@import "site_common.wgsl"
//@import "../../stdlib/botany/understory.wgsl"

struct BryoSite { pos_size:vec4f, n_tone:vec4f }
@group(1) @binding(3) var<storage,read> BryoRead:array<BryoSite>;
@group(2) @binding(3) var<storage,read_write> BryoOut:array<BryoSite>;

const BRYO_STARS=1280u;
const BRYO_SHOOTS=1024u;
const BRYO_FIBRES=1792u;
const BRYO_SHOOT_V0=BRYO_STARS*US_STAR_VERTICES;
const BRYO_FIBRE_V0=BRYO_SHOOT_V0+BRYO_SHOOTS*US_BRYOPHYTE_VERTICES;

// Return the Rest chart and host index. All stars live on the six hero rocks.
// Shoots and fibres also share the log, the two creek-facing buttresses and
// 160 short colonies in plinth joints (120) and beside the roof hips (40).
fn bryo_host(slot:u32)->vec2u {
    var rank=slot;
    if slot>=BRYO_STARS {
        let fibre=slot>=BRYO_STARS+BRYO_SHOOTS;
        let i=slot-BRYO_STARS-select(0u,BRYO_SHOOTS,fibre);
        let mid_start=select(512u,1024u,fibre);
        let log_start=mid_start+select(160u,192u,fibre);
        let tree_start=log_start+select(160u,224u,fibre);
        let stone_start=tree_start+select(128u,256u,fibre);
        if i>=stone_start { return vec2u(select(7u,8u,i%4u==3u),0u); }
        if i>=tree_start { return vec2u(4u,select(0u,6u,i%2u==1u)); }
        if i>=log_start { return vec2u(6u,0u); }
        if i>=mid_start {
            // Omit submerged rocks 4 and 11 and favour the upstream shoulders.
            let mid=array(1u,2u,3u,4u,1u,2u,3u,5u,1u,2u,3u,6u,8u,9u,10u,11u);
            return vec2u(2u,mid[i%16u]);
        }
        rank=i*BRYO_STARS/mid_start;
    }
    if rank<320u { return vec2u(1u,0u); }
    if rank<704u { return vec2u(1u,1u); }
    if rank<896u { return vec2u(1u,2u); }
    if rank<1152u { return vec2u(1u,3u); }
    return vec2u(1u,4u+slot%2u);
}

// Interpolate the actual drawn triangle, including the 00–11 diagonal. A
// smooth analytical rock or trunk would leave these millimetre roots airborne.
fn bryo_candidate(host:vec2u,u:f32,v:f32)->Site {
    switch host.x {
        case 1u: {
            let angle=select(fract(.54+.96*u),fract(.75+.49*u),host.y==3u);
            return seated(1u,host.y,vec2f(angle,.06+.40*v));
        }
        case 2u: { return seated(2u,host.y,vec2f(u,.06+.39*v)); }
        case 4u: {
            let angle=fract(select(.10,.43,host.y==6u)+.54*(u-.5));
            let h=.40+1.43*v*v;
            return timber(host.y,vec2f(angle,timber_v(host.y,h/ns_tree(host.y).height)));
        }
        case 6u: { return seated(6u,0u,vec2f(fract(.38*(u-.5)),.02+.96*v)); }
        case 7u: { return seated(7u,0u,vec2f(u,(2.1+2.8*v)/f32(CHARTS[7].w))); }
        default: {
            let hip=(floor(4.*u)+.5)*.25;
            let offset=rs_hand(u32(8.*u))*(.013+.016*fract(8.*u));
            return seated(8u,0u,vec2f(hip+offset,(5.+9.*v)/f32(CHARTS[8].w)));
        }
    }
}

@compute @workgroup_size(64) fn bryo_bake_cs(@builtin(global_invocation_id) gid:vec3u) {
    let i=gid.x;
    if i>=BRYO_STARS+BRYO_SHOOTS+BRYO_FIBRES { return; }
    let host=bryo_host(i);
    let seed=hash_u(0x7c3b15u+17u*i);
    let size=rnd(seed+9u);
    var span=.008+.015*size;
    if i>=BRYO_STARS { span=.014+.025*size; }
    if i>=BRYO_STARS+BRYO_SHOOTS { span=.005+.010*size; }
    if host.x>=7u { span=.005+.005*size; }

    // Stratify the eight trials across the chart so a good crown sample is
    // present even on a steep host. A zero span marks a fully submerged site.
    var best=BryoSite(vec4f(0),vec4f(RS_Y,0));
    var score=-1.;
    for(var j=0u;j<8u;j++) {
        let key=seed+131u*j;
        let s=bryo_candidate(host,rnd(key+1u),(f32(j)+rnd(key+2u))*.125);
        if s.p.y<ns_water_mean_y(s.p.z)+.018 { continue; }
        var cover:f32;
        switch host.x {
            case 4u: {
                let h=s.p.y-bed(s.p.xz).p.y;
                if h<.01 { continue; }
                // Vertical bark retains capillary moisture even on faces that
                // fail the upward-facing rock habitat test.
                cover=exp(-.75*h)*smoothstep(.20,.70,grain3(4.7*s.p)+.28*s.n.y);
            }
            case 7u,8u: {
                if s.n.y<.06 { continue; }
                let damp=1.-smoothstep(.006,.082,s.p.y-NS_SHRINE_BASE.y);
                cover=select(.72,damp,host.x==7u)*smoothstep(.18,.78,grain3(8.5*s.p)+.22*s.n.y);
            }
            default: {
                if s.n.y<select(.14,.25,host.x==6u) { continue; }
                if host.x==1u && host.y==0u && distance(s.p.xz,NS_SHRINE_BASE.xz)<.41 { continue; }
                cover=habitat(s.p,s.n,select(1.,.96,host.x==6u));
            }
        }
        let rim=1.-abs(dot(s.n,rs_unit(vec3f(-1.28,1.76,5.45)-s.p)));
        // At a dry fringe, break ties by silhouette instead of piling every
        // small shoot into the first stratum beside the north pole.
        let weight=(.06+cover)*(.45+1.45*rim)+.35*cover*(1.-cover);
        if weight>score {
            score=weight;
            let tone=.30+.70*grain3(18.7*s.p);
            let size_m=span*select(sqrt(.30+.70*cover),1.,host.x>=7u);
            best=BryoSite(vec4f(s.p-min(.0015,.10*size_m)*s.n,size_m),vec4f(s.n,tone));
        }
    }
    BryoOut[i]=best;
}

// Three phyllids share a root. Each pair of triangles folds at the costa.
fn fibre_vertex(i:u32,k:u32,site:BryoSite)->UnderstoryVertex {
    let j=i/6u;
    let key=k+271u*j;
    let n=site.n_tone.xyz;
    let across=rs_side(n,RS_Y);
    let angle=RS_TAU*us_random(k)+2.14*f32(j)+.41*us_random(key+33u);
    let radial=rs_turn(across,cross(n,across),angle);
    let width=cross(n,radial);
    let h=site.pos_size.w*(.61+.53*us_random(key+37u));
    let pole=rs_unit(n+radial*(.43+.83*us_random(key+16u))+.24*RS_Y);
    let axis=rs_unit(cross(pole,width));
    let c=us_corner(i);
    let t=.5*(c.x+c.y);
    let x=c.y-c.x;
    let p=site.pos_size.xyz+h*(t*pole+.13*x*width+.72*t*(1.-t)*axis);
    let norm=rs_unit(axis+pole*(1.44*t-.72)+.39*x*width);
    let tone=.65*site.n_tone.w+.35*us_random(key+53u);
    return UnderstoryVertex(p,norm,vec2f(.5+.5*x,t),2.,.19+.56*us_random(key+34u),tone);
}

struct BryoV {
    @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
    @location(2) uv:vec2f, @location(3) attr:vec4f, @location(4) host_n:vec3f,
}
@vertex fn bryo_vs(@builtin(vertex_index) i:u32)->BryoV {
    var j=i/US_STAR_VERTICES;
    if i>=BRYO_FIBRE_V0 { j=BRYO_STARS+BRYO_SHOOTS+(i-BRYO_FIBRE_V0)/18u; }
    else if i>=BRYO_SHOOT_V0 { j=BRYO_STARS+(i-BRYO_SHOOT_V0)/US_BRYOPHYTE_VERTICES; }
    let site=BryoRead[j];
    let root=site.pos_size.xyz;
    let span=site.pos_size.w;
    let n=site.n_tone.xyz;
    if span<=0. { return BryoV(vec4f(2,2,2,1),root,n,vec2f(0),vec4f(0),n); }
    let seed=0x517cc1u+j*557u;
    var v:UnderstoryVertex;
    if i<BRYO_SHOOT_V0 {
        v=star_moss_vertex(i%US_STAR_VERTICES,seed,root,n,span,site.n_tone.w);
    } else if i<BRYO_FIBRE_V0 {
        v=bryophyte_vertex((i-BRYO_SHOOT_V0)%US_BRYOPHYTE_VERTICES,seed,root,n,span,seconds());
    } else {
        v=fibre_vertex((i-BRYO_FIBRE_V0)%18u,seed,site);
    }
    return BryoV(project(camera(),v.p),v.p,v.n,v.uv,vec4f(v.kind,v.age,v.tone,root.y),n);
}

@fragment fn bryo_fs(f:BryoV)->OpaqueLight {
    let fp=max(fwidth(f.uv.y),.22*fwidth(f.uv.x));
    let eye=camera().eye;
    let view=rs_unit(eye-f.p);
    let underside=dot(f.n,view)<0.;
    let n=rs_unit(select(f.n,-f.n,underside));
    let tone=f.attr.z;
    let leaf=understory_leaf(f.uv,f.attr.x,f.attr.y,tone,fp,underside);
    let wet=1.-smoothstep(.04,.28,f.attr.w-ns_water_mean_y(f.p.z));
    let opening=smoothstep(.041,.984,f.uv.y);
    let ao=mix(.261,1.,opening)*(.746+.254*tone);
    let shift=mix(vec3f(.713,.51,.31),vec3f(1.06,.855,.48),tone);
    let ripe=smoothstep(.53,.94,f.attr.y-.221*tone);
    let warm=mix(vec3f(.062,.028,.008),vec3f(.196,.109,.024),opening);
    let green=mix(leaf.albedo*shift*(.439+.542*opening+.204*leaf.vein),warm,.74*ripe);
    let dry=select(leaf.albedo,green,round(f.attr.x)==2.);
    let rho=dry*mix(vec3f(1),vec3f(.62,.74,.64),wet)*(ao/RS_PI);
    let trans=leaf.transmission*(.371+.612*opening)*(ao/RS_PI);

    // Bias once along the host. Following a folded blade into the stone would
    // sample buried voxels on its reverse side and extinguish transmission.
    let gi=cg_sample(Bounce,Opening,Linear,f.p,f.host_n);
    let coat=mix(.05,.22,wet)*opening;
    let rim=pow(1.-saturate(dot(view,n)),3.2)*coat;
    let ambient=rho*ns_ambient(gi,n)+trans*ns_ambient(gi,-n)+NS_SKY_COL*(gi.opening*rim*.16);
    let lamp=rho*ns_lantern_light(f.p,n)+trans*ns_lantern_light(f.p,-n);
    let l=NS_SUN_DIR;
    let nl=dot(n,l);
    let sun=NS_SUN_COL*shadow(f.p,select(-n,n,nl>0.));
    let rough=mix(leaf.rough,.28,wet);
    let gloss=hp_ggx(n,view,l,ns_unit(view+l,n),rough,mix(.024,.036,coat));
    let direct=sun*(rho*max(nl,0.)+trans*max(-nl,0.)+min(.22,gloss)*opening);
    return opaque_light(ambient+lamp+direct,distance(eye,f.p),ambient,n);
}
