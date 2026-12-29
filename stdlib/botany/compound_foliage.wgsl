// SPDX-License-Identifier: Apache-2.0
//@import "../noise/value3.wgsl"
//@import "rooted_sprays.wgsl"
// Metres, +Y up. Use the same UV masks in the colour and shadow passes.
// All footprints are supplied by the caller so the surfaces also work in a bake.
const CF_FERN_TEETH: f32 = 0.31;
const CF_SALAL_GAMMA: f32 = 0.67846;
const CF_SALAL_BETA: f32 = 0.78;
const CF_STEM_MIN_PX: f32 = 0.75;
const CF_STEM_MAX_R_M: f32 = 0.018;

// Value and longitudinal derivative of sin(pi*t^gamma)^beta. At either
// attachment use the tangent of the finite end section, never pow(0,-k).
fn cf_envelope(t:f32,gamma:f32,beta:f32) -> vec2f {
    if t<=0. || t>=1. { return vec2f(0); }
    let a=RS_PI*pow(t,gamma);
    let s=max(1e-7,sin(a));
    let e=pow(s,beta);
    return vec2f(e,e*beta*cos(a)*gamma*a/(s*t));
}

// Margin loss and its derivative. The second harmonic steepens the distal
// flank. The same phase drives the near mesh and the mid-distance cutout.
fn cf_tooth(t:f32,teeth:f32,n_teeth:f32) -> vec2f {
    let freq=RS_TAU*n_teeth;
    let a=freq*t-.4712;
    let m=(.5037+.42*cos(a)-.16*sin(2.*a))/1.0074;
    let dm=-freq*(.42*sin(a)+.32*cos(2.*a))/1.0074;
    return teeth*vec2f(saturate(m),select(0.,dm,m>0. && m<1.));
}

fn cf_sword_pinna(b:RsBlade,hand:f32,droop:f32,roll:f32,teeth:f32,
                  n_teeth:f32,uv:vec2f) -> RsPoint {
    let t=uv.y;
    let x=2.*uv.x-1.;
    let ax=abs(x);
    let d=b.tip-b.root;
    let dir=rs_unit(d);
    let sweep=b.len*(.065*hand*b.wing-droop*RS_Y);
    let angle=roll*(t-.20);
    let side=rs_turn(b.wing,b.up,angle);
    let crown=rs_turn(b.up,-b.wing,angle);
    let e=cf_envelope(t,.83,.81);
    var tooth=vec2f(0);
    if teeth>0. { tooth=cf_tooth(t,teeth,n_teeth); }
    let rim=1.-tooth.x*ax;
    let z=(t-.14)/.075;
    let ear=.42*exp(-z*z);
    let auricle=ear*max(0.,-hand*x);
    let span=b.width*(e.x+auricle);
    let floor_w=min(.00035,.015*b.width);
    let w=max(floor_w,span*rim);
    let ridge=.26*(1.-ax)-.19*x*x;
    let section=x*side+ridge*crown;
    let pitch=.11*x*x+.14*tooth.x*ax;
    let foot=.26*floor_w*rs_turn(b.up,-b.wing,-.20*roll);
    let p=b.root+t*(d+t*sweep)+(w*section-foot)+b.width*e.x*pitch*dir;

    // Differentiate the rolled section once. Use the symmetric tangent at
    // the rib, where the two margins meet, and zero width slope on the cap.
    let free=span*rim>floor_w;
    let wx=select(0.,b.width*select(0.,-hand*ear,x*hand<0.)*rim-span*tooth.x*sign(x),free);
    let wt=select(0.,b.width*(e.y-2.*z*auricle/.075)*rim-span*tooth.y*ax,free);
    let slope=-.26*x*inverseSqrt(x*x+.0025)-.38*x;
    let across=w*(side+slope*crown)+wx*section+b.width*e.x*(.22*x+.14*tooth.x*sign(x))*dir;
    let along=d+2.*t*sweep+wt*section+roll*w*(x*crown-ridge*side)
        +b.width*(e.y*pitch+.14*e.x*tooth.y*ax)*dir;
    return RsPoint(p,rs_unit(cross(rs_unit(along),rs_unit(across))),uv);
}

// Near: 24 + 24*(2*6) = 312 quads. Mid: 12 + 12*(2*3) = 84 quads.
// The mid mesh carries the full margin for cf_fern_tooth_alpha(..., .31, 4., aa).
fn cf_sword_frond(axis:vec3f,wing:vec3f,len:f32,age:f32,seed:u32,
                  cell:u32,corner:vec2f,mid_tier:bool) -> RsPoint {
    let d=rs_unit(axis);
    let b=rs_side(d,wing);
    let y=cross(d,b);
    let count=select(24u,12u,mid_tier);
    let rows=f32(count/3u);
    if cell<count {
        let t=(f32(cell/3u)+corner.y)/rows;
        let p=rs_spine(d,b,len,age,seed,t);
        let tangent=rs_spine(d,b,len,age,seed,min(1.,t+1./rows))
                   -rs_spine(d,b,len,age,seed,max(0.,t-1./rows));
        return rs_tube(p,tangent,b,len*.0044*(1.-.72*t),t,cell,corner);
    }
    let stride=select(12u,6u,mid_tier);
    let k=(cell-count)/stride;
    let local=(cell-count)%stride;
    let h=hash_u(seed+131u*k);
    let hand=rs_hand(k);
    let t=.061+.87*(f32(k/2u)+.46+.31*hand+.25*rnd(h))/(.5*f32(count));
    // Attach to the drawn rachis chord, including on the coarser mid mesh.
    let j=floor(rows*t);
    let a=rs_spine(d,b,len,age,seed,j/rows);
    let end=rs_spine(d,b,len,age,seed,(j+1.)/rows);
    let root=mix(a,end,rows*t-j);
    let stem=rs_unit(end-a);
    let side=rs_across(y,stem);
    let n=cross(stem,side);
    let rho=.28+.56*sin(3.4*t+6.*rnd(seed+582u));
    let dir=rs_unit(hand*rs_turn(side,n,rho)+(.46+.50*t)*stem+(.22*rnd(h+1u)-.14)*n);
    let w=rs_side(dir,cross(n,dir)+.78*(rnd(h+2u)-.5)*n);
    let spread=pow(max(.0001,sin(RS_PI*pow(t,.72))),.58)*(1.-.35*t);
    let l=len*(.128+.054*rnd(seed+551u))*(.86+.25*rnd(h+3u))*spread;
    let blade=RsBlade(root,root+l*dir,w,cross(dir,w),l,l*(.13+.043*rnd(h+4u)));
    let uv=(vec2f(vec2u(local%2u,local/2u))+corner)/vec2f(2.,f32(stride/2u));
    return cf_sword_pinna(blade,hand,.16+.22*rnd(h+5u),1.4*(rnd(h+6u)-.5),
                          select(CF_FERN_TEETH,0.,mid_tier),3.,uv);
}

fn cf_fern_tooth_alpha(uv:vec2f,hand:f32,teeth:f32,n_teeth:f32,aa:f32) -> f32 {
    // The handed auricle is already in the mesh. Cut each side in its own UV span.
    let x=abs(2.*uv.x-1.);
    if x<.16 { return 1.; }
    let w=max(.015,aa);
    return smoothstep(-w,w,1.-cf_tooth(uv.y,teeth,n_teeth).x-x);
}

// Western red cedar. The lateral fan lifts at its attachment and hangs
// below the arm at the tip. Its two halves cup around a continuous twig.
fn cf_cedar_plume(root:vec3f,axis:vec3f,wing:vec3f,len:f32,hand:f32,
                  seed:u32,uv:vec2f) -> RsPoint {
    let d=rs_unit(axis);
    let w=rs_side(d,wing);
    let up=cross(d,w);
    let s=uv.y;
    let x=2.*uv.x-1.;
    let sweep=(.11+.06*rnd(seed))*hand*w-.24*up;
    let spine=root+len*(s*(d+s*sweep)+.08*sin(RS_PI*s)*up);
    let tangent=len*(d+2.*s*sweep+.08*RS_PI*cos(RS_PI*s)*up);
    let e=cf_envelope(s,.72,.62);
    let scale=len*(.30+.08*rnd(seed+1u));
    let width=scale*max(.015,e.x*(1.-.26*s));
    let dw=select(0.,scale*(e.y*(1.-.26*s)-.26*e.x),e.x*(1.-.26*s)>.015);
    let cup=.085+.14*s;
    let section=x*w+(.085-cup*x*x)*up;
    let along=tangent+dw*section-width*.14*x*x*up;
    let across=w-2.*cup*x*up;
    // Remove the cap's camber at the foot so the midrib meets the petiole.
    let foot=(.015*scale)*.085*up;
    return RsPoint(spine+(width*section-foot),rs_unit(cross(along,across)),uv);
}

// 9 stem quads + 4 alternating arms, each a petiole and a 2 by 3 fan.
fn cf_cedar_spray(axis:vec3f,wing:vec3f,len:f32,seed:u32,cell:u32,corner:vec2f) -> RsPoint {
    let d=rs_unit(axis);
    let b=rs_side(d,wing);
    let y=cross(d,b);
    if cell<9u {
        let t=(f32(cell/3u)+corner.y)/3.;
        let p=rs_cedar_spine(d,b,len,seed,t);
        let v=rs_cedar_spine(d,b,len,seed,min(1.,t+1./3.))
             -rs_cedar_spine(d,b,len,seed,max(0.,t-1./3.));
        return rs_tube(p,v,b,.006*len*(1.-.70*t),t,cell,corner);
    }
    let branch=2u+5u*((cell-9u)/7u);
    let part=(cell-9u)%7u;
    let t=.06+.087*f32(branch/2u)+.024*rnd(seed+branch);
    let i=floor(3.*t);
    let root=mix(rs_cedar_spine(d,b,len,seed,i/3.),rs_cedar_spine(d,b,len,seed,(i+1.)/3.),3.*t-i);
    let reach=(.16+.31*sin(RS_PI*pow(t,.76)))*(1.-.39*t)*(.85+.31*rnd(seed+7u*branch));
    let hand=rs_hand(branch);
    let arm=len*(.87*hand*reach*b-(.135+.17*rnd(seed+951u+branch))*y+.195*d);
    let side=rs_across(y,rs_unit(arm));
    let joint=root+.18*arm;
    if part==0u {
        // Keep the woody section inside the solid UV core even when the
        // whole lateral is tagged as green scales in the same draw.
        let x=2.*corner.x-1.;
        let p=mix(root,joint,corner.y)+side*x*.016*len*(1.-.55*corner.y);
        return RsPoint(p,rs_unit(cross(arm,side)),vec2f(.5+.01*x,corner.y));
    }
    let j=part-1u;
    let uv=(vec2f(vec2u(j%2u,j/2u))+corner)/vec2f(2,3);
    return cf_cedar_plume(joint,arm,side,.82*length(arm),-hand,seed+branch,uv);
}

fn cf_cedar_scale_mask(uv:vec2f,seed:u32,aa:f32) -> f32 {
    let x=2.*uv.x-1.;
    let ax=abs(x);
    let s=uv.y;
    let core=.075*(1.-.55*s);
    if ax<=core { return 1.; }
    let q=5.5*s+select(0.,.5,x<0.)-.62*ax;
    let jitter=.84+.28*rnd(seed+37u*u32(max(0.,floor(q))));
    let env=cf_envelope(s,.72,.62).x*(1.-.22*s);
    // The tip has zero reach. Keep smoothstep edges strictly ordered there.
    let reach=max(1e-5,env*jitter);
    let lobe=.27*(.76+.24*sin(ax*22.+f32(seed&15u)*.41));
    let branch=lobe*(1.-smoothstep(.65*reach,reach,ax))-abs(fract(q)-.5);
    let d=max(core-ax,min(branch,1.4*(reach-ax)));
    let w=max(.02,.7*aa);
    let dist_fade=smoothstep(.08,.22,aa);
    return max(dist_fade*step(ax,env),smoothstep(-w,w,d));
}

// Coast redwood: 9 stem quads + 8 bowed two-span strips. Keep a broad
// carrier at both ends so the comb mask alone determines the needle tips.
fn cf_redwood_bough(axis:vec3f,wing:vec3f,len:f32,seed:u32,cell:u32,corner:vec2f) -> RsPoint {
    let d=rs_unit(axis);
    let b=rs_side(d,wing);
    let sag=-.17*len*RS_Y;
    if cell<9u { return rs_stalk(len*d,sag,b,len*vec2f(.011,.002),cell,corner); }
    let j=(cell-9u)/2u;
    let h=seed+2u+j;
    let s=.22+.104*f32(j);
    let root=rs_chord(len*d,sag,s);
    let side=rs_turn(b,cross(d,b),.28*f32(j));
    let a=rs_unit(.56*d+rs_hand(j)*.84*side+(1.16*rnd(h)-.60)*RS_Y);
    let w=rs_across(RS_Y,a);
    let l=len*(.12+.12*rnd(h+11000u))*(1.-.48*s);
    let t=.5*(f32((cell-9u)%2u)+corner.y);
    let x=2.*corner.x-1.;
    let bend=.06*rs_hand(j)*w-.18*RS_Y;
    let p=root+l*(t*(a+t*bend)+.085*x*(1.-.18*t)*w);
    return RsPoint(p,rs_unit(cross(a+2.*t*bend,w)),vec2f(corner.x,t));
}

fn cf_redwood_needle_mask(uv:vec2f,aa:f32) -> f32 {
    let x=2.*uv.x-1.;
    if abs(x)<=.14 { return 1.; }
    let gap=abs(fract(7.*uv.y+.5*step(0.,x))-.5);
    let taper=pow(max(0.,sin(RS_PI*uv.y)),.55);
    let w=max(.015,aa);
    let comb=smoothstep(-w,w,min(.34*taper-gap,.96*taper-abs(x)));
    return mix(comb,step(abs(x),.96*taper),smoothstep(.08,.22,aa));
}

// Salal: slope in signed transverse coordinates x = 2*u-1. A two-column
// mesh can recover the twin cheek highlights with this same derivative.
fn cf_salal_midrib_grad(x:f32) -> f32 {
    let z=x*x/(.28*.28);
    return .17*x*exp(-z)/(.28*.28)+.44*x*(1.-2.*x*x)-.12*x;
}

fn cf_salal_leaf(b:RsBlade,seed:u32,uv:vec2f,four_col:bool) -> RsPoint {
    let x=2.*uv.x-1.;
    let s=uv.y;
    let d=b.tip-b.root;
    let e=cf_envelope(s,CF_SALAL_GAMMA,CF_SALAL_BETA);
    // Align a fine serration crest with the ovate shoulder at s=.36.
    let phase=12.*RS_PI*(s-.36);
    let loss=.0225*(1.-cos(phase));
    let rim=1.-loss*abs(x);
    let floor_w=min(.00035,.015*b.width);
    let w=max(floor_w,b.width*e.x*rim);
    let free=w>floor_w;
    let wx=select(0.,-b.width*e.x*loss*sign(x),free);
    let ws=select(0.,b.width*(e.y*rim-e.x*abs(x)*.27*RS_PI*sin(phase)),free);
    let sway=.035*(rnd(seed)-.5)*b.wing;
    let spine=b.root+s*d+b.len*((.11*s-.34*s*s)*RS_Y+sin(RS_PI*s)*sway);
    let tangent=d+b.len*((.11-.68*s)*RS_Y+RS_PI*cos(RS_PI*s)*sway);
    var camber=-.105+.145*x*x;
    var slope=.29*x;
    if four_col {
        camber=-.085*exp(-x*x/(.28*.28))+.22*x*x*(1.-x*x)-.06*x*x;
        slope=cf_salal_midrib_grad(x);
    }
    let section=x*b.wing+camber*b.up;
    let foot=select(-.105,-.085,four_col)*floor_w*b.up;
    let across=w*(b.wing+slope*b.up)+wx*section;
    let along=tangent+ws*section;
    return RsPoint(spine+(w*section-foot),rs_unit(cross(rs_unit(along),rs_unit(across))),uv);
}

// Six alternating ovate blades on three cane segments: 9 + 6*6 = 45 quads.
fn cf_salal_cane(axis:vec3f,wing:vec3f,len:f32,seed:u32,cell:u32,corner:vec2f) -> RsPoint {
    let v=len*rs_unit(axis);
    let arch=4.*(.10+.13*rnd(seed))*RS_Y;
    if cell<9u { return rs_stalk(v+arch,-arch,wing,len*vec2f(.010,.003),cell,corner); }
    let j=(cell-9u)/6u;
    let k=seed+29u*(j+1u);
    let age=rnd(k+11u);
    let t=(f32(j)+.40)/7.1;
    let root=rs_chord(v+arch,-arch,t);
    let stem=rs_unit(v+(1.-2.*t)*arch);
    let d=rs_unit(.42*stem+rs_hand(j)*rs_side(stem,wing)+(.51-.95*age)*RS_Y);
    let side=rs_across(RS_Y,d);
    let w=rs_turn(side,cross(d,side),1.28*(rnd(k+1u)-.5));
    let l=(.062+.080*rnd(seed+1u))*(.67+.64*age);
    let local=(cell-9u)%6u;
    let uv=(vec2f(vec2u(local%2u,local/2u))+corner)/vec2f(2,3);
    return cf_salal_leaf(RsBlade(root,root+l*d,w,cross(d,w),l,.36*l),k,uv,false);
}

// View pass only. Keep physical positions for shadows. xyz is the expanded
// vertex; w is the fraction of drawn width occupied by the physical stem.
fn cf_stem_expand(p:vec3f,n:vec3f,axis:vec3f,r_phys:f32,pixel_m:f32,px_radius_mult:f32) -> vec4f {
    let r=max(1e-5,r_phys);
    let draw=max(r,min(CF_STEM_MAX_R_M,px_radius_mult*pixel_m));
    if draw<=r { return vec4f(p,1.); }
    let ax=rs_unit(axis);
    let radial=rs_side(ax,n);
    return vec4f(p+(draw-r)*radial,r/draw);
}

fn cf_clamp_stem_width_explicit(
    p:vec3f,n:vec3f,axis:vec3f,r_phys:f32,
    cam_eye:vec3f,cam_fwd:vec3f,tan_half_fov:f32,near_z:f32,res_y:f32,
    px_radius_mult:f32
) -> vec4f {
    // All radial vertices of a ring use the same depth. Keep physical
    // geometry when expansion could push part of the ring past the near plane.
    let z=dot(p-r_phys*n-cam_eye,cam_fwd);
    let pixel_m=2.*z*tan_half_fov/max(1.,res_y);
    if z-min(CF_STEM_MAX_R_M,px_radius_mult*pixel_m)<=near_z { return vec4f(p,1.); }
    return cf_stem_expand(p,n,axis,r_phys,pixel_m,px_radius_mult);
}

// Transform corner_id ^ 1u with the same instance pose to get p_mate.
// Standard limb chords are sqrt(2)*r and tube chords sqrt(3)*r. For a hex
// limb use the explicit version with r=length(p_mate-p), or /sqrt(2) for
// a square bamboo culm that shares organ 15 with triangular stalks.
fn cf_clamp_stem_width(
    p:vec3f,n:vec3f,axis:vec3f,p_mate:vec3f,
    organ:u32,cam_eye:vec3f,cam_fwd:vec3f,tan_half_fov:f32,near_z:f32,res_y:f32
) -> vec4f {
    if organ!=14u && organ!=15u && organ!=18u && organ!=19u { return vec4f(p,1.); }
    let r=length(p_mate-p)*select(.57735027,.70710678,organ==14u);
    return cf_clamp_stem_width_explicit(p,n,axis,r,cam_eye,cam_fwd,tan_half_fov,near_z,res_y,CF_STEM_MIN_PX);
}

// An opaque draw substitutes the local canopy fill for uncovered area.
fn cf_stem_coverage_lift(rho:vec3f,cov:f32,ambient_fill:vec3f) -> vec3f {
    return mix(ambient_fill,rho,saturate(cov));
}

// fern_bank adapters. Copy the tissue fields and any cuticle slopes here,
// using zero slope, film or velvet for organs without those contributions.
struct CfOrganSample {
    albedo:vec3f,
    transmission:vec3f,
    rough:f32,
    slope:vec2f,
    film:f32,
    velvet:f32,
}

// organ is the destination Flora tag, independent of the source plant kind.
fn cf_pack_proc_vertex(p:vec3f,n:vec3f,axis:vec3f,uv:vec2f,
                       organ:u32,key16:u32,hi8:u32,params:vec4f) -> FloraVertex {
    return rs_pack(RsPoint(p,n,uv),axis,rs_pack_tag(organ,key16,hi8),params);
}

// U and V follow increasing chart coordinates. The cuticle sampler already
// corrects its slopes for the underside of a view-facing normal.
fn cf_organ_normal(s:CfOrganSample,n:vec3f,across:vec3f,along:vec3f) -> vec3f {
    return rs_unit(n-s.slope.x*across-s.slope.y*along);
}

// Cosine-weighted isotropic GGX with height-correlated masking.
fn cf_gloss(nl:f32,nv:f32,nh:f32,vh:f32,rough:f32,f0:f32) -> f32 {
    let f=f0+(1.-f0)*pow(1.-vh,5.);
    let a2=rough*rough*rough*rough;
    let term=(a2-1.)*nh*nh+1.;
    let vis=nl*sqrt(nv*nv*(1.-a2)+a2)+nv*sqrt(nl*nl*(1.-a2)+a2);
    return .5*f*nl*a2/(RS_PI*term*term*max(1e-5,vis));
}

// Pass chart-corrected n_s, direct irradiance at normal incidence and
// cosine-integrated front/back irradiance. Transmission is already tinted.
fn cf_shade_thin_leaf(s:CfOrganSample,n_s:vec3f,v:vec3f,sun_dir:vec3f,
                      sun_rgb:vec3f,ind_front:vec3f,ind_back:vec3f) -> vec3f {
    let nl=dot(n_s,sun_dir);
    let nv=saturate(dot(n_s,v));
    let front=ind_front+max(0.,nl)*sun_rgb;
    let back=ind_back+max(0.,-nl)*sun_rgb;
    let film=saturate(s.film);
    let edge=pow(1.-nv,5.);
    let body=s.albedo*front+s.transmission*back;
    let rim=saturate(s.velvet)*edge*s.albedo*front;
    let diffuse=(body+rim)*((1.-film*(.021+.979*edge))/RS_PI);
    if nl<=0. { return diffuse; }
    let h=rs_unit(v+sun_dir);
    let nh=saturate(dot(n_s,h));
    let vh=saturate(dot(v,h));
    let dry=cf_gloss(nl,nv,nh,vh,clamp(s.rough,.21,1.),.027);
    let coat=cf_gloss(nl,nv,nh,vh,.17,.021);
    return diffuse+sun_rgb*mix(dry,coat,film);
}
