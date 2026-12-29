// SPDX-License-Identifier: Apache-2.0
//@import "site_common.wgsl"
//@import "planting.wgsl"
//@import "water_and_finish.wgsl"
//@import "../../stdlib/botany/trunk_relief.wgsl"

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
        } else { stone=cobble(j-18u+start); }
        let r=min(stone.z,stone.w);
        let delta=ri_bank(xz,stone.xy,stone.zw,flow);
        lift=max(lift,delta);
        scour=min(scour,delta-.11*min(.2,r)*(1.-smoothstep(.32,1.,length(xz-stone.xy)/max(.24,1.55*r))));
        ao=min(ao,ri_contact_ao(xz,stone.xy,stone.zw+min(.34,.68*r)));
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
fn log_dir(t:f32)->vec3f { return rs_unit(LOG_END-LOG_START+RS_PI*cos(RS_PI*t)*LOG_BOW); }
fn timber_node(k:u32,id:u32,a:f32,v:f32,pole:bool)->vec4f {
    if k==6u {
        let axis=log_dir(v);
        let b=rs_side(axis,RS_Y);
        let r=.28-.07*v+.035*exp(-8.*v)+.012*cos(6.*a+3.*v)+.006*cos(9.*a-2.*v);
        return vec4f(log_axis(v)+select(r,0.,pole)*rs_turn(b,cross(b,axis),a),.79+.21*cos(6.*a+3.*v));
    }
    let t=ns_tree(id);
    let s=v*(.22+.78*v);
    let h=t.height*s;
    let u=a+RS_TAU*rnd(id+73u);
    var raw:vec2f;
    if k==4u { raw=cedar_fluted_bark_displacement(a,h,t.radius,id); }
    else {
        let fold=exp(-h/(1.75*t.radius))*(.27+.19*cos(5.*u));
        let rib=cos(6.*u+.28*h);
        raw=vec2f(t.radius*(fold+.041*rib+.018*cos(9.*u-.18*h)),.5-.5*rib);
    }
    let r=max(.18*t.radius,t.radius*(1.-.75*s)+(1.-.4*smoothstep(.78,1.,s))*raw.x);
    var p=trunk_axis(t,id,h);
    if id==5u && v==1. { p.y+=select(.48*cos(5.*u)+.26*sin(9.*u),-.68,pole); }
    return vec4f(p+select(r,0.,pole)*azimuth(a),1.-.42*raw.y);
}

fn post(i:u32)->vec3f { return .223*azimuth(1.265+f32(i)*RS_PI*.5); }
fn carving(k:u32,id:u32,j:u32,a:f32,pole:bool)->vec4f {
    let yaw=1.265-.25*RS_PI;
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
        case 8u: {
            ring=array(vec2f(.167,.920),vec2f(.273,.920),vec2f(.302,.936),vec2f(.302,.958),
                vec2f(.345,.971),vec2f(.524,.987),vec2f(.596,1.007),vec2f(.595,1.038),
                vec2f(.569,1.052),vec2f(.450,1.076),vec2f(.308,1.144),vec2f(.198,1.218),
                vec2f(.114,1.267),vec2f(.108,1.282),vec2f(.087,1.301),vec2f(.126,1.327),
                vec2f(.116,1.373),vec2f(.064,1.429),vec2f(.008,1.488))[j];
            let ridge=1.-abs(2.*fract(2.*a/RS_PI)-1.);
            let eave=smoothstep(.26,.60,ring.x);
            let hip=smoothstep(.104,.28,ring.x);
            ring.y+=.109*eave*pow(ridge,3.)+.026*hip*smoothstep(.77,1.,ridge);
            ring.x*=mix(1.,.795/max(abs(cos(a)),abs(sin(a))),hip);
        }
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
            let chip=grain3(p*19.)+.38*grain3(p*58.)-.69;
            p+=(radial+.58*RS_Y)*chip*select(.003,.007,k==8u && ring.x>.42);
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
    if i<58856u {
        let k=chart(i,0u);
        let g=CHARTS[k];
        let id=(i-g.x)/count(g);
        let offset=(i-g.x)%count(g);
        let xy=vec2i(vec2u(offset%(g.z+1u),offset/(g.z+1u)));
        let a=node(k,id,xy);
        let du=node(k,id,xy+vec2i(1,0)).xyz-node(k,id,xy-vec2i(1,0)).xyz;
        // Keep the long cap spoke out of the bevel normal at each end of a tube.
        let step_v=select(vec2i(1),vec2i(i32(xy.y>1),i32(xy.y<=i32(g.w))),k>=4u);
        let dv=node(k,id,xy+vec2i(0,step_v.y)).xyz-node(k,id,xy-vec2i(0,step_v.x)).xyz;
        let sign_v=select(1.,-1.,k>=1u && k<=3u);
        var normal=rs_unit(sign_v*cross(dv,du));
        if k!=0u && (xy.y==0 || xy.y==i32(g.w)+2) {
            normal=select(-1.,1.,xy.y>0)*sign_v*select(RS_Y,log_dir(f32(xy.y>0)),k==6u);
        }
        var retain=array(.53,1.,1.,.10,.47,.47,.96,0.,.28,0.,0.)[k];
        if k==0u {
            let bench=(a.xz-vec2f(2.76,-.40))/vec2f(1.88,2.30);
            retain+=.45*(1.-smoothstep(.46,1.,dot(bench,bench)));
        }
        var moss=0.;
        if retain>0. && normal.y>0. { moss=habitat(a.xyz,normal,retain); }
        p=vec4f(a.xyz,moss);
        n=vec4f(normal,a.w);
    }
    textureStore(RestOut,px,p);
    textureStore(RestOut,px+vec2i(1,0),n);
}
@compute @workgroup_size(64) fn grow_flora(@builtin(global_invocation_id) gid:vec3u) {
    if gid.x<10500u { InstWrite[gid.x]=placing(gid.x); }
    if gid.x>=126792u { return; }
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
    let t=saturate((p.z-LOG_START.z)/(LOG_END.z-LOG_START.z));
    var wood=distance(log_axis(t),p)-(.28-.07*t);
    for(var i=0u;i<20u;i++) {
        let tree=ns_tree(i);
        let h=p.y-tree.base.y;
        if h<0. || h>tree.height || distance(p.xz,tree.base.xz)>1.68 { continue; }
        let axis=trunk_axis(tree,i,h);
        let delta=p-axis;
        let uv=vec2f(fract(atan2(delta.z,delta.x+1e-9)/RS_TAU),(sqrt(.0484+3.12*h/tree.height)-.22)/1.56);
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
        for(var i=0u;i<152u;i++) {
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

struct SolidIndex { k:u32,id:u32,px:vec2i,uv:vec2f }
fn solid_index(i:u32)->SolidIndex {
    let k=chart(i/6u,1u);
    let g=CHARTS[k];
    let local=i/6u-g.y;
    let bands=g.w+u32(k!=0u);
    let id=local/(bands*g.z);
    let row=(local/g.z)%bands;
    var ij=vec2u(local%g.z,row+u32(k!=0u))+corner(i);
    // Pack the two fans into the last band. Each pole is one shared position.
    if row==g.w {
        let top=i%6u<3u;
        let axis=i%3u==0u;
        ij.x=select(local%g.z+u32((i%3u==1u)==top),0u,axis);
        ij.y=select(g.w+1u+u32(axis),u32(!axis),top);
    }
    let px=address(g.x+id*count(g)+ij.x+ij.y*(g.z+1u));
    let uv=vec2f(f32(ij.x)/f32(g.z),saturate((f32(ij.y)-1.)/f32(g.w)));
    return SolidIndex(k,id,px,uv);
}
@vertex fn solid_shadow_vs(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    return ns_sun_clip(textureLoad(Rest,solid_index(i).px,0).xyz);
}
@fragment fn depth_fs() {}

struct SolidV {
    @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
    @location(2) uv:vec2f, @location(3) mask:vec2f, @location(4) axis:vec3f,
    @location(5) @interpolate(flat) key:vec2u,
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
@vertex fn solid_vs(@builtin(vertex_index) i:u32)->SolidV {
    let m=solid_index(i);
    let a=textureLoad(Rest,m.px,0);
    let b=textureLoad(Rest,m.px+vec2i(1,0),0);
    var p=a.xyz;
    var uv=m.uv;
    var axis=RS_Y;
    if m.k>=4u && m.k<=6u {
        var radius=.25;
        if m.k==6u {
            axis=log_dir(uv.y);
            uv.y*=distance(LOG_START,LOG_END);
        } else {
            let id=TREES[m.id+select(0u,4u,m.k==5u)];
            let tree=ns_tree(id);
            radius=tree.radius;
            uv.y*=tree.height*(.22+.78*uv.y);
            axis=rs_unit(trunk_axis(tree,id,uv.y+.05)-trunk_axis(tree,id,uv.y-.05));
        }
        uv.x*=.512*max(1.,round(RS_TAU*radius/.512));
    }
    if m.k==10u { p+=sway(uv.y); }
    var n=b.xyz;
    if m.k>=7u && m.k<=9u { n=rs_unit(mix(n,facet_normal(i,p,n),select(.76,.94,m.k==9u))); }
    if m.k==1u || m.k==2u { n=rs_unit(mix(n,facet_normal(i,p,n),.34)); }
    return SolidV(project(camera(),p),p,n,uv,vec2f(a.w,b.w),axis,vec2u(m.k,m.id));
}

// Direct flux through the open firebox, plus diffuse return from the glowing
// stone lip. The latter reaches below the sill where a straight ray cannot.
fn ns_lantern_light(p:vec3f,n:vec3f)->vec3f {
    let d=p-NS_FLAME_POS;
    let rr=dot(d,d);
    if rr>5.76 { return vec3f(0); }
    let radius=length(d.xz);
    let upper=d.y>0.;
    let slope=select(.156,.240,upper)/max(.0001,abs(d.y));
    let rim=select(.295,.325,upper);
    let escape=smoothstep(rim-.052,rim+.049,slope*radius);
    var vis=mix(1.,escape,1.-smoothstep(.90,1.02,slope));
    for(var i=0u;i<4u;i++) {
        let off=post(i).xz;
        let t=dot(d.xz,off)/max(.00001,dot(d.xz,d.xz));
        if t>0. && t<.996 && t*d.y>=-.164 && t*d.y<=.25 {
            let penumbra=.006+.036*(1.-t);
            let width=.031-.016*t*d.y;
            vis*=smoothstep(width-penumbra,width+penumbra,distance(t*d.xz,off));
        }
    }
    let cosine=saturate(dot(n,rs_unit(-d)));
    // Keep the amber spill on the darker firebox stone without brightening the creek bank.
    let direct=vis*cosine*(1.+.46*(1.-smoothstep(.09,.30,rr)))/(.032+rr);
    let edge=vec3f(d.x,0,d.z)*(.285/max(.001,radius))-.15*RS_Y-d;
    let spill=(.24+.76*saturate(dot(n,rs_unit(edge))))/(.18+dot(edge,edge));
    let bounce=.246*spill*smoothstep(.08,.34,-d.y);
    let power=(direct+bounce)*flicker()*(1.-smoothstep(1.12,2.40,sqrt(rr)));
    return vec3f(.810,.301,.062)*power;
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
        let color=vec3f(.58,.124,.013)+mantle*vec3f(2.18,.68,.062)+core*vec3f(6.,3.6,1.27);
        emission+=trans*a*color;
        trans*=1.-a;
    }
    return flicker()*(emission+trans*vec3f(.29,.066,.009));
}
fn indirect(g:CgLight,p:vec3f,n:vec3f)->vec3f {
    // Convert hemispherical mean radiance once. The wick already supplies irradiance.
    return RS_PI*cg_indirect_irradiance(g,n,NS_SKY_COL)+ns_lantern_light(p,n);
}
fn duff(xz:vec2f,fp:f32)->vec3f {
    let stain=cw_value_noise2(xz*2.9+.45*cw_value_noise2(xz*1.48));
    let body=mix(vec3f(.029,.016,.009),vec3f(.107,.048,.019),stain);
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
    return body+vec3f(.137,.075,.031)*fibre*(.019/width)*(1.-smoothstep(.01,.034,fp));
}
fn substrate(f:SolidV,n:vec3f,v:vec3f,fp:f32,h:f32)->HpWorldSample {
    let k=f.key.x;
    if k>=4u && k<=6u {
        let m=hp_read(Pigment,Relief,Linear,1u,f.uv,fp);
        let t=rs_side(n,f.axis);
        let shade=rs_unit(n-cross(n,t)*m.slope.x-t*m.slope.y);
        return HpWorldSample(m.albedo*mix(.71,1.09,f.mask.y),m.ao,shade,m.rough,m.height);
    }
    let scale=select(1.,2.35,k>=7u);
    let page=select(0u,3u,k==0u);
    var m=hp_read_biplanar(Pigment,Relief,Linear,page,f.p*scale,n,v,fp*scale,select(.77,.27,k>=7u));
    switch k {
        case 0u: {
            // Keep the substrate fixed in the streambed as the optical interface passes over it.
            let sediment=1.-smoothstep(.072,.31,h);
            let humus=duff(f.p.xz,fp)*(.58+.81*m.height);
            m.albedo=mix(humus,m.albedo*vec3f(.38,.44,.51),sediment);
            m.rough=mix(.86,m.rough,sediment);
            if sediment>0. && fp>.032 {
                let gravel=hp_read(Pigment,Relief,Linear,4u,f.p.xz,fp);
                m.albedo=mix(m.albedo,.79*gravel.albedo,sediment*smoothstep(.032,.07,fp));
            }
            if sediment>0. && fp<.07 {
                let peb=ri_pebble3d(f.p,n,fp,sediment,m.albedo);
                m.n_shaded=rs_unit(m.n_shaded+peb.n_shaded-n);
                let detail=1.-smoothstep(.045,.07,fp);
                let toned=mix(peb.albedo,vec3f(.172,.163,.144),.23*sediment*peb.cover);
                m.albedo=mix(m.albedo,toned,detail);
                m.rough=mix(m.rough,peb.rough,detail);
            }
        }
        case 1u,2u: {
            let seam=BEDDING_STRENGTH*fault(f.p);
            let fleck=grain3(7.4*f.p);
            // The granite page now averages .099 linear. Keep the slate tint
            // near unit luminance and let the wet shelf darken it once.
            let slate=mix(vec3f(.71,.82,.91),vec3f(1.10,1.21,1.30),fleck);
            m.albedo*=slate*(1.-.29*seam);
            m.rough=clamp(m.rough+.12*seam,.51,.89);
            m.ao*=1.-.23*seam;
        }
        case 3u: { m.albedo*=mix(vec3f(.49,.64,.76),vec3f(1.72,1.44,1.19),rnd(f.key.y)); }
        case 7u,8u,9u: {
            let chip=(grain3(47.*f.p)-.5)*(1.-smoothstep(.006,.022,fp));
            let tone=clamp(.205+.13*(m.height-.5)+.071*chip,.17,.24);
            let y=f.p.y-NS_SHRINE_BASE.y;
            let foot=1.-smoothstep(.006,.082,y);
            let waist=1.-smoothstep(.068,.146,abs(y-.274));
            // The roof corners turn up. Follow the carved rings so dampness stays under the lip.
            let ring=18.*f.uv.y;
            let eave=select(0.,smoothstep(1.,3.,ring)*(1.-smoothstep(8.,11.,ring)),k==8u);
            let hollow=max(foot,max(.66*waist,eave*saturate(-n.y)));
            let damp=max(foot,eave)*smoothstep(.19,.81,grain3(8.5*f.p)+.24*chip);
            m.albedo=mix(vec3f(1.02,.99,.95),vec3f(.76,.84,.56),damp)*tone;
            m.rough=clamp(.78-.11*chip-.09*damp,.63,.91);
            m.ao=mix(m.ao,1.,.26)*(1.-.34*hollow);
            if k==7u && y>.527 { m.albedo*=vec3f(.44,.215,.074); }
        }
        default: {}
    }
    return m;
}
@fragment fn solid_fs(f:SolidV)->@location(0) vec4f {
    let cam=camera();
    let p=f.p;
    let dist=distance(cam.eye,p);
    let v=rs_unit(cam.eye-p);
    if f.key.x==10u { return vec4f(flame(p,v),dist); }
    let n=rs_unit(f.n);
    let fp=hp_footprint(1./f.clip.w,cam.tan_half_fov,resolution().y,dot(n,v));
    let mean=ns_water_mean_y(p.z);
    let bank=abs(p.x-ns_creek_x(p.z))-ns_creek_half_width(p.z);
    let tide=1.-smoothstep(.25,.72,bank);
    var h=p.y-mean;
    if h<.46 && tide>0. { h=p.y-waterline(p.xz); }
    var m=substrate(f,n,v,fp,p.y-mean);
    var cover=0.;
    if f.mask.x>.028 {
        let moss=hp_read_biplanar(Pigment,Relief,Linear,2u,p,n,v,fp,.71);
        let fleck=grain3(14.7*p)-.5;
        let edge=.33*fleck+.41*(moss.height-.5);
        cover=smoothstep(.115,.59,f.mask.x+edge)*smoothstep(.013,.116,h);
        var tint=mix(vec3f(.52,.72,.68),vec3f(.93,.88,.74),saturate(.5+fleck+.47*(moss.height-.5)));
        if f.key.x==1u || f.key.x==2u { tint*=vec3f(1.14,.99,.91); }
        m.albedo=mix(m.albedo,tint*moss.albedo,cover);
        m.n_shaded=rs_unit(mix(m.n_shaded,moss.n_shaded,cover*.89));
        m.rough=mix(m.rough,moss.rough,cover);
        m.ao=mix(m.ao,moss.ao,cover);
    }
    let gi=cg_sample(Bounce,Opening,Linear,p,n);
    var wet=ri_wet_shelf(h,m.height,0.,tide);
    // The mineral water film retreats among absorbent shoots and broken facets.
    wet.y*=mix(.44,.79,m.height)*(1.-.86*cover)*smoothstep(.0,.024,h);
    var l=NS_SUN_DIR;
    let visible=shadow(p,n);
    var direct=visible*NS_SUN_COL;
    if h<0. && tide>0. {
        let bent=-refract(-NS_SUN_DIR,RS_Y,CW_ETA_AIR_TO_WATER);
        let entry=p-bent*(h/bent.y);
        let vis=min(shadow(entry,RS_Y),visible);
        let foam=textureLoad(Wave,clamp(vec2i(round((entry.xz-WAVE_ORIGIN)/.05)),vec2i(0),vec2i(255,511)),0).g;
        var gain=1.;
        if vis>0. && fp<.05 { gain=ri_caustic(Wave,p,n,NS_SUN_DIR,WAVE_ORIGIN,.05,mean,grade(p.z),fp); }
        let flux=(1.-sr_fresnel_water(NS_SUN_DIR.y))*NS_SUN_DIR.y/bent.y;
        let filtered=NS_SUN_COL*vis*gain*flux*(1.-foam)*exp(creek_extinction(-h,.62)*(h/bent.y));
        // Match the wet face at zero film thickness, even when the cubic
        // wave used for caustics falls slightly below the rasterized mesh.
        let film=smoothstep(0.,.019,-h);
        l=rs_unit(mix(l,bent,film));
        direct=mix(direct,filtered,film);
    }
    let mat=HpSample(m.albedo,m.ao*f.mask.y,vec2f(0),m.rough,m.height);
    let lit=hp_lit(mat,m.n_shaded,n,v,l,direct,indirect(gi,p,n),NS_SKY_COL,gi.opening,wet);
    return vec4f(lit,dist);
}

struct LeafV {
    @builtin(position) clip:vec4f, @location(0) p:vec3f, @location(1) n:vec3f,
    @location(2) axis:vec3f, @location(3) uv:vec2f, @location(4) attr:vec4f,
    @location(5) @interpolate(flat) tag:u32,
}
fn bent_vertex(i:u32)->LeafV {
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
    var p=vec3f(row.p.x,row.p.y,row.p.z);
    var n=rs_oct_unpack(row.normal_oct);
    var axis=rs_oct_unpack(row.axis_oct);
    var attr=unpack4x8unorm(row.attr);
    var tag=row.tag;
    if q>=CEDAR.x {
        let x=transform.along.xyz;
        let y=transform.up.xyz;
        let frame_local=mat3x3f(x,y,cross(x,y));
        p=transform.origin.xyz+transform.origin.w*(frame_local*p);
        n=frame_local*n;
        axis=frame_local*axis;
        attr.x+=transform.along.w;
        if q<TUFT.x { attr.z*=transform.origin.w; attr.w*=transform.origin.w; }
        tag^=(hash_u(instance)&65535u)<<8u;
        if transform.origin.w==0. { tag=0u; }
    }
    let b=rs_bent(p,n,axis,attr.x,seconds());
    return LeafV(vec4f(2,2,2,1),b.p,b.n,b.axis,unpack2x16unorm(row.uv16),attr,tag);
}
@vertex fn leaf_shadow_vs(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {
    let f=bent_vertex(i);
    return select(f.clip,ns_sun_clip(f.p),f.tag!=0u);
}
@fragment fn leaf_shadow_fs() {}
@vertex fn leaf_vs(@builtin(vertex_index) i:u32)->LeafV {
    var f=bent_vertex(i);
    if f.tag!=0u { f.clip=project(camera(),f.p); }
    return f;
}
// Linear reflectance, backlit transmission and cuticle roughness are tied to
// the organ. Needles and mature salal stay cooler than new fern pinnae.
struct Tissue { rho:vec3f, trans:f32, rough:f32 }
fn species(organ:u32,age:f32,u:f32,tip:f32)->Tissue {
    switch organ {
        case 1u,18u: {
            let fresh=mix(vec3f(.096,.197,.034),vec3f(.033,.112,.024),age);
            return Tissue(fresh*(.78+.27*tip),.59,.48);
        }
        case 4u: { return Tissue(mix(vec3f(.024,.078,.028),vec3f(.074,.157,.044),u),.34,.39); }
        case 7u,8u: { return Tissue(mix(vec3f(.042,.103,.026),vec3f(.105,.179,.044),u),.43,.52); }
        case 9u: {
            let scale=mix(vec3f(.042,.101,.030),vec3f(.119,.202,.061),u);
            return Tissue(scale*(.86+.39*tip),.46+.19*tip,.56);
        }
        case 10u: {
            let needle=mix(vec3f(.031,.086,.036),vec3f(.092,.166,.045),u);
            return Tissue(needle*(.89+.35*tip),.40+.17*tip,.59);
        }
        case 11u: { return Tissue(mix(vec3f(.028,.056,.009),vec3f(.143,.227,.048),tip),.28,.87); }
        case 16u: { return Tissue(mix(vec3f(.068,.028,.009),vec3f(.177,.086,.024),u),0.,.85); }
        case 17u: { return Tissue(vec3f(.69,.54,.37),.30,.61); }
        default: { return Tissue(mix(vec3f(.058,.033,.017),vec3f(.129,.067,.032),u),0.,.79); }
    }
}
@fragment fn leaf_fs(f:LeafV)->@location(0) vec4f {
    let organ=f.tag&255u;
    let key=(f.tag>>8u)&65535u;
    let age=f32(f.tag>>24u)/255.;
    let cam=camera();
    let v=rs_unit(cam.eye-f.p);
    var n=rs_unit(f.n);
    let fp=hp_footprint(1./f.clip.w,cam.tan_half_fov,resolution().y,dot(n,v));
    if organ==14u {
        let g=rs_bark_fibers(f.uv.x,32.*f.uv.y,2.5*f.attr.z,age,fp,key);
        n=rs_unit(n-g.x*cross(n,f.axis)-g.y*f.axis);
    }
    n=select(-n,n,dot(n,v)>=0.);
    let u=rnd(key);
    let leaf=species(organ,age,u,select(f.uv.y,f.attr.w,organ==11u));
    let a=cg_sample(Bounce,Opening,Linear,f.p+.02*n,n);
    let l=NS_SUN_DIR;
    let nl=dot(n,l);
    let sun=NS_SUN_COL*shadow(f.p,select(-n,n,nl>0.));
    let front=indirect(a,f.p,n)+sun*max(0.,nl);
    var light=front;
    var rho=leaf.rho;
    var spec=vec3f(0);
    if leaf.trans>0. {
        let b=cg_sample(Bounce,Opening,Linear,f.p-.02*n,-n);
        let back=indirect(b,f.p,-n)+sun*max(0.,-nl);
        let across=abs(2.*f.uv.x-1.);
        let rib=1.-smoothstep(.019,.095,across);
        let phase=(f.uv.y-.16*across)*(7.+4.*u);
        let veins=(1.-smoothstep(.025,.093,abs(fract(phase)-.5)))*(1.-smoothstep(.0018,.0065,fp));
        rho*=.94+.15*veins-.13*rib;
        light+=back*vec3f(.73,1.,.52)*leaf.trans*(1.-.47*rib);
        let h=ns_unit(v+l,n);
        let sheen=hp_ggx(n,v,l,h,leaf.rough,.031);
        let sky=ns_unit(a.moment,RS_Y);
        let gloss=hp_ggx(n,v,sky,ns_unit(v+sky,n),max(.43,leaf.rough),.029);
        spec=.38*sun*min(.23,sheen)+NS_SKY_COL*a.opening*min(.19,gloss);
        if organ==11u {
            let rim=pow(1.-saturate(dot(v,n)),3.);
            rho*=.52+.60*f.attr.w;
            spec=.024*rim*(a.opening+.16*sun)*vec3f(.66,1.,.32);
        }
    }
    let lit=rho*light*(mix(.61,1.,f.attr.y)/RS_PI)+spec;
    return vec4f(lit,distance(f.p,cam.eye));
}
