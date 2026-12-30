// SPDX-License-Identifier: Apache-2.0
//@import "curve.wgsl"
//@import "../noise/value3.wgsl"
// A continuous swept undercoat, 32 crown locks, 12 shoulder locks and
// 64 wiry escapes.
// arc runs from -1 to 1 across the forehead, t from hairline to hem.
const MATTED_BASE = 48u*32u*6u;
const MATTED_ROPES = 44u*10u*40u*6u;
const MATTED_COUNT = MATTED_BASE+MATTED_ROPES+64u*3u*32u*6u;

struct MattedVertex {
    p: vec3f,
    n: vec3f,
    tangent: vec3f,
    fiber: vec3f, // transverse distance, along, mass density
}

fn matted_path(arc: f32, t: f32, phase: f32, wisp: f32) -> vec3f {
    let a = 1.38*arc;
    let c = cos(a);
    let s = sin(a);
    let turn = min(t/.44,1.);
    let u = max(0.,(t-.44)/.56);
    let theta = .674+2.4676*turn+.064*sin(phase)*exp(-110.*t*t);
    let root = smoothstep(0.,.085,t);
    let crest = exp(-8.*arc*arc)*smoothstep(.05,.26,t)*(1.-smoothstep(.29,.51,t));
    let length_mm = 259.-42.*sin(phase*2.63)-43.*wisp;
    let spread = smoothstep(.14,.98,u);
    let drop = u*(102.+u*(length_mm-102.));
    let wave = sin(t*18.+phase)+.45*sin(t*43.-2.*phase);
    let shake = (2.2+3.2*spread+5.*wisp)*wave;
    // Sweep the temples behind the ears. The locks fan laterally as
    // they clear the nape and turn forward over the gorget.
    let x = (79.+11.*root+83.*spread)*s+root*(shake+4.*sin(t*6.));
    let y = 301.+(107.+9.*root)*c*sin(theta)+9.*crest-drop;
    let z = 20.+(95.+18.*root)*c*cos(theta)+s*s*(39.*(1.-turn)-21.*turn)
           -37.*u+103.*spread*s*s+root*(4.+6.*wisp)*sin(t*22.+phase*.82);
    return vec3f(x,y,z);
}

// The back curtain disappears behind the mantle. These lateral guides
// turn around the ear and clear the rolled shoulder before falling forward.
fn matted_shoulder(arc: f32, t: f32, phase: f32, wisp: f32) -> vec3f {
    let f = (abs(arc)-.64)/.37;
    let a = 1.38*arc;
    let u = smoothstep(.28,.88,t);
    let root = smoothstep(.025,.29,t);
    let wave = (3.5+3.5*wisp)*sin(18.*t+phase)+1.7*sin(46.*t+2.*phase);
    let x = sign(arc)*(mix(abs(sin(a))*72.,94.+17.*(1.-f),root)+u*(90.-52.*f)+root*wave);
    let y = 311.+100.*cos(a)*sin(.69+2.4*min(t,.20))-t*(202.-17.*sin(phase)-35.*wisp)-34.*t*t;
    let z = 20.+79.*cos(a)+21.*sin(a)*sin(a)+root*(29.*f-80.+4.*cos(t*21.+phase))
           +(56.+19.*f)*smoothstep(.44,.88,t);
    return vec3f(x,y,z);
}

fn matted_coat(uv: vec2f) -> MattedVertex {
    let arc = 2.*uv.x-1.;
    let p = matted_path(arc,uv.y,0.,0.);
    let along = matted_path(arc,uv.y+.001,0.,0.)-matted_path(arc,uv.y-.001,0.,0.);
    let across = matted_path(arc+.001,uv.y,0.,0.)-matted_path(arc-.001,uv.y,0.,0.);
    let n = safely(cross(across,along),vec3f(0,1,0));
    return MattedVertex(p-3.7*n,n,safely(along,vec3f(0,-1,0)),vec3f(arc*144.,uv.y,.24));
}

fn matted_rope(uv: vec2f, id: u32, fine: bool) -> MattedVertex {
    let wisp = select(0.,1.,fine);
    let seed = 317u+id+select(0u,173u,fine);
    let phase = 6.2831853*rnd(seed);
    let shoulder = select(id>=32u,id>=48u,fine);
    var arc = 2.*(f32(id)+.19+.62*rnd(seed+777u))/select(32.,48.,fine)-1.;
    let t = uv.y;
    var q: vec3f;
    var axis: vec3f;
    var r = 8.+6.5*rnd(seed+923u);
    if shoulder {
        let j = id-select(32u,48u,fine);
        let count = select(6u,8u,fine);
        arc = select(-1.,1.,j>=count)*(.64+.37*(f32(j%count)+.44)/f32(count));
        q = matted_shoulder(arc,t,phase,wisp);
        axis = matted_shoulder(arc,t+.002,phase,wisp)-matted_shoulder(arc,t-.002,phase,wisp);
        r = 5.+6.*rnd(seed+923u);
    } else {
        q = matted_path(arc,t,phase,wisp);
        axis = matted_path(arc,t+.002,phase,wisp)-matted_path(arc,t-.002,phase,wisp);
    }
    let tangent = safely(axis,vec3f(0,-1,0));
    let b = safely(cross(tangent,vec3f(1,0,0)),vec3f(0,0,1));
    let a = cross(b,tangent);
    let theta = 6.2831853*uv.x+phase+2.6*t;
    let n = a*cos(theta)+b*sin(theta);
    let twist = 1.+.108*sin(3.*theta+12.*t)+.078*cos(5.*theta-31.*t);
    if fine { r = .33+.69*rnd(seed+923u); }
    let taper = (.16+.84*smoothstep(0.,.128,t))*(1.-.975*smoothstep(.69,1.,t));
    let crest = vec3f(sin(arc*1.38),sin(2.47*min(1.,t/.44)+.674),cos(2.47*min(1.,t/.44)+.674));
    let fly = wisp*crest*(12.+7.*sin(t*11.+phase))*smoothstep(.01,.17,t);
    let body = q+fly+n*r*taper*twist;
    return MattedVertex(body,n,tangent,vec3f(uv.x*6.2831853*r,t,.68+.32*rnd(seed+191u)));
}

fn matted_vertex(i: u32) -> MattedVertex {
    let k = i%6u;
    let corner = array<vec2u,6>(vec2u(0),vec2u(1,0),vec2u(1),vec2u(1),vec2u(0,1),vec2u(0))[k];
    var index = i;
    var grid = vec2u(48,32);
    let fine = i>=MATTED_BASE+MATTED_ROPES;
    if i>=MATTED_BASE {
        index -= MATTED_BASE;
        grid = vec2u(10,40);
        if fine { index -= MATTED_ROPES; grid = vec2u(3,32); }
    }
    let cell = index/6u;
    let uv = vec2f(vec2u(cell%grid.x,(cell/grid.x)%grid.y)+corner)/vec2f(grid);
    if i<MATTED_BASE { return matted_coat(uv); }
    return matted_rope(uv,cell/(grid.x*grid.y),fine);
}

// A coarse oily reflection follows the lock. Sub-bundles shift a second,
// narrower highlight along the tangent and pick up light at the silhouette.
fn matted_light(fiber: vec3f, n: vec3f, t: vec3f, v: vec3f, l: vec3f, fp: f32) -> vec3f {
    let u = fiber.x+.77*sin(26.*fiber.y)+.22*sin(81.*fiber.y);
    let bundle = grain3(vec3f(u*.97,fiber.y*13.,1.7));
    let threads = (.5+.5*sin(8.7*u+4.6*bundle))*(1.-smoothstep(.18,.49,fp));
    let h = safely(v+l,n);
    let along = dot(h,t)+.18*(bundle-.5);
    let shine = .058*exp(-32.*along*along)+.094*exp(-175.*(along+.11)*(along+.11));
    let grazing = pow(1.-saturate(dot(n,v)),3.);
    let dust = .19*smoothstep(.32,.84,fiber.y)+.16*threads;
    let pigment = mix(vec3f(.018,.011,.009),vec3f(.098,.069,.048),dust);
    let diffuse = pigment*(.18+.82*saturate(dot(n,l)));
    let film = (shine*(.25+.75*saturate(dot(n,h)))+.071*grazing*max(0.,-dot(v,l)));
    return fiber.z*(.49+.74*bundle+.31*threads)*(diffuse+film*vec3f(.85,.76,.66));
}
