fn rounded_block(p: vec3f,b: vec3f,r: f32) -> f32 {
    let q = abs(p)-b;
    return length(max(q,vec3f(0)))+min(max(q.x,max(q.y,q.z)),0.)-r;
}
// Shallow parabolic sections of struck glass: each concavity opens out
// through the edge. Neighboring flake beds meet at sharp angular arrises.
fn pebble_flake(q: vec3f,axis: vec3f,level: f32,curvature: f32) -> f32 {
    let n = normalize(axis);
    let along = normalize(cross(vec3f(0,1,0),n));
    let t = dot(q,along);
    let v = dot(q,cross(n,along));
    // Arrest fronts leave inclined splinters where a flake runs out.
    // Piecewise planar relief gives a sharp double glint at the broken edge.
    let wedge = min(abs(t+.61*v+.019),1.4*abs(t-.45*v+.032));
    let step_h = .088*min(.013,wedge)+.046*min(.009,abs(v+.37*t-.024));
    return dot(q,n)-level-curvature*t*t+step_h*smoothstep(-.018,.045,t+.3*v);
}
// A later blow clips an earlier flake along three inclined planes. All
// three open toward the exterior so the chip arrests without a vertical wall.
fn pebble_spall(p: vec3f,axis: vec3f,span: f32) -> f32 {
    let n = normalize(axis);
    let a = normalize(cross(vec3f(0,1,0),n));
    let uv = vec2f(dot(p,a),dot(p,cross(n,a)));
    let edge = max(abs(uv.x+.39*uv.y),max(.26*uv.x+1.3*uv.y,-1.4*uv.y-.35*uv.x));
    return dot(p,n)+min(.004,.37*(span-edge));
}
fn pebble_sections(p: vec3f) -> vec2f {
    let d = p-vec3f(0,.094,0);
    let q = d+vec3f(.13*d.y+.004*sin(27.*d.z+10.*d.y),
                     -.12*d.x+.003*cos(35.*d.x+12.*d.z),.18*d.x);
    // Tumbling rounds the corners of a squat, uneven fragment; its broad
    // polished faces still have less curvature than an ellipsoid.
    let u = pow(abs(q)/vec3f(.151,.097,.117),vec3f(2.55));
    let outer = (pow(u.x+u.y+u.z,1./2.55)-1.)*.095;
    let back = pebble_flake(q,vec3f(.62,.78,-.26),.113,2.3);
    let toe = pebble_flake(q,vec3f(.63,-.53,.52),.119,3.1);
    let shoulder = pebble_flake(q,vec3f(-.28,.73,.64),.103,3.2);
    let heel = pebble_flake(q,vec3f(-.68,.36,.64),.121,4.8);
    let bevel = pebble_flake(q,vec3f(-.48,.57,.69),.112,2.7);
    let notch = pebble_spall(q-vec3f(-.014,.070,.077),vec3f(-.07,.64,.77),.015);
    let tip = pebble_spall(q-vec3f(-.042,.040,.096),vec3f(-.35,.31,.88),.012);
    let cut = max(max(back,toe),max(max(shoulder,max(heel,bevel)),max(notch,tip)));
    return vec2f(outer,cut);
}
fn bodies(p: vec3f,specimen: f32) -> f32 {
    if specimen == 2. {
        let section = pebble_sections(p);
        let outer = section.x;
        let cut = section.y;
        // A 0.7 mm tumbled arris splits the reflected card at the chipped lip.
        let w = max(.0007-abs(outer-cut),0.);
        return max(outer,cut)+w*w/.0028;
    }
    let a = length(p-vec3f(-.115,.105,-.022))-.105;
    let q = p-vec3f(.127,.082,.025);
    let b = vec3f(.96*q.x-.28*q.z,q.y,.28*q.x+.96*q.z);
    let tilted = vec3f(b.x,.975*b.y-.222*b.z,.222*b.y+.975*b.z);
    return min(a,rounded_block(tilted,vec3f(.077,.065,.064),.017));
}
fn body_normal(p: vec3f,s: f32) -> vec3f {
    let e = vec2f(.00012,0);
    return normalize(vec3f(bodies(p+e.xyy,s)-bodies(p-e.xyy,s),
                           bodies(p+e.yxy,s)-bodies(p-e.yxy,s),
                           bodies(p+e.yyx,s)-bodies(p-e.yyx,s)));
}
