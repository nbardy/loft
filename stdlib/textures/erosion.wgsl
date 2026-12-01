// The coarse periodic domain is 128². Each group advances 24² sites to an
// exact 8² interior after eight radius-one steps. Packed scratch is 13.5 KiB.
@group(1) @binding(0) var AtlasSubstrate: texture_2d<f32>;
@group(1) @binding(1) var<storage,read> AtlasReady: array<u32>;
@group(1) @binding(2) var<storage,read_write> {{OUTPUT}}: array<vec4f>;
{{INPUT_DECL}}
var<workgroup> prior: array<vec2u,576>;
var<workgroup> next_state: array<vec2u,576>;
var<workgroup> runoff: array<u32,576>;
var<workgroup> site: array<u32,576>;
var<workgroup> already_baked: u32;

fn tb_seed(s: vec4f) -> vec4f {
    let b = smoothstep(.45,.61,s.z)*(.44+.23*s.y);
    return vec4f(1.-b,b,.09*s.y,smoothstep(.72,.84,s.w));
}
fn initial_state(q: vec2i,s: vec4f) -> vec4f { {{INITIAL}} }
fn encode_state(s: vec4f) -> vec2u { return vec2u(pack2x16unorm(s.xy),pack2x16unorm(s.zw*vec2f(1./16.,1.))); }
fn decode_state(s: vec2u) -> vec4f { return vec4f(unpack2x16unorm(s.x),unpack2x16unorm(s.y)*vec2f(16.,1.)); }
fn downhill(q: vec2i) -> vec2f {
    let south = q+vec2i(0,1);
    let h = vec3f(textureLoad(AtlasSubstrate,(south-vec2i(1,0))&vec2i(127),0).x,
                  textureLoad(AtlasSubstrate,south&vec2i(127),0).x,
                  textureLoad(AtlasSubstrate,(south+vec2i(1,0))&vec2i(127),0).x);
    let w = vec3f(.36,1.,.36)*exp(-35.*(h-min(h.x,min(h.y,h.z))));
    return w.xz/dot(w,vec3f(1));
}
@compute @workgroup_size(8,8)
fn evolve(@builtin(workgroup_id) group: vec3u,@builtin(local_invocation_index) lane: u32) {
    if lane == 0u { already_baked = AtlasReady[0]; }
    if workgroupUniformLoad(&already_baked) != 0u { return; }
    let origin = vec2i(group.xy*8u)-8;
    for (var i=lane; i<576u; i+=64u) {
        let q = (origin+vec2i(i32(i%24u),i32(i/24u)))&vec2i(127);
        let s = textureLoad(AtlasSubstrate,q,0);
        prior[i] = encode_state(initial_state(q,s));
        runoff[i] = pack2x16unorm(downhill(q));
        site[i] = pack2x16unorm(s.yw);
    }
    workgroupBarrier();
    for (var step=1u; step<=8u; step++) {
        for (var i=lane; i<576u; i+=64u) {
            let xy = vec2u(i%24u,i/24u);
            if any(xy<vec2u(step)) || any(xy>=vec2u(24u-step)) { continue; }
            let c = decode_state(prior[i]);
            let n = decode_state(prior[i-24u]);
            let s = decode_state(prior[i+24u]);
            let w = decode_state(prior[i-1u]);
            let e = decode_state(prior[i+1u]);
            let lap = n.xy+s.xy+e.xy+w.xy-4.*c.xy;
            let climate = unpack2x16unorm(site[i]);
            // Gray–Scott substrate/product: D_A=.17, D_B=.083, dt=1.
            let ab2 = c.x*c.y*c.y;
            let feed = .028+.012*climate.x;
            let ab = c.xy+vec2f(.17,.083)*lap+vec2f(feed*(1.-c.x)-ab2,ab2-(feed+.059)*c.y);
            // Each uphill site distributes one full outflow between three
            // downslope receivers. Rain replenishes the film; drainage removes it.
            let above = unpack2x16unorm(runoff[i-24u]);
            let incoming = n.z*(1.-above.x-above.y)
                +decode_state(prior[i-25u]).z*unpack2x16unorm(runoff[i-25u]).y
                +decode_state(prior[i-23u]).z*unpack2x16unorm(runoff[i-23u]).x;
            let water = .94*incoming+.09*climate.x;
            // Hoop tension opens vertical splits. A crack propagates along
            // the bole and arrests where the local fracture threshold rises.
            let axial_tip = max(n.w,s.w);
            let damage = max(c.w,smoothstep(.44,.78,climate.y)*(.96*axial_tip+.042));
            next_state[i] = encode_state(vec4f(clamp(ab,vec2f(0),vec2f(1)),water,damage));
        }
        workgroupBarrier();
        for (var i=lane; i<576u; i+=64u) { prior[i] = next_state[i]; }
        workgroupBarrier();
    }
    let local = vec2u(lane%8u,lane/8u);
    let q = group.xy*8u+local;
    {{OUTPUT}}[q.y*128u+q.x] = decode_state(prior[(local.y+8u)*24u+local.x+8u]);
}
