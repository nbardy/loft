// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/botany/rooted_sprays.wgsl"
//@import "../../stdlib/botany/gorge_flora.wgsl"
//@import "../../stdlib/lighting/canopy_grid.wgsl"
//@import "../../stdlib/materials/habitat_pages.wgsl"
//@import "../../stdlib/render/planar_mirror.wgsl"
//@import "../../stdlib/domains/plunge.wgsl"

@group(0) @binding(2) var<storage, read> loft_params: array<vec4f>;
@group(3) @binding(0) var RestOut: texture_storage_2d<rgba32float, write>;
@group(3) @binding(1) var Rest: texture_2d<f32>;
@group(3) @binding(2) var VoxOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(4) var Air: texture_2d<f32>;
@group(3) @binding(5) var WaveOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(6) var Wave: texture_2d<f32>;
@group(3) @binding(7) var SunShadow: texture_depth_2d;
@group(3) @binding(8) var Mirror: texture_2d<f32>;
@group(3) @binding(9) var MirrorZ: texture_depth_2d;
@group(3) @binding(10) var Bounce: texture_2d<f32>;
@group(3) @binding(11) var Opening: texture_2d<f32>;
@group(3) @binding(12) var Linear: sampler;
@group(3) @binding(13) var Opaque: texture_2d<f32>;
@group(3) @binding(14) var WaterLayer: texture_2d<f32>;
@group(3) @binding(15) var FlowZ: texture_depth_2d;

const UP = vec3f(0,1,0);
const SUN = vec3f(.37967741,.81930389,.42963497); // normalize(vec3f(.38,.82,.43))
const SOLAR = vec3f(6.60,5.90,4.55);
const SKY = vec3f(.60,.78,.94);
// Per metre along a submerged ray, in either direction through the surface.
const POOL_EXTINCTION = vec3f(1.43,.814,1.61);
const LIP = vec3f(-.42,3.14,-17.4);
const WIDTH = .95;
const RAV_PLUNGE = Plunge(LIP,WIDTH,1.25,0.);
fn gorge_light(g:CgLight,n:vec3f) -> vec3f {
    // Keep the gather's recirculated light in shadow and roll off bright donors.
    let fill = vec3f(.024,.028,.025)/.18 * (.82+.18*max(n.y,0.)) * (.32+.42*g.opening);
    let b_max = max(g.bounce.r,max(g.bounce.g,g.bounce.b));
    let bounce = g.bounce/(1.65+.75*b_max);
    return fill+bounce+.68*SKY*cg_sky(g,n);
}
fn sandbar_bounce(p:vec3f,n:vec3f) -> vec3f {
    let d = vec3f(2.90,.35,-13.65)-p;
    let dist2 = dot(d,d)+2.20;
    let l = d*inverseSqrt(dist2);
    let facing = smoothstep(-.15,.85,dot(n,l))*smoothstep(-.30,.60,p.y-.35);
    return vec3f(.42,.33,.18)*(facing*2.20/dist2)*smoothstep(.60,2.20,p.x);
}
const ORIGIN = vec2f(-6.4,-19);
const STEP = .04;
fn plunge() -> vec3f { return vec3f(LIP.x,RAV_PLUNGE.level,LIP.z+RAV_PLUNGE.reach); }
fn rav_time() -> f32 { return 6.*loft_params[3].x; }
fn unit(v:vec3f) -> vec3f { return rs_unit(v); }
fn bell(x:f32) -> f32 { return exp(-x*x); }
fn heading(a:f32) -> vec3f { return vec3f(cos(a),0,sin(a)); }
fn quad_uv(i:u32) -> vec2f {
    return array(vec2f(0,0),vec2f(1,0),vec2f(1,1),vec2f(0,0),vec2f(1,1),vec2f(0,1))[i%6u];
}
fn creek(z:f32) -> f32 { return -.35+.58*sin((z+17.5)*.145)+.25*smoothstep(-10.,4.,z); }

// The upper beds lean across the neck of the canyon. The low eastern recess receives the bridge.
fn wall(side:f32, y:f32, z:f32) -> f32 {
    let bay = smoothstep(-13.,-8.,z)*(1.-smoothstep(-2.,6.,z));
    let east = 1.65*bay + 1.38*bell((z+12.6)/2.4)*(1.-smoothstep(2.,5.,y));
    let width = 2.46+.82*bell((z+15.4)/3.8)+select(-.44*smoothstep(-2.,3.,z),east,side>0.);
    let brow = smoothstep(5.4,8.2,y)*bell((z+11.75)/3.2);
    let fault = sin(2.44*y+.39*z*side+.65*sin(1.65*z)+side);
    let ledge = .29*sign(fault)*sqrt(abs(fault))+.14*sin(6.5*y-.71*z);
    let ridge = .41*abs(sin(1.52*z+side+.36*y+sin(2.3*y+.56*z)))-.21;
    let spur = ledge+ridge+.31*sin(1.21*z+side)*cos(.88*y+.46*z);
    let x = mix(creek(z),-.22,brow)+side*(mix(width,2.05,brow)+spur*(1.-.50*brow));
    // A sun ray advances 0.463 m east per metre of rise. Open above the ledges.
    let flare = smoothstep(-16.,-9.4,z)*smoothstep(1.25,4.35,y)*step(0.,side);
    return mix(x,max(x,2.88+.49*y+.42*spur),flare);
}
fn brink(x:f32) -> f32 {
    // Rock teeth line up with the two starved tongues in pl_curtain.
    let u = (x-LIP.x)/(.5*WIDTH);
    return LIP.y-.018-.037*wh_sq(u+.11)+.087*bell((u+.27)/.18)+.054*bell((u-.53)/.14);
}
fn back(x:f32, y:f32) -> f32 {
    let rim = abs(x-LIP.x+.048*sin(6.1*y));
    let cut = 1.-smoothstep(.34,.88,rim);
    let face = .43*sin(3.4*x+.4*y)+.23*sin(3.*y+sin(4.2*x))+.16*sin(6.1*y-2.7*x);
    // Keep the spillway flush with the launch point, undercut below, recessed above.
    let dy = y-brink(x);
    let notch = .28*smoothstep(.01,.52,-dy)+.83*smoothstep(0.,.47,dy);
    return LIP.z+mix(.36+face,.046+.036*cos(5.*x)-notch,cut)+.39*bell((rim-.56)/.19)*bell(dy/.43);
}
fn rear_height(x:f32) -> f32 {
    let west_cliff = 4.80*(1.-smoothstep(-3.6,-1.1,x));
    let slot_dip = -1.15*bell((x-.55)/2.20);
    let east_pass = -1.95*smoothstep(1.80,4.80,x);
    return 9.65+west_cliff+slot_dip+east_pass+.28*sin(2.4*x)+.14*cos(5.3*x);
}
fn d_rear(p:vec3f,rear_z:f32) -> f32 {
    // support() clamps to the last row. Stop the voxel wall at the actual crest.
    return max(p.z-rear_z,p.y-(-3.+rear_height(p.x)));
}
fn canopy_aperture(p:vec3f) -> f32 {
    return bell((p.x-.55)/1.65)*bell((p.z+11.8)/3.20);
}
fn part_gap_tip(p:vec3f) -> vec3f {
    let gap = bell((p.z+11.4)/3.4);
    let side = select(-1.,1.,p.x>=.35);
    let clear_x = .35+side*max(abs(p.x-.35),.62*gap);
    return vec3f(mix(p.x,clear_x,gap),p.y+.55*gap,p.z);
}

fn rock(i:u32) -> vec4f {
    return array(
        vec4f(-1.92,.28,2.35,1.38), vec4f(-.78,-.10,1.92,1.04), vec4f(-2.62,1.12,1.18,1.44),
        vec4f(-1.58,.04,.12,.94), vec4f(-2.12,.28,-2.25,1.16), vec4f(-1.92,.06,-4.85,1.05),
        vec4f(-2.22,.36,-7.90,1.22), vec4f(-2.62,.12,-11.40,1.35), vec4f(-2.82,.18,-14.80,1.42),
        vec4f(1.12,-.24,-10.66,.78), vec4f(3.18,.08,-7.45,.89), vec4f(3.25,.18,-4.20,1.02),
        vec4f(3.55,.15,-.65,1.05), vec4f(3.35,.06,2.45,.98), vec4f(-1.25,-.38,-13.60,.72),
        vec4f(1.55,-.45,-14.40,.78), vec4f(-.98,-.45,-6.20,.60), vec4f(.85,-.52,-2.30,.54))[i];
}

fn rav_camera() -> SrCam {
    let k = loft_params[4].x;
    let a = saturate(k);
    let b = saturate(k-1.);
    let eye = mix(mix(vec3f(-.10,1.40,4.35),vec3f(.68,.92,2.05),a),vec3f(.16,.25,-5.50),b);
    let aim = mix(mix(vec3f(.71,2.63,-14.8),vec3f(-1.28,.42,-1.85),a),vec3f(.05,1.52,-16.80),b);
    let f = unit(aim-eye);
    let r = unit(cross(f,UP));
    let tan_y = tan(radians(.5*mix(mix(49.,43.,a),52.,b)));
    let size = vec2f(frame.size.xy);
    return SrCam(eye+r*loft_params[5].x,f,r,cross(r,f),tan_y,size.x/max(1.,size.y),.08,64.);
}
fn rav_project(c:SrCam,p:vec3f) -> vec4f {
    let d = p-c.eye;
    let z = dot(d,c.fwd);
    let xy = vec2f(dot(d,c.right)/c.aspect,dot(d,c.up))/c.tan_half_fov;
    return vec4f(xy,(z-c.near_z)*c.far_z/(c.far_z-c.near_z),z);
}
fn rav_mirror() -> PmView {
    // Overscan keeps the reflected banks available as the wave normal tilts.
    return pm_view(rav_camera(),pm_plane_horiz(0.),vec2f(1.12,1.12));
}
fn rav_ray(c:SrCam,uv:vec2f) -> vec3f {
    let xy = (2.*uv-1.)*c.tan_half_fov;
    return unit(c.fwd+xy.x*c.aspect*c.right-xy.y*c.up);
}

fn sun_clip(p:vec3f) -> vec4f {
    let d = p-vec3f(0,3,-6.5);
    let right = unit(cross(UP,SUN));
    return vec4f(dot(d,right)/15.,dot(d,cross(SUN,right))/15.,.5-dot(d,SUN)/36.,1.);
}
// Quadratic B-spline about floor(q)+.5. Combine comparisons, never raw depths.
fn quadratic(t:f32) -> vec3f { return vec3f(.5*wh_sq(1.-t),.5+t*(1.-t),.5*t*t); }
fn rav_vis(p:vec3f,n:vec3f) -> f32 {
    let size = vec2f(textureDimensions(SunShadow));
    let c = sun_clip(p+(30./size.x)*(.65*n+SUN*(.43+1.36*(1.-saturate(dot(n,SUN))))));
    let q = (.5+c.xy*vec2f(.5,-.5))*size;
    if any(q<vec2f(1)) || any(q>=size-1.) { return 1.; }
    let wx = quadratic(fract(q.x));
    let wy = quadratic(fract(q.y));
    var sum = 0.;
    for(var j=0;j<9;j++) {
        let z = textureLoad(SunShadow,vec2i(q)+vec2i(j%3,j/3)-1,0);
        sum += wx[j%3]*wy[j/3]*smoothstep(-.00036,.00018,z-c.z);
    }
    return sum;
}
