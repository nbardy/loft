// SPDX-License-Identifier: Apache-2.0
//@import "site_common.wgsl"
//@import "planting.wgsl"
//@import "water_and_finish.wgsl"
//@import "../../stdlib/botany/trunk_relief.wgsl"
//@import "../../stdlib/materials/tree_bark.wgsl"
//@import "../../stdlib/materials/continuum_nature_pages.wgsl"
//@import "cedar_grain.wgsl"
//@import "../../stdlib/materials/stream_sand.wgsl"
//@import "../../stdlib/lighting/sphere_occlusion.wgsl"
//@import "../../stdlib/sdf/pagoda_roof.wgsl"
//@import "../../stdlib/sdf/fluted_lock.wgsl"

// Four stones per half-metre reach. The largest contact footprint fits inside one adjacent reach.
fn cobble(i:u32)->vec4f {
    let z=-8.+.5*(f32(i/4u)+.14+.72*rnd(i+53u));
    let x=ns_creek_x(z)+ns_creek_half_width(z)*(.52*(f32(i%4u)-1.5)+.42*(rnd(i+31u)-.5));
    return vec4f(x,z,.086+.11*rnd(i+114u),.079+.091*rnd(i+77u));
}
fn ground(ij:vec2i)->vec4f {
    let xz=BED_MIN+BED_SIZE*(vec2f(ij)/vec2f(CHARTS[0].zw));
    let flow=vec2f(ns_creek_dx_dz(xz.y),1);
    let y=valley(xz);
    let row=i32(floor(2.*(xz.y+8.)));
    let start=u32(clamp(row-1,0,24))*4u;
    let end=u32(clamp(row+2,0,24))*4u;
    var ao=1.;
    var lift=0.;
    var scour=0.;
    for(var j=0u;j<18u+end-start;j++) {
        var stone:vec4f;
        if j<18u {
            let b=ns_boulder(j);
            let h=(y-b.center.y)/b.radii.y;
            if abs(h)>=1. || abs(xz.y-b.center.z)>2.2 { continue; }
            stone=vec4f(b.center.xz,b.radii.xz*sqrt(1.-h*h));
            // The large shoulders span several bed cells. Project their
            // silhouettes here and leave sub-cell cobbles to the sand shader.
            let d=(b.center-vec3f(xz.x,y,xz.y))/b.radii;
            let inv=1./max(.001,length(d));
            ao=min(ao,1.-.86*sphere_occlusion(d.y*inv,min(1.,inv)));
        } else { stone=cobble(j-18u+start); }
        let r=min(stone.z,stone.w);
        let delta=ri_bank(xz,stone.xy,stone.zw,flow);
        lift=max(lift,delta);
        scour=min(scour,delta-.11*min(.2,r)*(1.-smoothstep(.32,1.,length(xz-stone.xy)/max(.24,1.55*r))));
    }
    return vec4f(xz.x,y+lift+scour,xz.y,ao);
}
fn pebble(i:u32,d:vec3f)->vec4f {
    let s=cobble(i);
    let xy=(s.xy-BED_MIN)/BED_SIZE*vec2f(CHARTS[0].zw);
    let ij=vec2i(xy);
    let f=fract(xy);
    let a=ground(ij).xyz;
    let b=ground(ij+select(vec2i(0,1),vec2i(1,0),f.x>=f.y)).xyz;
    let c=ground(ij+1).xyz;
    let n=rs_unit(cross(c-a,b-a)*select(-1.,1.,f.x>=f.y));
    let x=a+abs(f.x-f.y)*(b-a)+min(f.x,f.y)*(c-a);
    let u=rs_side(n,azimuth(.68*(rnd(i+721u)-.5)));
    let h=.54*min(s.z,s.w);
    let p=x+u*(s.z*d.x)+cross(u,n)*(s.w*d.z)+h*(d.y-.24*rnd(i+73u))*n;
    return vec4f(p,.56+.44*smoothstep(-.15,.47,d.y));
}

// Scale the periodic cut and its cavity shading together, leaving the irregular relief intact.
const BEDDING_STRENGTH=.55;
fn mantle(i:u32,d:vec3f)->vec4f {
    let b=ns_boulder(i);
    let rake=.16-.39*rnd(i);
    let x=d.x+rake*d.z;
    let z=d.z-.72*rake*d.x;
    let walls=max(abs(x)+.06*d.y,abs(z)+.115*d.y);
    let corners=max(abs(.54*x+.77*z),abs(.74*x-.66*z)+.046*x);
    let shoulder=max(.64*abs(x)+.56*d.y,.63*abs(z)+.63*d.y);
    let split=max(.47*x+.46*z+.57*d.y,-.54*x+.47*z+.54*d.y);
    let bound=max(max(walls,corners),max(max(shoulder,split),max(d.y+.084*x+.057*z,-.76*d.y)));
    let r=azimuth(b.yaw);
    let basis=mat3x3f(r,RS_Y,cross(r,RS_Y));
    let rad=vec3f(b.radii.x,b.radii.y,b.radii.z);
    let offset=basis*(rad*d);
    let p=b.center+offset*mix(1.,1./max(.55,bound),.87);
    let seam=BEDDING_STRENGTH*fault(p);
    let h=.034*(grain3(2.68*p)-.5)-.053*seam+.037*(.5-wh_ridge_sq_grad(4.7*p).x);
    let wet=smoothstep(.012,.21,abs(p.y-ns_water_mean_y(p.z)));
    var q=mix(b.center+offset,p+rs_unit(basis*(d/rad))*clamp(h,-.068,.037),.58+.42*wet);
    // Extend the submerged toe below the bed while preserving the shoulder and crest.
    q.y-=smoothstep(.18,.92,-d.y)*max(0.,b.center.y-b.radii.y-valley(b.center.xz)+.115);
    if i==0u && d.y>0. { q.y=mix(NS_SHRINE_BASE.y,q.y,smoothstep(.46,.69,length(q.xz-b.center.xz))); }
    return vec4f(q,1.-.23*seam);
}

fn trunk_axis(t:NsTree,i:u32,h:f32)->vec3f {
    let lean=azimuth(RS_TAU*rnd(i+191u));
    return t.base+h*(RS_Y+.034*lean)+.07*sin(.47*h)*cross(lean,RS_Y);
}
const LOG_START=vec3f(-3.73,.63,-2.38);
const LOG_END=vec3f(-2.08,.224,-5.58);
const LOG_BOW=vec3f(.09,.135,-.02);
fn log_axis(t:f32)->vec3f { return mix(LOG_START,LOG_END,t)+LOG_BOW*sin(RS_PI*t); }
fn log_tangent(t:f32)->vec3f { return LOG_END-LOG_START+RS_PI*cos(RS_PI*t)*LOG_BOW; }
fn log_dir(t:f32)->vec3f { return rs_unit(log_tangent(t)); }
fn log_arc(t:f32)->f32 {
    // Composite Simpson integration over four intervals of the bowed centreline.
    let ends=length(log_tangent(0.))+length(log_tangent(t));
    let odd=length(log_tangent(.25*t))+length(log_tangent(.75*t));
    return (t/12.)*(ends+4.*odd+2.*length(log_tangent(.5*t)));
}
fn timber_node(k:u32,id:u32,a:f32,v:f32,pole:bool)->vec4f {
    if k==6u {
        let axis=log_dir(v);
        let b=rs_side(axis,RS_Y);
        let radial=rs_turn(b,cross(b,axis),a);
        let relief=cedar_fluted_bark_displacement(a,2.4+log_arc(v),.28,id);
        let r=.28-.07*v+.035*exp(-8.*v)+.62*relief.x;
        // Extend the last few stations together so even the most recessed
        // splinter can't fold back over the preceding ring.
        let teeth=.24*cos(5.*a)+.14*sin(11.*a)+.08*cos(17.*a);
        let crack=select(teeth,-.32,pole)*smoothstep(.74,1.,v);
        return vec4f(log_axis(v)+crack*axis+select(r,0.,pole)*radial,relief.y);
    }
    let t=ns_tree(id);
    let s=select(v*(.22+.78*v),v*(.14+.86*v*v),k==4u);
    let h=t.height*s;
    var relief:vec2f;
    if k==4u { relief=redwood_fluted_bark_displacement(a,h,t.radius,id); }
    else { relief=cedar_fluted_bark_displacement(a,h,t.radius,id); }
    let shaft=t.radius*(1.-.75*s);
    let r=shaft+(1.-.4*smoothstep(.78,1.,s))*max(relief.x,-.45*shaft);
    var p=trunk_axis(t,id,h);
    if id==5u {
        let u=a+RS_TAU*rnd(id+73u);
        p.y+=select(.48*cos(5.*u)+.26*sin(9.*u),-.68,pole)*smoothstep(.82,1.,v);
    }
    // Store the cleft as habitat information, never as a second visibility.
    return vec4f(p+select(r,0.,pole)*azimuth(a),relief.y);
}

// Evaluate above the entire shell, where the active branch is the upper
// pitch plane. Inverting its vertical scale gives the exact four hip slopes.
fn hip_height(xz:vec2f)->f32 {
    let span=.56;
    let pitch=.50-(pagoda_roof(vec3f(xz.x,.5,xz.y),span,.285,.088).x+.0051)/.72;
    let q=abs(xz);
    let r=max(q.x,q.y);
    let diagonal=.7071*abs(q.x-q.y);
    let raised=.024*exp(-wh_sq(diagonal/.023))*smoothstep(.09,.29,r);
    let lip=.011*smoothstep(.525,span,r);
    return 1.025+pitch+raised+lip;
}
fn shrine_roof_sdf(p:vec3f)->f32 { return p.y-hip_height(p.xz); }
fn hip_normal(p:vec3f)->vec3f {
    let d=vec2f(.0035,-.0035);
    return rs_unit(d.xyy*shrine_roof_sdf(p+d.xyy)+d.yyx*shrine_roof_sdf(p+d.yyx)
                  +d.yxy*shrine_roof_sdf(p+d.yxy)+d.xxx*shrine_roof_sdf(p+d.xxx));
}
const SHRINE_YAW=1.265-.25*RS_PI;
fn roof_ring(j:u32,a:f32)->vec2f {
    // Sit the return on the four posts. Two bevels bracket the deep fascia.
    if j<4u {
        return array(vec2f(.164,.920),vec2f(.284,.920),vec2f(.308,.934),vec2f(.308,.954))[j];
    }
    if j<=17u {
        let run=array(.350,.511,.548,.560,.560,.551,.528,.481,.423,.359,.293,.228,.166,.105)[j-4u];
        let dir=abs(vec2f(cos(a),sin(a)));
        let r=run/max(dir.x,dir.y);
        let h=hip_height(r*dir);
        if j==4u { return vec2f(r,.970+.14*(h-1.06)); }
        if j<9u { return vec2f(r,h-array(.068,.064,.052,.012)[j-5u]); }
        return vec2f(r,h);
    }
    // Eight lotus lobes nest in a stepped stone collar. Evaluate the raised
    // cubic rib in the nearest wedge so it wraps cleanly at the first lobe.
    var ring=array(vec2f(.119,1.264),vec2f(.121,1.281),vec2f(.105,1.294),
                   vec2f(.077,1.298),vec2f(.081,1.316),vec2f(.110,1.336),
                   vec2f(.113,1.365),vec2f(.098,1.403),vec2f(.063,1.441),
                   vec2f(.028,1.477),vec2f(.006,1.502))[j-18u];
    if j>=22u {
        let w=(fract(8.*a/RS_TAU+.5)-.5)*RS_TAU/8.;
        let q=vec3f(ring.x*cos(w),ring.y,ring.x*sin(w));
        let petal=fluted_lock(q,vec3f(.074,1.312,0),vec3f(.146,1.351,0),
            vec3f(.096,1.406,0),vec3f(.024,1.479,0),.027,.005,vec3f(1,0,0));
        ring.x+=.64*max(0.,-petal);
    }
    return ring;
}
fn carving(k:u32,id:u32,j:u32,a:f32,pole:bool)->vec4f {
    let yaw=SHRINE_YAW;
    var radial=azimuth(a+yaw);
    var ring:vec2f;
    var base=NS_SHRINE_BASE;
    switch k {
        case 7u: {
            ring=array(vec2f(.365,-.016),vec2f(.395,.006),vec2f(.395,.039),vec2f(.372,.057),
                vec2f(.310,.057),vec2f(.302,.088),vec2f(.218,.154),vec2f(.169,.176),vec2f(.154,.337),
                vec2f(.165,.362),vec2f(.226,.398),vec2f(.226,.424),vec2f(.305,.452),vec2f(.313,.502),
                vec2f(.290,.524),vec2f(.125,.524),vec2f(.105,.539),vec2f(.074,.545),vec2f(.051,.587))[j];
            let facet=cos((fract(4.*a/RS_PI+.5)-.5)*RS_PI*.25);
            ring.x*=.934/facet;
        }
        case 8u: { ring=roof_ring(j,a); }
        case 9u: {
            base+=post(id);
            ring=array(vec2f(.043,.51),vec2f(.043,.54),vec2f(.036,.551),vec2f(.032,.574),
                vec2f(.030,.734),vec2f(.026,.884),vec2f(.035,.898),vec2f(.041,.911),vec2f(.041,.941))[j];
            // Three vertices per face leave real chamfer facets on all four corners.
            let slot=u32(round(a*12./RS_TAU));
            let face=azimuth(yaw+.5*RS_PI*f32(slot/3u));
            radial=face+.78*(f32(slot%3u)-1.)*cross(face,RS_Y);
        }
        default: {
            let v=f32(j)/11.;
            let flutter=1.+.13*sin(3.*a+7.*v)+.07*cos(2.*a-13.*v);
            ring=vec2f(.045*flutter*sin(RS_PI*(.044+.933*v))*(1.29-.92*v),.582+.244*v);
        }
    }
    var p=base+RS_Y*ring.y;
    if !pole {
        p+=radial*ring.x;
        if k!=10u {
            // Short spalls break exposed arrises without swelling the whole lathe.
            let chip=smoothstep(.69,.89,grain3(p*73.));
            p-=(radial+.45*RS_Y)*(.0024*chip);
        }
    }
    return vec4f(p,select(1.,.69,k==7u && j>=15u));
}

fn chart(i:u32,lane:u32)->u32 {
    var k=0u;
    while k<10u && i>=CHARTS[k+1u][lane] { k++; }
    return k;
}
fn node(k:u32,id:u32,xy:vec2i)->vec4f {
    if k==0u { return ground(xy); }
    let size=vec2i(CHARTS[k].zw);
    let y=clamp(xy.y,0,size.y+2);
    let pole=y==0 || y==size.y+2;
    let a=RS_TAU*f32((xy.x+size.x)%size.x)/f32(size.x);
    let j=u32(clamp(y-1,0,size.y));
    switch k {
        case 1u,2u,3u: {
            let theta=RS_PI*f32(y)/f32(size.y+2);
            let d=select(azimuth(a)*sin(theta),vec3f(0),pole)+cos(theta)*RS_Y;
            if k==3u { return pebble(id,d); }
            return mantle(ROCKS[id+select(0u,6u,k==2u)],d);
        }
        case 4u,5u,6u: {
            let tree=TREES[id+array(0u,4u,20u)[k-4u]];
            return timber_node(k,tree,a,f32(j)/f32(size.y),pole);
        }
        default: { return carving(k,id,j,a,pole); }
    }
}
@compute @workgroup_size(8,8,1) fn rest_cs(@builtin(global_invocation_id) gid:vec3u) {
    let i=gid.y*256u+gid.x;
    let px=address(i);
    var p=vec4f(0);
    var n=vec4f(0);
    if i<CHARTS[10].x+count(CHARTS[10]) {
        let k=chart(i,0u);
        let g=CHARTS[k];
        let id=(i-g.x)/count(g);
        let offset=(i-g.x)%count(g);
        let xy=vec2i(vec2u(offset%stride(g),offset/stride(g)));
        let a=node(k,id,xy);
        var du:vec3f;
        if k>=4u && k<=6u {
            let tree=TREES[id+array(0u,4u,20u)[k-4u]];
            let angle=RS_TAU*f32(xy.x)/f32(g.z);
            let da=.25*RS_TAU/f32(g.z);
            let v=saturate((f32(xy.y)-1.)/f32(g.w));
            du=timber_node(k,tree,angle+da,v,false).xyz-timber_node(k,tree,angle-da,v,false).xyz;
        } else {
            du=node(k,id,xy+vec2i(1,0)).xyz-node(k,id,xy-vec2i(1,0)).xyz;
        }
        // Keep the long cap spoke out of the bevel normal at each end of a tube.
        let step_v=select(vec2i(1),vec2i(i32(xy.y>1),i32(xy.y<=i32(g.w))),k>=4u);
        let dv=node(k,id,xy+vec2i(0,step_v.y)).xyz-node(k,id,xy-vec2i(0,step_v.x)).xyz;
        let sign_v=select(1.,-1.,k>=1u && k<=3u);
        var normal=rs_unit(sign_v*cross(dv,du));
        if k!=0u && (xy.y==0 || xy.y==i32(g.w)+2) {
            normal=select(-1.,1.,xy.y>0)*sign_v*select(RS_Y,log_dir(f32(xy.y>0)),k==6u);
        }
        if k==8u && xy.y>=10 && xy.y<=18 {
            let x=azimuth(SHRINE_YAW);
            let frame_hip=mat3x3f(x,RS_Y,cross(x,RS_Y));
            normal=frame_hip*hip_normal(transpose(frame_hip)*(a.xyz-NS_SHRINE_BASE));
        }
        var retain=array(.76,1.,1.,.10,.55,.42,.96,.14,.34,0.,0.)[k];
        if k==0u {
            let bench=(a.xz-vec2f(2.76,-.40))/vec2f(1.88,2.30);
            retain+=.45*(1.-smoothstep(.46,1.,dot(bench,bench)));
            retain+=.20*smoothstep(2.,4.8,a.x)*smoothstep(-14.,-1.,a.z);
        }
        var moss=0.;
        if k==4u || k==5u {
            let h=max(0.,a.y-valley(a.xz));
            moss=retain*exp(-.75*h)*smoothstep(.20,.70,grain3(4.7*a.xyz)+.28*normal.y);
        } else if retain>0. && normal.y>0. {
            moss=habitat(a.xyz,normal,retain);
        }
        p=vec4f(a.xyz,moss);
        n=vec4f(normal,a.w);
    }
    textureStore(RestOut,px,p);
    textureStore(RestOut,px+vec2i(1,0),n);
}
@compute @workgroup_size(64) fn grow_flora(@builtin(global_invocation_id) gid:vec3u) {
    if gid.x<arrayLength(&InstWrite) { InstWrite[gid.x]=placing(gid.x); }
    if gid.x>=arrayLength(&FloraWrite) { return; }
    let uv=array(vec2f(0),vec2f(1,0),vec2f(1),vec2f(0,1))[gid.x%4u];
    FloraWrite[gid.x]=plant(gid.x/4u,uv);
}

// Pull occupancy from the same support charts. Radial error is sufficient for the 30 cm cells.
fn donor(p:vec3f)->vec4f {
    let earth=bed(p.xz);
    var stone=10.;
    for(var i=0u;i<18u;i++) {
        let b=ns_boulder(i);
        let delta=p-b.center;
        if any(abs(delta)>1.5*b.radii+.25) { continue; }
        let r=azimuth(b.yaw);
        let d=rs_unit((transpose(mat3x3f(r,RS_Y,cross(r,RS_Y)))*delta)/b.radii);
        let u=fract(atan2(d.z,d.x+1e-9)/RS_TAU);
        let sample_p=rock(i,vec2f(u,acos(clamp(d.y,-1.,1.))/RS_PI)).p;
        stone=min(stone,length(delta)-distance(b.center,sample_p));
    }
    let q=p-NS_SHRINE_BASE;
    let radius=length(q.xz);
    let pedestal=max(radius-mix(.163,.33,smoothstep(.12,.25,abs(q.y-.25))),abs(q.y-.26)-.27);
    let roof=max(radius-.59+1.22*max(0.,q.y-1.04),abs(q.y-1.20)-.275);
    stone=min(stone,min(pedestal,roof));
    for(var i=0u;i<4u;i++) { stone=min(stone,max(length(q.xz-post(i).xz)-.039,abs(q.y-.72)-.21)); }
    let log_v=LOG_END-LOG_START;
    let t=saturate(dot(p-LOG_START,log_v)/dot(log_v,log_v));
    var wood=distance(log_axis(t),p)-(.28-.07*t);
    for(var i=0u;i<20u;i++) {
        let tree=ns_tree(i);
        let h=p.y-tree.base.y;
        if h<0. || h>tree.height { continue; }
        let axis=trunk_axis(tree,i,h);
        if distance(p.xz,axis.xz)>1.68 { continue; }
        let delta=p-axis;
        let uv=vec2f(fract(atan2(delta.z,delta.x+1e-9)/RS_TAU),timber_v(i,h/tree.height));
        wood=min(wood,length(delta)-distance(axis.xz,timber(i,uv).p.xz));
    }
    let floor_d=p.y-earth.p.y;
    let a=saturate(.5-min(min(stone,wood),floor_d)/CG_PITCH);
    let mineral=select(vec3f(.096,.071,.049),vec3f(.17,.159,.141),stone<floor_d);
    let color=select(mineral,vec3f(.096,.052,.028),wood<min(stone,floor_d));
    return vec4f(color*a,a);
}
@compute @workgroup_size(8,8,1) fn inject_cs(@builtin(global_invocation_id) id:vec3u) {
    let p=cg_center(cg_unaddr(id.xy,CG_DIMS));
    let solid=donor(p);
    var cover=0.;
    if p.y>1. && solid.a<1. {
        // Two outer grafts per mature fork and one whorl per sapling. Limit the
        // opacity of each 30 cm cell so overlapping needles still admit skylight.
        for(var i=0u;i<158u;i++) {
            let row=select(12u*(i/2u)+8u+i%2u,720u+12u*(i-120u)+5u,i>=120u);
            let pose_i=InstRead[row];
            let center=pose_i.origin.xyz+.39*pose_i.origin.w*pose_i.along.xyz;
            let d=(p-center)/select(vec3f(1.46,.72,1.43),vec3f(1.11,1.86,1.11),i>=120u);
            cover=max(cover,.19*saturate(1.23-dot(d,d)));
        }
    }
    // The vertical opening admits diffuse sky to the shaded bank. The
    // oblique one follows the sun. Neither cuts through solid donors.
    let z=clamp(p.z,-9.65,-4.55);
    let sky=distance(p.xz,vec2f(ns_creek_x(z),z));
    let foliage=(1.-solid.a)*cover*smoothstep(1.12,1.54,gap(p))*smoothstep(1.22,2.46,sky);
    textureStore(VoxOut,vec2i(id.xy),solid+vec4f(.076,.147,.039,1)*foliage);
}

struct SolidIndex { k:u32,id:u32,px:vec2i,uv:vec2f,cap:bool }
fn solid_index(i:u32)->SolidIndex {
    let k=chart(i/6u,1u);
    let g=CHARTS[k];
    let local=i/6u-g.y;
    let bands=g.w+u32(k!=0u);
    let id=local/(bands*g.z);
    let row=(local/g.z)%bands;
    // On the bed and ascending lathe rings du x dv points inward. Reverse
    // just those triangles so main and sun draws agree on the front face.
    let j=select(i,i-i%3u+(3u-i%3u)%3u,k==0u || k>=4u);
    var ij=vec2u(local%g.z,row+u32(k!=0u))+corner(j);
    // Pack the two fans into the last band. Each pole is one shared position.
    if row==g.w {
        let top=j%6u<3u;
        let axis=j%3u==0u;
        ij.x=select(local%g.z+u32((j%3u==1u)==top),0u,axis);
        ij.y=select(g.w+1u+u32(axis),u32(!axis),top);
    }
    let px=address(record(g,id,ij));
    let uv=vec2f(f32(ij.x)/f32(g.z),saturate((f32(ij.y)-1.)/f32(g.w)));
    return SolidIndex(k,id,px,uv,row==g.w);
}
@vertex fn solid_shadow_vs(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return ns_sun_clip(textureLoad(Rest,solid_index(i).px,0).xyz);
}
@fragment fn depth_fs() {}

struct SolidV {
    @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
    @location(2) uv:vec2f, @location(3) mask:vec3f, @location(4) axis:vec3f,
    @location(5) @interpolate(flat) key:vec2u,
    @location(6) metric:vec4f, // basal circumference, taper ratio, axial metres, cap fan
}
// A triangle's plane stays visible through the bevel. Use chart positions
// instead of screen derivatives, including the cap fans and the post corners.
fn facet_normal(i:u32,p:vec3f,n:vec3f)->vec3f {
    let first=i-i%3u;
    let a=textureLoad(Rest,solid_index(first+(i+1u)%3u).px,0).xyz;
    let b=textureLoad(Rest,solid_index(first+(i+2u)%3u).px,0).xyz;
    let face=ns_unit(cross(a-p,b-p),n);
    return select(-face,face,dot(face,n)>0.);
}
fn solid_vertex(i:u32)->SolidV {
    let m=solid_index(i);
    let a=textureLoad(Rest,m.px,0);
    let b=textureLoad(Rest,m.px+vec2i(1,0),0);
    var p=a.xyz;
    var uv=m.uv;
    var axis=RS_Y;
    var n=b.xyz;
    var metric=vec4f(1.,1.,uv.y,0.);
    var above_ground=0.;
    if m.k>=4u && m.k<=6u {
        var r_base=.245;
        var r_local:f32;
        var h_actual:f32;
        if m.k==6u {
            axis=log_dir(uv.y);
            let delta=p-log_axis(uv.y);
            h_actual=log_arc(uv.y)+dot(axis,delta);
            r_local=length(delta-axis*dot(axis,delta));
        } else {
            let id=TREES[m.id+select(0u,4u,m.k==5u)];
            let tree=ns_tree(id);
            r_base=tree.radius;
            // The broken snag rim has a different rest height at each azimuth.
            h_actual=max(0.,p.y-tree.base.y);
            above_ground=p.y-valley(p.xz);
            r_local=length(p-trunk_axis(tree,id,h_actual));
            axis=rs_unit(trunk_axis(tree,id,h_actual+.05)-trunk_axis(tree,id,h_actual-.05));
        }
        // Classify the whole fan, including its rim. A pole-only flag interpolates
        // bark into half of every end-grain triangle.
        metric=vec4f(RS_TAU*r_base,r_base/max(.04,r_local),h_actual,f32(m.cap));
        if m.cap {
            uv.x=select(r_local,0.,i%3u==0u);
            n=select(-axis,axis,uv.y>.5);
            if uv.y>.5 && (m.k==6u || (m.k==5u && TREES[m.id+4u]==5u)) {
                n=facet_normal(i,p,n);
            }
        }
    }
    if m.k==10u { p+=sway(uv.y); }
    if m.k==7u { n=rs_unit(mix(n,facet_normal(i,p,n),.32)); }
    if m.k==9u { n=rs_unit(mix(n,facet_normal(i,p,n),.90)); }
    if m.k==1u || m.k==2u { n=rs_unit(mix(n,facet_normal(i,p,n),.06)); }
    return SolidV(vec4f(0),p,n,uv,vec3f(a.w,b.w,above_ground),axis,vec2u(m.k,m.id),metric);
}
@vertex fn solid_vs(@builtin(vertex_index) i:u32)->SolidV {
    var f=solid_vertex(i);
    f.clip=project(camera(),f.p);
    return f;
}
@vertex fn mirror_solid_vs(@builtin(vertex_index) i:u32)->SolidV {
    var f=solid_vertex(i);
    f.clip=pm_clip(ns_mirror(camera()),f.p);
    return f;
}

fn flame(p:vec3f,v:vec3f)->vec3f {
    var trans=1.;
    var emission=vec3f(0);
    for(var i=0;i<12;i++) {
        let q=p-NS_SHRINE_BASE-(f32(i)+.5)*.008*v;
        let t=saturate((q.y-.582)/.244);
        let spine=sway(t).xz+.006*vec2f(sin(10.*t+seconds()*6.),cos(6.*t));
        let r=length(q.xz-spine)/max(.001,.049*sin(RS_PI*(.044+.933*t))*(1.29-.92*t));
        let core=exp(-5.8*r*r-5.4*(t-.39)*(t-.39));
        let mantle=exp(-2.3*r*r)*(1.-smoothstep(.49,1.,t));
        let a=.34*saturate(1.-r*r);
        let color=NS_FLAME_COL*(.61+2.29*mantle)+core*vec3f(6.,3.6,1.27);
        emission+=trans*a*color;
        trans*=1.-a;
    }
    return flicker()*(emission+.30*trans*NS_FLAME_COL);
}
fn duff(xz:vec2f,fp:f32)->vec3f {
    let stain=cw_value_noise2(xz*2.9+.45*cw_value_noise2(xz*1.48));
    let macro_mat=cw_value_noise2(xz*.72+.35*cw_value_noise2(xz*1.9));
    var body=mix(vec3f(.015,.011,.008),vec3f(.044,.028,.016),stain);
    let far_mottle=mix(.72,1.18,macro_mat)*(.85+.30*cw_value_noise2(xz*5.8));
    body*=mix(1.,far_mottle,1.-smoothstep(.18,.40,fp));
    if fp>=.034 { return body; }
    // Fallen needles sit in short aligned drifts, with a different heading in each pocket.
    let p=xz*10.;
    let seed=cw_hash2(floor(p));
    let a=RS_TAU*(.24*seed.x+cw_value_noise2(.19*floor(p)));
    let d=vec2f(cos(a),sin(a));
    let q=fract(p)-.5+.16*(seed-.5);
    let stem=abs(dot(q,vec2f(-d.y,d.x)));
    let width=.019+fp*5.;
    let fibre=(1.-smoothstep(.0,width,stem))*(1.-smoothstep(.13,.38,abs(dot(q,d))));
    return body+vec3f(.095,.052,.022)*fibre*(.019/width)*(1.-smoothstep(.01,.034,fp));
}
// The healed rim and exposed centre displace the same metric chart. Keep
// the derivative in that chart so cn_bark can pull it back with the fibre.
fn healed_knot(f:SolidV,period:f32)->BarkCut {
    if f.key.x!=4u || (f.key.y!=0u && f.key.y!=3u) { return BarkCut(); }
    let center=select(vec2f(.174,1.9),vec2f(.338,2.2),f.key.y==3u);
    let delta=vec2f(period*(fract(f.uv.x-center.x+.5)-.5),f.metric.z-center.y);
    let radius=vec2f(.085,.134);
    let r=length(delta/radius);
    if r>=1.9 { return BarkCut(); }
    let rim=exp(-wh_sq((r-1.)/.29));
    let hollow=exp(-wh_sq(r/.60));
    let slope=(-.012*2.*(r-1.)*rim/wh_sq(.29)+.018*2.*r*hollow/wh_sq(.60))
              *delta/(radius*radius*max(.001,r));
    return BarkCut(.012*rim-.018*hollow,slope,hollow,rim,.32*hollow);
}

fn lichen(p:vec3f,fp:f32)->f32 {
    let keep=1.-smoothstep(.012,.036,fp);
    if keep==0. { return 0.; }
    let cluster=grain3(9.6*p+.32*grain3(24.*p));
    let edge=cluster+.16*(grain3(48.*p)-.5);
    let aa=.021+2.7*fp;
    let crust=smoothstep(.734-aa,.734+aa,edge);
    let margin=1.-smoothstep(.76,.81+aa,edge);
    return keep*crust*(.47+.43*margin);
}

fn bark_surface(f:SolidV,hit:CnHit)->ContinuumTexel {
    let ax=rs_unit(f.axis);
    let n=hit.ng;
    let fp=hit.fp.width_m;
    if f.metric.w>.5 {
        // The broken cap fan interpolates radius from its pole. The growth
        // rings disappear at the projected Nyquist limit, leaving heartwood.
        let r=f.uv.x;
        let ring=.5+.5*sin(427.*r+2.2*grain3(11.*f.p))*(1.-smoothstep(.004,.012,fp));
        let sap=smoothstep(.14,.23,r);
        let wood=mix(vec3f(.120,.056,.025),vec3f(.264,.167,.085),.39*ring+.61*sap);
        return ContinuumTexel(vec4f(wood,.86),vec4f(0,0,0,.60),vec4f(0));
    }

    // Position, patch keys and wound events all close after one turn.
    // dP/dU compensates for rounding the circumference and for local taper.
    let span=cn_slot_span_m(CN_SLOT_BARK).x;
    let tiles=max(1.,round(f.metric.x/span));
    let period=tiles*span;
    let local_radius=f.metric.x/(RS_TAU*f.metric.y);
    let tu=rs_unit(cross(n,ax));
    let tv=rs_unit(cross(tu,n));
    let tangent=mat2x3f(tu*(RS_TAU*local_radius/period),tv);
    let stem=CnStem(vec3f(fract(f.uv.x)*period,f.metric.z,local_radius),tangent,
                    period,CHARTS[f.key.x].z,healed_knot(f,period),f.key.x==4u);
    var t=cn_bark(hit,stem);
    // cn_bark encodes aperture as 1 - .46*.52*opening. Merge the macro
    // cleft with that aperture before evaluating visibility exactly once.
    let aperture=saturate((1.-t.pigment_phase.a)/(.46*.52));
    let cleft=max(aperture,.87*f.mask.y);
    let ridge=t.second_mask.w*(1.-cleft);
    let frost=grain3(f.p*vec3f(5.3,1.1,5.3));
    var pigment=mix(t.pigment_phase.rgb,vec3f(.184,.178,.168),.42*ridge*frost);
    if f.key.x==6u {
        // The dorsal strip lost its bark in the fall. Exposed fibres run
        // with the bowed log and stop where the damp blanket takes over.
        let strip=smoothstep(.54,.79,n.y+.31*(frost-.5))*(1.-smoothstep(.29,.72,hit.retention));
        pigment=mix(pigment,vec3f(.248,.157,.079)*(.72+.49*frost),.88*strip);
    } else {
        let low=1.-smoothstep(.55,2.5,f.mask.z);
        pigment=mix(pigment,vec3f(.201,.210,.159),low*lichen(f.p,fp)*(1.-cleft));
    }
    t.pigment_phase=vec4f(pigment,mix(1.,.18,cleft));
    t.slope_height_r4.w=max(t.slope_height_r4.w,.80*.80*.80*.80);
    if f.key.x!=6u {return standing_grain(t,hit,stem);}
    return t;
}

fn stone_surface(f:SolidV,hit:CnHit)->ContinuumTexel {
    let k=f.key.x;
    let dressed=k>=7u;
    // Quarry offsets belong to each block. Keep the macro joints local in
    // metres even at the far bend, without moving the moss or the waterline.
    var block=hit;
    if dressed { block.p_m-=NS_SHRINE_BASE; }
    else if k<=2u { block.p_m-=ns_boulder(ROCKS[f.key.y+select(0u,6u,k==2u)]).center; }
    var t=cn_granite(block,dressed,select(.58,.18,dressed));
    var color=t.pigment_phase.rgb;
    var ao=t.pigment_phase.a;
    if dressed {
        let y=block.p_m.y;
        let foot=1.-smoothstep(.006,.082,y);
        let fascia=select(0.,smoothstep(3.,6.,28.*f.uv.y)*(1.-smoothstep(9.,11.,28.*f.uv.y)),k==8u);
        let under=max(foot,fascia*saturate(-hit.ng.y));
        let rain=grain3(f.p*vec3f(43,4,43));
        let streak=fascia*smoothstep(.47,.82,rain);
        color*=vec3f(.86,.90,.93)*(1.-.28*streak);
        ao*=1.-.32*under;
        let crust=lichen(f.p,hit.fp.width_m)*(1.-.63*streak);
        color=mix(color,vec3f(.218,.230,.177),crust);
        t.second_mask.w*=1.-crust;
    } else {
        let slate=mix(vec3f(.78,.85,.91),vec3f(1.02,1.06,1.10),grain3(3.1*f.p));
        color*=.72*slate;
        if k==3u { color*=mix(vec3f(.61,.72,.82),vec3f(1.25,1.14,1.02),rnd(f.key.y)); }
        let crack=BEDDING_STRENGTH*fault(f.p);
        ao*=f.mask.y*(1.-.47*crack);
    }
    t.pigment_phase=vec4f(color,ao);
    return t;
}

// The cobbles lie on a tilted bed. Their pole records give the exact sunk
// centre, avoiding a second procedural terrain solve per sand fragment.
fn cobble_visibility(p:vec3f,n:vec3f)->f32 {
    let row=i32(floor(2.*(p.z+8.)));
    let g=CHARTS[3];
    var occ=0.;
    for(var i=u32(clamp(row-1,0,24))*4u;i<u32(clamp(row+2,0,24))*4u;i++) {
        let stone=cobble(i);
        let radius=sqrt(stone.z*stone.w);
        let d=distance(stone.xy,p.xz);
        if d>2.4*radius { continue; }
        let a=textureLoad(Rest,address(record(g,i,vec2u(0))),0).xyz;
        let b=textureLoad(Rest,address(record(g,i,vec2u(0,g.w+2u))),0).xyz;
        let delta=.5*(a+b)-p;
        let dir=ns_unit(delta,n);
        let s=min(1.,radius/max(.001,length(delta)));
        let value=sphere_occlusion(clamp(dot(n,dir),-1.,1.),s);
        occ+=value*(1.-smoothstep(1.55,2.4,d/radius));
    }
    return 1.-min(.78,occ);
}
fn ground_surface(f:SolidV,hit:CnHit)->ContinuumTexel {
    let fp=hit.fp.width_m;
    let sediment=1.-smoothstep(.072,.31,hit.clearance_m);
    var color=duff(f.p.xz,fp);
    var rough=.86;
    var ao=f.mask.y;
    var slope=vec2f(0);
    if sediment>0. {
        let sand=stream_sand(f.p,hit.ng,hit.clearance_m,fp,17u);
        let rock=vec3f(dot(sand.albedo,vec3f(.2126,.7152,.0722)));
        let gravel=mix(sand.albedo,rock,.69)*vec3f(.76,.84,.92);
        color=mix(color,gravel,sediment);
        rough=mix(rough,sand.rough,sediment);
        ao*=mix(1.,sand.cavity*cobble_visibility(f.p,hit.ng),sediment);
        let ns=transpose(continuum_surface_frame(hit.ng))*sand.normal;
        slope=-sediment*ns.xy/max(.08,ns.z);
    }
    return ContinuumTexel(vec4f(color,ao),vec4f(slope,0.,pow(rough,4.)),vec4f(slope.xxy*slope.xyy,0.));
}

fn substrate(f:SolidV,hit:CnHit)->CnSurface {
    var base:ContinuumTexel;
    var mica=0.;
    var cover=hit.retention;
    let k=f.key.x;
    switch k {
        case 0u: { base=ground_surface(f,hit); }
        case 4u,5u,6u: {
            base=bark_surface(f,hit);
            if k!=6u && f.metric.w<.5 {
                let tuft=grain3(4.7*f.p)+.28*hit.ng.y;
                let shoulder=1.-smoothstep(.4,1.85,f.mask.z);
                let damp=1.-smoothstep(1.45,4.2,f.mask.z);
                let split=1.-base.pigment_phase.a;
                cover=max(cover,(.45*shoulder+.67*damp*split)*smoothstep(.29,.76,tuft));
            }
        }
        default: {
            base=stone_surface(f,hit);
            mica=.14*base.second_mask.w;
            if k==7u {
                let skirt=1.-smoothstep(.006,.082,f.p.y-NS_SHRINE_BASE.y);
                cover=max(cover,skirt*smoothstep(.18,.78,grain3(8.5*f.p)+.22*hit.ng.y));
            }
        }
    }
    // Represent the live edge once, then blend the raw moments. This
    // keeps partly covered mineral flakes from glinting through velvet.
    if cover>.025 {
        let edge=.29*(grain3(14.7*f.p)-.5);
        cover=smoothstep(.11,.61,cover+edge)*smoothstep(.013,.116,hit.clearance_m);
    } else { cover=0.; }
    var pad=cn_moss(hit,cover);
    if cover>0. {
        let old=smoothstep(.29,.73,grain3(4.8*f.p)+.16*(grain3(16.*f.p)-.5));
        let hue=mix(vec3f(.55,.71,.76),vec3f(.91,.73,.52),old);
        pad.pigment_phase=vec4f(hue*pad.pigment_phase.rgb,pad.pigment_phase.a);
    }
    var flake=hit.ng;
    if mica>0. {
        let micro=continuum_surface_frame(hit.ng)*rs_unit(vec3f(-base.slope_height_r4.xy,1));
        let gain=continuum_band_gain(hit.fp.width_m,190.,850.);
        flake=rs_unit(mix(micro,hit.ng,.28*gain));
    }
    return cn_finish(hit,base,pad,cover,mica,flake);
}

fn solid_light(f:SolidV,cam:SrCam,view_size:vec2f)->OpaqueLight {
    let p=f.p;
    let dist=distance(cam.eye,p);
    let v=rs_unit(cam.eye-p);
    let k=f.key.x;
    if k==10u { return opaque_light(flame(p,v),dist,vec3f(0),v); }
    let n=rs_unit(f.n);
    let fp=cn_world_fp_to_mf(aniso_world_fp(cam.eye,cam.fwd,cam.right,cam.up,
                               cam.tan_half_fov,cam.near_z,view_size,p,n));
    let mean=ns_water_mean_y(p.z);
    let bank=abs(p.x-ns_creek_x(p.z))-ns_creek_half_width(p.z);
    let tide=1.-smoothstep(.25,.72,bank);
    var h=p.y-mean;
    if h<.46 && tide>0. { h=p.y-waterline(p.xz); }
    let wood=k>=4u && k<=6u;
    let skirt=select(0.,1.-smoothstep(.02,.45,f.mask.z),k==4u || k==5u);
    let seed=hash_u(7919u*k+f.key.y+37u);
    let hit=CnHit(p,n,fp,seed,p.y-mean,skirt,f.mask.x);
    let m=substrate(f,hit);
    let pore=saturate(.5+16.*m.height_m);
    var wet=ri_wet_shelf(h,pore,.76*skirt,tide);
    // stream_sand already includes the saturation of its pores.
    if k==0u { wet.x*=smoothstep(.072,.31,p.y-mean); }
    wet.y*=mix(.44,.79,pore)*(1.-.86*m.moss);
    let gi=cg_sample_biased(Bounce,Opening,Linear,p,n,select(.15,.27,wood));
    let n_ind=rs_unit(mix(n,m.normal,.72));
    var ambient=ns_ambient(gi,n_ind);
    var l=NS_SUN_DIR;
    let visible=shadow(p,n);
    var direct=visible*NS_SUN_COL;
    if h<0. && tide>0. {
        let bent=-refract(-NS_SUN_DIR,RS_Y,CW_ETA_AIR_TO_WATER);
        let entry=p-bent*(h/bent.y);
        let vis=min(shadow(entry,RS_Y),visible);
        let foam=textureLoad(Wave,clamp(vec2i(round((entry.xz-WAVE_ORIGIN)/.05)),vec2i(0),vec2i(255,511)),0).g;
        var gain=1.;
        if vis>0. && fp.width_m<.05 {
            gain=ri_caustic(Wave,p,n,NS_SUN_DIR,WAVE_ORIGIN,.05,mean,grade(p.z),fp.width_m);
        }
        let flux=(1.-sr_fresnel_water(NS_SUN_DIR.y))*NS_SUN_DIR.y/bent.y;
        let filtered=NS_SUN_COL*vis*gain*flux*(1.-foam)*exp(DOWNWELLING*(h/bent.y));
        let film=smoothstep(0.,.019,-h);
        l=rs_unit(mix(l,bent,film));
        direct=mix(direct,filtered,film);
        ambient*=mix(vec3f(1),WATER_IOR*WATER_IOR*exp(DOWNWELLING*h),film);
    }
    let lamp=ns_lantern_light(p,n_ind);
    let sun=direct*smoothstep(-.04,.06,dot(n,l));
    let half_dir=ns_unit(v+l,n);
    let nv=saturate(dot(m.normal,v));
    if k==7u && p.y-NS_SHRINE_BASE.y>.527 {
        // Bronze receives a coloured specular lobe and no diffuse stone.
        let bronze=vec3f(.21,.098,.033);
        let spec=continuum_smooth_ggx_lobe(transpose(continuum_surface_frame(m.normal))*v,
                                         transpose(continuum_surface_frame(m.normal))*l,.37,bronze);
        let env=ambient*mix(bronze,vec3f(1),pow(1.-nv,5.))/RS_PI;
        return opaque_light(env+sun*spec*saturate(dot(m.normal,l))+lamp*bronze/RS_PI,dist,env,n);
    }

    // The dry-sky lobe is reserved for ridge crowns. hp_lit_sheen applies
    // visibility once to this indirect component, including the film return.
    let ridge=select(0.,(1.-f.mask.y)*(1.-m.moss)*(1.-f.metric.w),wood);
    let hp=HpSample(m.albedo,m.ao,vec2f(0),m.rough,pore);
    var bounce=hp_lit_sheen(hp,m.normal,n,v,l,vec3f(0),ambient,NS_SKY_COL,gi.opening,wet,
                            vec3f(.16,.16,.15)*ridge,.86);
    let velvet=m.moss*(1.-.68*wet.x)*op_zeltner_albedo(nv,.54);
    bounce+=vec3f(.19,.18,.063)*velvet*ambient*(m.ao/RS_PI);

    let f0=mix(.04,.0035,wet.x);
    let rho=m.albedo*(1.-.58*wet.x);
    let diffuse=rho*((1.-f0)/RS_PI);
    var beam=diffuse*saturate(dot(m.normal,l))+hp_ggx(m.normal,v,l,half_dir,m.rough,f0);
    if m.flake_area>0. && visible>0. {
        // The library mixes the reciprocal projected flake and host BRDFs
        // by area, so sparkling mica replaces part of the mineral lobe.
        let granite=GraniteSurface(rho,m.normal,m.rough,m.flake_n,m.flake_area,m.height_m);
        beam=continuum_granite_direct(granite,v,l);
    }
    var local=diffuse*lamp;
    if wet.y>0. {
        let film_n=rs_unit(mix(n,m.normal,.25));
        let fv=hp_fresnel(.02037,dot(film_n,v));
        let fl=hp_fresnel(.02037,dot(film_n,l));
        let coat=hp_ggx(film_n,v,l,half_dir,wet.z,.02037);
        beam=mix(beam,beam*((1.-fv)*(1.-fl))+coat,wet.y);
        local*=1.-wet.y*fv;
    }
    return opaque_light(bounce+sun*beam+local,dist,bounce,n);
}
@fragment fn solid_fs(f:SolidV)->OpaqueLight {
    return solid_light(f,camera(),resolution());
}
@fragment fn mirror_solid_fs(f:SolidV)->@location(0) vec4f {
    let m=ns_mirror(camera());
    // Preserve ordinary perspective depth for pm_trace. The actual surface
    // also rises through the two riffles above the pool's reflection plane.
    if pm_signed_dist(m.plane,f.p) < -PM_CLIP_MARGIN || f.p.y<waterline(f.p.xz) { discard; }
    return solid_light(f,m.cam,ceil(.5*resolution())/m.guard).color;
}


struct LeafV {
    @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
    @location(2) axis:vec3f, @location(3) uv:vec2f, @location(4) attr:vec4f,
    @location(5) @interpolate(flat) tag:u32,
}
fn is_stem(organ:u32)->bool {
    return organ==14u || organ==15u || organ==18u || organ==19u;
}

// Only the eye supplies a nonzero view height. Keep the physical girth in
// the sun and reflection passes, and use the same wind at every graft.
fn bent_vertex(i:u32,cam:SrCam,view_h:f32)->LeafV {
    let q=i/6u;
    let corner_id=array(0u,1u,2u,0u,2u,3u)[i%6u];
    var first=q;
    var instance=0u;
    var transform:PlantPose;
    if q>=CEDAR.x {
        let g=batch(q);
        instance=g.z+(q-g.x)/g.w;
        transform=InstRead[instance];
        first=u32(transform.up.w)+(q-g.x)%g.w;
    }
    let row=FloraRead[4u*first+corner_id];
    var p=row.p;
    var n=rs_oct_unpack(row.normal_oct);
    var axis=rs_oct_unpack(row.axis_oct);
    var attr=unpack4x8unorm(row.attr);
    var tag=row.tag;
    var frame_local:mat3x3f;
    if q>=CEDAR.x {
        let x=transform.along.xyz;
        let y=transform.up.xyz;
        frame_local=mat3x3f(x,y,cross(x,y));
        p=transform.origin.xyz+transform.origin.w*(frame_local*p);
        n=frame_local*n;
        axis=frame_local*axis;
        attr.x+=transform.along.w;
        tag^=(hash_u(instance)&65535u)<<8u;
        if transform.origin.w==0. { tag=0u; }
    }
    let b=rs_bent(p,n,axis,attr.x,seconds());
    let organ=tag&255u;
    var pos=b.p;
    if is_stem(organ) {
        let strip=attr.w>0.;
        attr.w=1.;
        if view_h>0. {
            // XOR pairs 00 with 10 and 11 with 01 on the very same ring.
            let mate=FloraRead[4u*first+(corner_id^1u)];
            var pm=mate.p;
            var wind=unpack4x8unorm(mate.attr).x;
            if q>=CEDAR.x {
                pm=transform.origin.xyz+transform.origin.w*(frame_local*pm);
                wind+=transform.along.w;
            }
            let p_mate=rs_bent(pm,n,axis,wind,seconds()).p;
            var widened:vec4f;
            if organ==14u || strip {
                // A hexagon's chord is a radius. A flat cedar petiole spans
                // its full width and must expand in-plane, along the chord.
                let delta=b.p-p_mate;
                let radial=select(b.n,rs_unit(delta),strip);
                let along=select(b.axis,rs_unit(cross(radial,b.n)),strip);
                widened=cf_clamp_stem_width_explicit(b.p,radial,along,length(delta)*select(1.,.5,strip),
                    cam.eye,cam.fwd,cam.tan_half_fov,cam.near_z,view_h,CF_STEM_MIN_PX);
            } else {
                widened=cf_clamp_stem_width(b.p,b.n,b.axis,p_mate,organ,
                    cam.eye,cam.fwd,cam.tan_half_fov,cam.near_z,view_h);
            }
            pos=widened.xyz;
            attr.w=widened.w;
        }
    }
    return LeafV(vec4f(2,2,2,1),pos,b.n,b.axis,unpack2x16unorm(row.uv16),attr,tag);
}
fn leaf_cutout(tag:u32,uv:vec2f,du:vec2f)->bool {
    let key=(tag>>8u)&65535u;
    let aa=max(du.x,du.y);
    switch (tag&255u) {
        case 9u: { return cf_cedar_scale_mask(uv,key,aa)<.5; }
        case 10u: { return cf_redwood_needle_mask(uv,aa)<.5; }
        case 2u: { return cf_fern_tooth_alpha(uv,rs_hand(key),CF_FERN_TEETH,4.,aa)<.5; }
        case 8u: {
            let loss=.06*(1.+cos(31.41593*uv.y))*(1.-smoothstep(.12,.42,aa));
            return abs(2.*uv.x-1.)>1.-loss;
        }
        default: { return false; }
    }
}
struct LeafShadowV {
    @builtin(position) clip:vec4f, @location(0) uv:vec2f,
    @location(1) @interpolate(flat) tag:u32,
}
@vertex fn leaf_shadow_vs(@builtin(vertex_index) i:u32)->LeafShadowV {
    let f=bent_vertex(i,SrCam(),0.);
    return LeafShadowV(select(f.clip,ns_sun_clip(f.p),f.tag!=0u),f.uv,f.tag);
}
@fragment fn leaf_shadow_fs(f:LeafShadowV) {
    if leaf_cutout(f.tag,f.uv,fwidth(f.uv)) { discard; }
}
@vertex fn leaf_vs(@builtin(vertex_index) i:u32)->LeafV {
    let cam=camera();
    var f=bent_vertex(i,cam,resolution().y);
    if f.tag!=0u { f.clip=project(cam,f.p); }
    return f;
}
@vertex fn mirror_leaf_vs(@builtin(vertex_index) i:u32)->LeafV {
    let m=ns_mirror(camera());
    var f=bent_vertex(i,m.cam,0.);
    if f.tag!=0u { f.clip=pm_clip(m,f.p); }
    return f;
}

// Linear reflectance, optical thickness (mm) and cuticle roughness.
struct Tissue { rho:vec3f, mm:f32, rough:f32 }
fn species(organ:u32,age:f32,u:f32,tip:f32)->Tissue {
    switch organ {
        case 1u,2u: {
            let fresh=mix(vec3f(.096,.197,.034),vec3f(.033,.112,.024),age);
            return Tissue(fresh*(.78+.27*tip),.135+.055*age,.48);
        }
        case 4u: { return Tissue(mix(vec3f(.024,.078,.028),vec3f(.074,.157,.044),u),.26,.43); }
        case 7u,8u: { return Tissue(mix(vec3f(.042,.103,.026),vec3f(.105,.179,.044),u),.185,.52); }
        case 9u: {
            let scale=mix(vec3f(.042,.101,.030),vec3f(.119,.202,.061),u);
            return Tissue(scale*(.86+.39*tip),.21-.054*tip,.56);
        }
        case 10u: {
            let needle=mix(vec3f(.031,.086,.036),vec3f(.092,.166,.045),u);
            return Tissue(needle*(.89+.35*tip),.23-.057*tip,.59);
        }
        case 16u: { return Tissue(mix(vec3f(.068,.028,.009),vec3f(.177,.086,.024),u),0.,.85); }
        case 17u: { return Tissue(vec3f(.69,.54,.37),.11,.61); }
        case 18u: { return Tissue(mix(vec3f(.056,.079,.022),vec3f(.104,.137,.038),u),0.,.64); }
        default: { return Tissue(mix(vec3f(.058,.033,.017),vec3f(.129,.067,.032),u),0.,.84); }
    }
}

// fern_bank's anisotropic GGX, cosine weighted. The axis of broader
// scatter is transverse to the veins. Keep the product of widths fixed.
fn leaf_gloss(n:vec3f,across:vec3f,v:vec3f,l:vec3f,r:f32,f0:f32)->f32 {
    let nl=saturate(dot(n,l));
    let nv=max(.011,dot(n,v));
    if nl<=0. { return 0.; }
    let u=rs_side(n,across);
    let axes=transpose(mat2x3f(u,cross(n,u)));
    let scale=r*r*vec2f(1.51,1./1.51);
    let h=ns_unit(v+l,n);
    let stretched=(axes*h)/scale;
    let nh=saturate(dot(n,h));
    let term=dot(stretched,stretched)+nh*nh;
    let vs=(axes*v)*scale;
    let ls=(axes*l)*scale;
    let vis=nl*sqrt(nv*nv+dot(vs,vs))+nv*sqrt(nl*nl+dot(ls,ls));
    let fresnel=f0+(1.-f0)*pow(1.-saturate(dot(v,h)),5.);
    return .5*fresnel*nl/max(1e-7,RS_PI*vis*term*term*scale.x*scale.y);
}

fn shade_leaf(f:LeafV,cam:SrCam,view_h:f32,clearance:f32)->OpaqueLight {
    // Take derivatives before clipping so even a grazing reflection has
    // the same pinna margins, midrib direction and dewdrop positions.
    let dx=dpdx(f.p);
    let dy=dpdy(f.p);
    let ux=dpdx(f.uv);
    let uy=dpdy(f.uv);
    let du=abs(ux)+abs(uy);
    if clearance<0. || leaf_cutout(f.tag,f.uv,du) { discard; }
    let organ=f.tag&255u;
    let key=(f.tag>>8u)&65535u;
    let age=f32(f.tag>>24u)/255.;
    let u=rnd(key);
    let v=rs_unit(cam.eye-f.p);
    let g=rs_unit(f.n);
    let underside=dot(g,v)<0.;
    let ng=select(g,-g,underside);
    let fp=hp_footprint(1./f.clip.w,cam.tan_half_fov,view_h,dot(ng,v));
    let material=select(organ,16u,organ==18u && age==1.);
    let leaf=species(material,age,u,f.uv.y);
    var rho=leaf.rho;
    var n=ng;
    var n_ind=ng;
    var rough=leaf.rough;
    var tau=vec3f(0);
    var across=vec3f(0);
    var film=0.;
    var rind=0.;
    if organ==14u {
        let r=.25*f.attr.z;
        let tu=rs_unit(cross(g,f.axis));
        let tv=cross(tu,g);
        let fibre=rs_bark_fibers(f.uv.x,32.*f.uv.y,r,max(r,age),fp,key);
        n=rs_unit(g-fibre.x*tu-fibre.y*tv);
        n=select(n,-n,underside);
        n_ind=rs_unit(mix(ng,n,.72));
        rind=fibre.z;
        rho=mix(vec3f(.135,.052,.022),vec3f(.17,.166,.158),rind);
    } else if leaf.mm>0. {
        let sign_uv=sign(ux.x*uy.y-ux.y*uy.x);
        across=rs_side(ng,ns_unit(sign_uv*(dx*uy.y-dy*ux.y),f.axis));
        let along=rs_side(ng,ns_unit(sign_uv*(dy*ux.x-dx*uy.x),cross(ng,across)));
        let x=2.*f.uv.x-1.;
        let rib=(1.-smoothstep(.019,.095,abs(x)))*(1.-smoothstep(.08,.47,du.x));
        let mm=leaf.mm+.071*rib;
        tau=.42*exp(-vec3f(7.7,4.15,11.8)*mm);
        if organ==17u { tau=vec3f(.23,.18,.105); }
        let fern=organ==1u || organ==2u;
        if fp<.015 && (fern || organ==4u || organ==7u || organ==8u) {
            let base=UnderstoryLeaf(rho,tau,rough,rib);
            let skin=cuticle(base,f.uv,select(4u,0u,fern),age,u,du,underside);
            let keep=1.-smoothstep(.010,.015,fp);
            let slope=skin.slope*keep;
            n=rs_unit(ng-across*slope.x-along*slope.y);
            rho=mix(rho,skin.tissue.albedo,keep);
            tau=mix(tau,skin.tissue.transmission,keep);
            rough=max(.38,mix(rough,skin.tissue.rough,keep));
            film=skin.film*keep;
        }
        if organ==4u {
            // Subtract the existing two-column camber before adding the
            // gull-wing slope. The sheet bends the same way on both sides.
            let fold=(cf_salal_midrib_grad(x)-.29*x)*(1.-smoothstep(.13,.52,du.x));
            n=rs_unit(n-across*select(fold,-fold,underside));
        }
        n_ind=rs_unit(mix(ng,n,.6));
    }
    if is_stem(organ) { rho=cf_stem_coverage_lift(rho,f.attr.w,vec3f(.044,.034,.021)); }
    let a=cg_sample(Bounce,Opening,Linear,f.p+.02*ng,ng);
    let l=NS_SUN_DIR;
    let nl=dot(n,l);
    let sun=NS_SUN_COL*shadow(f.p,select(-ng,ng,dot(ng,l)>0.));
    var ambient=rho*ns_ambient(a,n_ind);
    var direct=rho*(ns_lantern_light(f.p,n)+sun*max(0.,nl));
    var spec=vec3f(0);
    if leaf.mm>0. {
        let b=cg_sample(Bounce,Opening,Linear,f.p-.02*ng,-ng);
        ambient+=tau*ns_ambient(b,-n_ind);
        direct+=tau*(ns_lantern_light(f.p,-n)+sun*max(0.,-nl));
        let sheen=leaf_gloss(n,across,v,l,max(.38,rough-.092*film),mix(.028,.021,film));
        let sky=ns_unit(a.moment,RS_Y);
        let gloss=leaf_gloss(n,across,v,sky,max(.47,rough),.028);
        spec=.36*sun*min(.16,sheen)+NS_SKY_COL*a.opening*min(.10,gloss);
    } else if organ==14u {
        let rim=pow(1.-saturate(dot(n,v)),3.);
        spec=NS_SKY_COL*vec3f(.16,.16,.15)*(.26*rim*rind*a.opening);
    }
    let density=mix(.61,1.,f.attr.y)/RS_PI;
    return opaque_light((ambient+direct)*density+spec,distance(f.p,cam.eye),ambient*density,ng);
}
@fragment fn leaf_fs(f:LeafV)->OpaqueLight {
    return shade_leaf(f,camera(),resolution().y,1.);
}
@fragment fn mirror_leaf_fs(f:LeafV)->@location(0) vec4f {
    let m=ns_mirror(camera());
    let clearance=min(pm_signed_dist(m.plane,f.p),f.p.y-ns_water_mean_y(f.p.z));
    return shade_leaf(f,m.cam,.5*resolution().y/m.guard.y,clearance).color;
}
