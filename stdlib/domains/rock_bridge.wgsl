// Requires domains/bedded_rock.wgsl. Local metres, Y up, +Z toward camera.
// U climbs the left pier, crosses the roof near .5 and descends the right.
// V = 0 or 1 front, .25 outer rim (top), .5 back, .75 inside the opening.
// The first and last strips seal the buried bases at Y = -.60.
struct rb_Slice { axis: vec2f, centre: vec3f, radii: vec2f }

// Sight from between the feet. Each ray hits the soffit and the outside
// independently. Their different planes keep the arch from following a tube.
// Before chipping, the feet span 3.13 m and clearance at Y=0 is 1.48 m.
fn rb_slice(i: f32, k: vec4f) -> rb_Slice {
    let a = (i-1.)*(3.14159265/94.);
    let d = vec2f(-cos(a),select(sin(a),0.,i==1. || i==95.));
    var hole = max(dot(d,vec2f(-1.143,.276)),dot(d,vec2f(1.33,-.003)));
    hole = max(hole,dot(d,vec2f(-.527+.09*k.z,.585)));
    hole = max(hole,dot(d,vec2f(.711,.433+.08*k.y)));
    hole = max(hole,dot(d,vec2f(-.068,.547)));
    var wall = max(dot(d,vec2f(-.608,.018)),dot(d,vec2f(.672,-.036)));
    wall = max(wall,dot(d,vec2f(-.435,.268+.06*k.x)));
    wall = max(wall,dot(d,vec2f(-.291+.04*k.w,.363)));
    wall = max(wall,dot(d,vec2f(-.035,.361)));
    wall = max(wall,dot(d,vec2f(.314,.24+.04*k.z)));
    wall = max(wall,dot(d,vec2f(.534,.136)));
    let inner = 1./hole;
    let outer = 1./wall;
    let z = dot(d,vec2f(.096+.07*k.z,-.074));
    let centre = vec3f(d*(.5*(outer+inner))-vec2f(0.,.6),z);
    return rb_Slice(d,centre,vec2f(.5*(outer-inner),.708+.081*d.y-.047*d.x));
}

// The cut planes change with bearing. The relief field lives in metres
// so a bedding plane can daylight on both piers and turn into the reveal.
fn rb_surface(s: rb_Slice, q: vec2f, k: vec4f) -> vec3f {
    let d = s.axis;
    var g = max(q.x+(.16*d.x+.13*k.y)*q.y,-q.x+(.13*d.y-.084)*q.y);
    g = max(g,max(.971*q.y+.198*d.x*q.x,-1.038*q.y+.145*d.y*q.x));
    g = max(g,dot(q,vec2f(.764-.14*d.x,.636)));
    g = max(g,dot(q,vec2f(-.63,.694+.127*d.x)));
    g = max(g,dot(q,vec2f(.693,-.541-.17*k.w)));
    g = max(g,dot(q,vec2f(-.716,-.628)));
    let span = q*s.radii/g;
    let ray = vec3f(d*span.x,span.y);
    let p = s.centre+ray;
    let slab = br_chips(p,mat3x3f(1.42,-.32,-.73,.21,2.4,-.33,.69,.38,1.64),17.*k.xyz).w;
    let grit = br_chips(p,mat3x3f(3.8,.36,2.51,-.76,5.36,.51,-2.35,-.42,3.37),31.*k.yzw).w;
    let bed = p.y-.134*p.x+.072*p.z+.051*slab+.018*grit;
    let low = abs(bed-.254-.29*k.w)*7.9;
    let middle = abs(bed-1.027+.132*p.z-.075*p.x)*8.8;
    let high = abs(bed-1.693-.15*k.x)*6.3;
    let seam = max(0.,1.-min(low,min(middle,high)));
    let joint = p.x-.41*p.y+.29*p.z+.18+.31*k.y+.051*grit;
    let split = max(0.,1.-abs(joint)*7.35)*smoothstep(.48,1.27,p.y);
    let bank = max(1.46*abs(p.x-.21*p.y+.61),1.78*abs(bed-1.57));
    let ledge = clamp(4.1*(1.-bank),0.,1.)*smoothstep(.18,.93,q.y);
    let cut = .172*seam*smoothstep(-.81,.38,slab+.38*grit)+.194*split;
    // Positive scaling about each section centre preserves the angular
    // order around the ring, even inside the transverse fracture.
    return s.centre+ray*(1.+.134*slab+.071*grit+.161*ledge-cut);
}

fn rb_turn(j: f32) -> vec2f {
    let a = j*(6.28318531/64.);
    return vec2f(sin(a),cos(a));
}

fn rb_node(ij: vec2u, k: vec4f) -> BedrockVertex {
    let i = clamp(f32(ij.x),1.,95.);
    let j = f32(ij.y%64u);
    let s = rb_slice(i,k);
    let q = rb_turn(j);
    let p = rb_surface(s,q,k);
    if ij.x==0u || ij.x==96u {
        // Two quads tile two fan sectors. Subdivide one at its centroid
        // so the pole closes without zero-area triangles.
        var c = s.centre;
        if ij.y%2u==1u {
            let side = select(-1.,1.,ij.x==0u);
            c = (c+p+rb_surface(s,rb_turn(j+side),k))/3.;
        }
        return BedrockVertex(c,vec3f(0,-1,0));
    }
    // Short differences resolve the chisel faces without averaging a whole quad.
    let u = rb_surface(rb_slice(i+.31,k),q,k)-rb_surface(rb_slice(i-.31,k),q,k);
    let v = rb_surface(s,rb_turn(j+.31),k)-rb_surface(s,rb_turn(j-.31),k);
    return BedrockVertex(p,normalize(cross(u,v)));
}

// 96 × 64 quads, 36,864 unindexed vertices. Split along the 00–11 diagonal.
fn rock_bridge_vertex(i: u32, seed: u32) -> BedrockVertex {
    let cell = i/6u;
    let j = i%6u;
    let step = vec2u(u32(j==1u || j==2u || j==4u),u32(j==2u || j>=4u));
    return rb_node(vec2u(cell%96u,cell/96u)+step,br_key(seed));
}

// Interpolate the actual triangle so roots stay on chipped lips and the V wrap.
fn rock_bridge_anchor(uv: vec2f, seed: u32) -> BedrockVertex {
    let st = clamp(uv,vec2f(0.),vec2f(1.))*vec2f(96,64);
    let ij = min(vec2u(st),vec2u(95,63));
    let t = st-vec2f(ij);
    let k = br_key(seed);
    let a = rb_node(ij,k);
    let b = rb_node(ij+select(vec2u(1,0),vec2u(0,1),t.y>t.x),k);
    let c = rb_node(ij+vec2u(1),k);
    let w = vec3f(1.-max(t.x,t.y),abs(t.x-t.y),min(t.x,t.y));
    return BedrockVertex(w.x*a.p+w.y*b.p+w.z*c.p,normalize(w.x*a.n+w.y*b.n+w.z*c.n));
}
