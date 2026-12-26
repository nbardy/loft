// Deliot & Belcour (HPG 2023), Eqs. 2–6, 10 and 13–18. Spatial trials
// are partitioned among grids; interpolating whole LOD counts loses variance.
const GLINT_PI = 3.14159265359;
const GLINT_TAU = 6.28318530718;

struct GlintParams {
    roughness: f32,
    glint_log_density: f32,
    glint_roughness: f32,
    f0: vec3f,
}
alias loft_type_GlintParams = GlintParams;

fn glint_defaults() -> GlintParams {
    return GlintParams(0.55,19.0,0.075,vec3f(0.64,0.76,0.83));
}

fn glint_hash(k: u32) -> u32 {
    var h = (k^(k>>16u))*0x7feb352du;
    h = (h^(h>>15u))*0x846ca68bu;
    return h^(h>>16u);
}

fn glint_uniform(seed: u32) -> f32 {
    return (f32(glint_hash(seed)) + 0.5) * 2.3283064365386963e-10;
}

// Softening symmetrically about the hit quantile preserves its integral.
fn glint_gate(hit: f32, u: f32) -> f32 {
    let band = 0.08 * min(hit, 1.0 - hit);
    return saturate(0.5 + (hit - u) / max(2.0 * band, 1e-12));
}

fn glint_count(n: f32, p: f32, seed: u32) -> f32 {
    if n <= 0.0 || p <= 0.0 { return 0.0; }
    let pc = min(p, 1.0);
    if n > 1.0 && pc >= 1.0 { return n; }
    let u = glint_uniform(seed);
    if n <= 1.0 { return glint_gate(n * pc, u); }

    // Factor 1 - (1 - pc)^n as n * pc * a * b. The two series avoid
    // cancellation in both the rare hit probability and its reciprocal.
    let a = select(-log(1.0 - pc) / pc, 1.0 + pc * (0.5 + pc / 3.0), pc < 1e-2);
    let x = -n * pc * a;
    let b = select((1.0 - exp(x)) / (-x),
                   1.0 + x * (0.5 + x * (1.0 / 6.0 + x / 24.0)), x > -1e-2);
    let hit = saturate((-x) * b);
    let gate = glint_gate(hit, u);
    if gate <= 0.0 { return 0.0; }

    // Limit the spread before sampling. Clipping the result would bias
    // the conditional mean near either endpoint of [1, n].
    let cond_mean = select((n * pc) / max(hit, 1e-30), 1.0 / (a * b), x > -1e-2);
    let cond_var = max(0.0, cond_mean * (1.0 - pc + n * pc - cond_mean));
    let max_half = max(0.0, min(cond_mean - 1.0, n - cond_mean));
    let half_width = min(max_half, sqrt(6.0 * cond_var));
    let z = glint_uniform(seed ^ 0x68bc21ebu) - glint_uniform(seed ^ 0x02e5be93u);
    return gate * (cond_mean + half_width * z);
}

fn glint_slope_count(n: f32, p: f32, seed: u32, slope: vec2f) -> f32 {
    let cell = vec2i(floor(slope));
    let f = fract(slope);
    var count = 0.0;
    for (var k = 0u; k < 4u; k++) {
        let corner = vec2i(i32(k&1u),i32(k>>1u));
        let c = bitcast<vec2u>(cell+corner);
        let w = mix(1.0-f,f,vec2f(corner));
        let key = seed^glint_hash(c.x*0x9e3779b9u)^glint_hash(c.y*0x85ebca6bu);
        count += w.x*w.y*glint_count(n,p,key);
    }
    return count;
}

fn glint_grid(uv: vec2f, n: f32, p: f32, slope: vec2f,
              level: f32, ratio_level: f32, orientation: f32, bins: f32) -> f32 {
    if n <= 0.0 { return 0.0; }
    let angle = GLINT_PI*orientation/bins;
    let axis = vec2f(cos(angle),sin(angle));
    let scale = exp2(0.5*vec2f(level+ratio_level,level-ratio_level));
    let xy = vec2f(dot(uv,axis),dot(uv,vec2f(-axis.y,axis.x)))/scale;
    // Triangular spatial lattice. Shared vertices keep cell edges continuous.
    let grid = vec2f(xy.x-xy.y*0.577350269,xy.y*1.154700538);
    let cell = vec2i(floor(grid));
    let f = fract(grid);
    let upper = f.x+f.y>1.0;
    let base = select(vec2i(0),vec2i(1),upper);
    let w = select(f,1.0-f,upper);
    let vertices = array<vec2i,3>(cell+base,cell+vec2i(1,0),cell+vec2i(0,1));
    let weights = select(vec3f(1.0-w.x-w.y,w.x,w.y),vec3f(1.0-w.x-w.y,w.y,w.x),upper);
    let grid_seed = glint_hash(bitcast<u32>(i32(level))*0x27d4eb2du
                ^ u32(ratio_level)*0x165667b1u ^ u32(orientation)*0x9e3779b9u);
    var count = 0.0;
    for (var k = 0u; k < 3u; k++) {
        let c = bitcast<vec2u>(vertices[k]);
        let seed = grid_seed^glint_hash(c.x*0xd1b54a35u)^glint_hash(c.y*0x94d049bbu);
        count += weights[k]*glint_slope_count(n,p,seed,slope);
    }
    return count;
}

fn glint_distribution(h: vec3f, uv: vec2f, dx: vec2f, dy: vec2f,
                      alpha: f32, density: f32, micro_roughness: f32) -> vec2f {
    let shape = dot(h.xy,h.xy)/(alpha*alpha)+h.z*h.z;
    let relative_d = 1.0/(shape*shape);
    let peak = 1.0/(GLINT_PI*alpha*alpha);
    let d = peak*relative_d;
    let area = max(abs(dx.x*dy.y-dx.y*dy.x),exp2(-40.0));
    let n = max(1.0,area*density);
    let reflectivity = micro_roughness*micro_roughness;
    let fade = smoothstep(12.0,64.0,n*reflectivity);
    if fade >= 1.0 { return vec2f(d,fade); }

    // Eigenvalues of J*J^T, with the minor axis recovered via the
    // determinant. This remains stable when the footprint is very thin.
    let xx = dot(vec2f(dx.x,dy.x),vec2f(dx.x,dy.x));
    let yy = dot(vec2f(dx.y,dy.y),vec2f(dx.y,dy.y));
    let xy = dx.x*dx.y+dy.x*dy.y;
    let major2 = 0.5*(xx+yy+length(vec2f(xx-yy,2.0*xy)));
    let anisotropy = clamp(log2(max(major2/area,1.0)),0.0,6.0);
    let phi = 0.5*atan2(2.0*xy,select(xx-yy,1.0,xx==yy && xy==0.0));
    let orientation = fract(phi/GLINT_PI);
    let log_area = log2(area);
    let level = floor(log_area);
    let a = area/exp2(level)-1.0; // interpolate area in linear units per Eq. 10
    let r = fract(anisotropy);
    let slope = h.xy/(max(h.z,0.002)*micro_roughness);
    let p = reflectivity*relative_d;
    var count = 0.0;
    for (var s = 0u; s < 2u; s++) {
        let spatial = select(1.0-a,a,s==1u);
        for (var j = 0u; j < 2u; j++) {
            let ratio_level = floor(anisotropy)+f32(j);
            let trials = n*spatial*select(1.0-r,r,j==1u);
            if trials <= 0.0 { continue; }
            // At r=1 all orientations collapse onto the same isotropic grid.
            let bins = exp2(ratio_level);
            let angle_index = orientation*bins;
            let angle_cell = floor(angle_index);
            let blend = fract(angle_index);
            if ratio_level == 0.0 {
                count += glint_grid(uv,trials,p,slope,level+f32(s),ratio_level,0.0,1.0);
            } else {
                let next = (angle_cell+1.0)%bins;
                count += glint_grid(uv,trials*(1.0-blend),p,slope,level+f32(s),ratio_level,angle_cell,bins);
                count += glint_grid(uv,trials*blend,p,slope,level+f32(s),ratio_level,next,bins);
            }
        }
    }
    return vec2f(mix(peak*count/(n*reflectivity),d,fade),fade);
}

fn glint_smith(w: vec3f, alpha: f32) -> f32 {
    return length(vec3f(alpha*w.xy,w.z));
}

// The packed DFG contains only nonnegative, finite binary16 values.
// Decode subnormals without requiring SHADER_FLOAT16_IN_FLOAT32.
fn glint_from_half(h: u32) -> f32 {
    if h < 0x400u { return f32(h) * (1.0 / 16777216.0); }
    return bitcast<f32>((h << 13u) + 0x38000000u);
}

fn glint_unpack_half2(word: u32) -> vec2f {
    return vec2f(glint_from_half(word & 0xffffu), glint_from_half(word >> 16u));
}

// Isotropic Smith GGX (F0, F90), packed low half first, rows by roughness.
const GLINT_ISO_DFG_PACKED = array<u32, 441>(
    0x3bff1018u, 0x3bff111eu, 0x3bf61d1cu, 0x3bde244au, 0x3baf290au, 0x3b652cd9u, 0x3afa3018u, 0x3a6d324cu,
    0x39bf3481u, 0x38f63614u, 0x381a37cbu, 0x367138c8u, 0x34bd39a1u, 0x326d3a65u, 0x2fd63b05u, 0x2c223b7cu,
    0x27163bc7u, 0x20613beeu, 0x15fd3bfdu, 0x03de3c00u, 0x00003c00u, 0x3ba22693u, 0x3b992679u, 0x3aff2482u,
    0x3b75257fu, 0x3b982952u, 0x3b5e2cecu, 0x3af7301du, 0x3a6b324fu, 0x39be3482u, 0x38f63614u, 0x381a37cbu,
    0x367138c8u, 0x34bd39a1u, 0x326d3a65u, 0x2fd63b05u, 0x2c223b7cu, 0x27163bc7u, 0x20613beeu, 0x15fd3bfdu,
    0x03df3c00u, 0x00003c00u, 0x3ba22693u, 0x3b992679u, 0x3aff2482u, 0x3b75257fu, 0x3b982952u, 0x3b5e2cecu,
    0x3af7301du, 0x3a6b324fu, 0x39be3482u, 0x38f63614u, 0x381a37cbu, 0x367138c8u, 0x34bd39a1u, 0x326d3a65u,
    0x2fd63b05u, 0x2c223b7cu, 0x27163bc7u, 0x20613beeu, 0x15fd3bfdu, 0x03df3c00u, 0x00003c00u, 0x3b622c8cu,
    0x3b5f2c87u, 0x3b112be7u, 0x3abb2a7au, 0x3af52b3bu, 0x3b1a2d70u, 0x3adc3044u, 0x3a5f3267u, 0x39b8348au,
    0x38f23619u, 0x381837ceu, 0x366e38c8u, 0x34bc39a2u, 0x326d3a65u, 0x2fd63b05u, 0x2c233b7cu, 0x27173bc7u,
    0x20633beeu, 0x16013bfdu, 0x03e63c00u, 0x00003c00u, 0x3ae3305fu, 0x3ae2305du, 0x3ac33024u, 0x3a802f5cu,
    0x3a4e2ea6u, 0x3a632f45u, 0x3a6d30cfu, 0x3a2732bcu, 0x399b34a4u, 0x38e23628u, 0x381037d7u, 0x366638cau,
    0x34b839a2u, 0x32693a65u, 0x2fd43b05u, 0x2c233b7bu, 0x271b3bc7u, 0x206c3beeu, 0x16193bfdu, 0x04183c00u,
    0x00013c00u, 0x3a3f32f8u, 0x3a3f32f7u, 0x3a3232cdu, 0x3a10326bu, 0x39dd31e7u, 0x39b931a6u, 0x39b33223u,
    0x399d338cu, 0x394834e3u, 0x38b4364eu, 0x37ed37ecu, 0x364a38cfu, 0x34ab39a4u, 0x325f3a64u, 0x2fcf3b03u,
    0x2c253b79u, 0x272a3bc5u, 0x207b3bedu, 0x16453bfcu, 0x046d3bffu, 0x00033bffu, 0x398634f0u, 0x398634f0u,
    0x398034e1u, 0x396e34bcu, 0x394e3481u, 0x39263447u, 0x3903343du, 0x38e73496u, 0x38b63564u, 0x3853369au,
    0x3779380au, 0x360b38d9u, 0x348b39a6u, 0x32433a63u, 0x2fbf3b00u, 0x2c263b76u, 0x27413bc2u, 0x20a03bebu,
    0x16c23bfbu, 0x061a3bffu, 0x000a3bfeu, 0x38c63672u, 0x38c63672u, 0x38c23668u, 0x38b7364du, 0x38a33620u,
    0x388535e8u, 0x386035bfu, 0x383835cfu, 0x380a3640u, 0x378b371eu, 0x36b4382du, 0x359438e7u, 0x344b39a8u,
    0x32093a5du, 0x2f973af8u, 0x2c233b6du, 0x27603bbbu, 0x20d73be5u, 0x17953bf7u, 0x08003bfbu, 0x00173bfcu,
    0x380937edu, 0x380937ecu, 0x380637e5u, 0x37ff37d1u, 0x37e337b0u, 0x37b63782u, 0x37783754u, 0x372b3741u,
    0x36ce376au, 0x365937ecu, 0x35bb3867u, 0x34e538feu, 0x33c339a9u, 0x319d3a52u, 0x2f413ae7u, 0x2c103b5cu,
    0x27793bacu, 0x21243bd9u, 0x185f3beeu, 0x0a1c3bf5u, 0x00343bf7u, 0x36b238a6u, 0x36b238a6u, 0x36ae38a3u,
    0x36a3389cu, 0x368f388fu, 0x366c387du, 0x363a3869u, 0x35f73859u, 0x35a33859u, 0x353c3876u, 0x34bc38bbu,
    0x341a3926u, 0x32ad39aeu, 0x30fd3a42u, 0x2ead3acdu, 0x2bc33b3fu, 0x27773b92u, 0x21763bc4u, 0x19223bddu,
    0x0c7a3be8u, 0x00613becu, 0x35783943u, 0x35783943u, 0x35753941u, 0x356c393bu, 0x355b3930u, 0x353f3922u,
    0x35163910u, 0x34de38ffu, 0x349638f6u, 0x343d38fdu, 0x33a7391eu, 0x32a9395fu, 0x318139bfu, 0x30393a32u,
    0x2ddd3aa9u, 0x2b1d3b14u, 0x27373b68u, 0x21a93ba1u, 0x19f93bc0u, 0x0e5b3bd1u, 0x00a73bd9u, 0x346a39cbu,
    0x346a39cbu, 0x346739c8u, 0x345f39c2u, 0x345139b9u, 0x343939acu, 0x3417399cu, 0x33d0398au, 0x3358397cu,
    0x32c53976u, 0x32153980u, 0x314b39a0u, 0x306739d9u, 0x2edf3a28u, 0x2ce93a83u, 0x2a383adfu, 0x26ab3b2eu,
    0x21a43b6au, 0x1aa73b91u, 0x103e3ba9u, 0x01063bb8u, 0x33113a3bu, 0x33113a3bu, 0x330c3a38u, 0x32fe3a33u,
    0x32e53a29u, 0x32bc3a1cu, 0x32823a0bu, 0x323339f9u, 0x31cf39e7u, 0x315539d9u, 0x30c639d4u, 0x302439dcu,
    0x2ee539f6u, 0x2d6e3a23u, 0x2beb3a5eu, 0x29303aa2u, 0x25db3ae5u, 0x21543b1fu, 0x1aff3b4bu, 0x11373b6bu,
    0x017d3b82u, 0x31a33a97u, 0x31a33a97u, 0x319e3a93u, 0x31923a8du, 0x317b3a82u, 0x31583a73u, 0x31263a61u,
    0x30e33a4cu, 0x308f3a37u, 0x302b3a22u, 0x2f6d3a12u, 0x2e6b3a0au, 0x2d553a0cu, 0x2c363a1du, 0x2a353a3bu,
    0x282b3a64u, 0x24e63a93u, 0x20c13ac2u, 0x1ade3aedu, 0x11e13b11u, 0x02003b2eu, 0x30813adfu, 0x30813adfu,
    0x307c3adbu, 0x30713ad3u, 0x305d3ac7u, 0x303e3ab5u, 0x30123aa0u, 0x2fb13a87u, 0x2f243a6du, 0x2e7d3a52u,
    0x2dbf3a38u, 0x2cf03a23u, 0x2c163a14u, 0x2a713a0eu, 0x28c73a13u, 0x26823a22u, 0x23e23a3au, 0x20063a58u,
    0x1a4c3a78u, 0x12183a99u, 0x027f3ab8u, 0x2f3e3b18u, 0x2f3d3b17u, 0x2f343b13u, 0x2f203b09u, 0x2efa3afau,
    0x2ec23ae5u, 0x2e753acbu, 0x2e123aaeu, 0x2d9a3a8du, 0x2d0d3a6au, 0x2c723a48u, 0x2b943a27u, 0x2a3c3a0au,
    0x28e539f2u, 0x274239e2u, 0x24fb39d9u, 0x222739dau, 0x1e8539e2u, 0x197039f2u, 0x11d63a06u, 0x02e23a1fu,
    0x2de23b43u, 0x2de23b43u, 0x2dd93b3du, 0x2dc53b32u, 0x2da23b1fu, 0x2d6e3b06u, 0x2d2a3ae7u, 0x2cd23ac3u,
    0x2c6a3a9au, 0x2be73a6fu, 0x2ae33a43u, 0x29d33a17u, 0x28c039edu, 0x276939c6u, 0x257939a4u, 0x23863987u,
    0x20b33972u, 0x1d1b3964u, 0x1878395eu, 0x1138395fu, 0x03183968u, 0x2cda3b64u, 0x2cda3b63u, 0x2cd13b5du,
    0x2cbd3b4fu, 0x2c9c3b39u, 0x2c6b3b1bu, 0x2c2c3af5u, 0x2bba3acau, 0x2b043a99u, 0x2a393a64u, 0x295e3a2eu,
    0x287e39f6u, 0x274139bfu, 0x259b398au, 0x241d3958u, 0x21a3392au, 0x1f113901u, 0x1bcd38deu, 0x171038c2u,
    0x106938adu, 0x031938a1u, 0x2c123b7cu, 0x2c123b7cu, 0x2c093b74u, 0x2bea3b64u, 0x2ba83b4au, 0x2b4b3b26u,
    0x2ad53af9u, 0x2a453ac5u, 0x29a23a8bu, 0x28f03a4cu, 0x28363a0au, 0x26f839c6u, 0x258e3982u, 0x243f393fu,
    0x222b38ffu, 0x203338c1u, 0x1d433888u, 0x19da3853u, 0x156b3824u, 0x0f2037f5u, 0x02ea37afu, 0x2af83b8fu,
    0x2af73b8fu, 0x2ae43b85u, 0x2abb3b72u, 0x2a793b53u, 0x2a1f3b29u, 0x29ae3af5u, 0x29283ab8u, 0x28943a73u,
    0x27ed3a29u, 0x26ab39dbu, 0x2570398au, 0x2447393au, 0x227438eau, 0x20a1389cu, 0x1e3f3851u, 0x1bc8380au,
    0x1856378du, 0x14133711u, 0x0d90369eu, 0x02983636u, 0x2a163b9du, 0x2a153b9cu, 0x2a013b92u, 0x29d63b7bu,
    0x29933b58u, 0x29393b27u, 0x28cb3aeau, 0x284d3aa3u, 0x27883a53u, 0x266d39fdu, 0x255339a3u, 0x24463946u,
    0x229e38e9u, 0x20eb388du, 0x1ef63833u, 0x1ca437bau, 0x19bb3716u, 0x1660367bu, 0x120935eau, 0x0c3d3564u,
    0x023434e9u,
);
const GLINT_ISO_DFG_AVG = array<vec2f, 21>(
    vec2f(0.951427, 0.048541),
    vec2f(0.951430, 0.048532),
    vec2f(0.951430, 0.048532),
    vec2f(0.951476, 0.048452),
    vec2f(0.951565, 0.048142),
    vec2f(0.951315, 0.047366),
    vec2f(0.951270, 0.045863),
    vec2f(0.949875, 0.043441),
    vec2f(0.946598, 0.040044),
    vec2f(0.939953, 0.035842),
    vec2f(0.928475, 0.031119),
    vec2f(0.910224, 0.026254),
    vec2f(0.883649, 0.021572),
    vec2f(0.847740, 0.017335),
    vec2f(0.801964, 0.013673),
    vec2f(0.746888, 0.010633),
    vec2f(0.683918, 0.008188),
    vec2f(0.615479, 0.006268),
    vec2f(0.544496, 0.004785),
    vec2f(0.474057, 0.003655),
    vec2f(0.406927, 0.002798),
);

// Invert the grid only to locate the cell. Interpolate in physical mu and r
// so the directional integral agrees with the tabulated hemisphere average.
fn glint_dfg_row(r: f32) -> vec2f {
    let rough = saturate(r);
    let j = min(floor(20.0 * pow(rough, 2.0 / 3.0)), 19.0);
    let y = vec2f(j, j + 1.0) / 20.0;
    let knots = y * sqrt(y);
    return vec2f(j, saturate((rough - knots.x) / (knots.y - knots.x)));
}

fn glint_iso_dfg(mu: f32, r: f32) -> vec2f {
    let cosine = clamp(mu, 1e-4, 1.0);
    let i = min(floor(20.0 * pow(cosine, 1.0 / 3.0)), 19.0);
    let t = vec2f(i, i + 1.0) / 20.0;
    let knots = max(t * t * t, vec2f(1e-4));
    let w = saturate((cosine - knots.x) / (knots.y - knots.x));
    let row = glint_dfg_row(r);
    let k = 21u * u32(row.x) + u32(i);
    let lo = mix(glint_unpack_half2(GLINT_ISO_DFG_PACKED[k]),
                 glint_unpack_half2(GLINT_ISO_DFG_PACKED[k + 1u]), w);
    let hi = mix(glint_unpack_half2(GLINT_ISO_DFG_PACKED[k + 21u]),
                 glint_unpack_half2(GLINT_ISO_DFG_PACKED[k + 22u]), w);
    return mix(lo, hi, row.y);
}

fn glint_iso_dfg_avg(r: f32) -> vec2f {
    let row = glint_dfg_row(r);
    let j = u32(row.x);
    return mix(GLINT_ISO_DFG_AVG[j], GLINT_ISO_DFG_AVG[j + 1u], row.y);
}

// Retain the original alpha-based entry point for standalone consumers.
fn glint_directional_albedo(v: vec3f, alpha: f32, gv: f32) -> f32 {
    let dfg = glint_iso_dfg(v.z, sqrt(max(0.0, alpha)));
    return saturate(dfg.x + dfg.y);
}

fn eval_glint_ggx(wo: vec3f, wi: vec3f, uv: vec2f, duv_dx: vec2f, duv_dy: vec2f,
                  roughness: f32, glint_log_density: f32, glint_roughness: f32, f0: vec3f) -> vec3f {
    if min(wo.z,wi.z) <= 0.0 { return vec3f(0.0); }
    let h = normalize(wo+wi);
    let r = saturate(roughness);
    let alpha = max(0.001,r*r);
    let density = exp2(clamp(glint_log_density,-20.0,48.0));
    let micro = clamp(glint_roughness,0.004,1.0);
    let d = glint_distribution(h,uv,duv_dx,duv_dy,alpha,density,micro);
    let gv = glint_smith(wo,alpha);
    let visibility = 0.5/(gv*wi.z+glint_smith(wi,alpha)*wo.z);
    let vh = saturate(0.5 * (dot(wo, h) + dot(wi, h)));
    let f = mix(saturate(f0), vec3f(1.0), pow(1.0 - vh, 5.0));
    let spec_ss = f * (visibility * d.x);

    // The spatial fade changes variance only. Kulla–Conty accounts for
    // the same missing single-scatter energy at every footprint.
    let e_v = glint_iso_dfg(wo.z, r);
    let e_l = glint_iso_dfg(wi.z, r);
    let avg = glint_iso_dfg_avg(r);
    let e_o = saturate(e_v.x + e_v.y);
    let e_i = saturate(e_l.x + e_l.y);
    let e_avg = saturate(avg.x + avg.y);
    let lost = 1.0 - e_avg;
    var spec_ms = vec3f(0.0);
    if lost > 1e-6 {
        let f_avg = (vec3f(1.0) + 20.0 * saturate(f0)) * (1.0 / 21.0);
        let f_ms = (f_avg * f_avg * e_avg) / max(vec3f(1.0) - f_avg * lost, vec3f(1e-6));
        spec_ms = f_ms * (((1.0 - e_o) * (1.0 - e_i)) / (GLINT_PI * lost));
    }
    return spec_ss + spec_ms;
}

fn glint_eval(p: GlintParams, wo: vec3f, wi: vec3f, uv: vec2f, footprint_m: f32) -> vec3f {
    let width = abs(footprint_m);
    return eval_glint_ggx(wo,wi,uv,vec2f(width,0),vec2f(0,width),
                          p.roughness,p.glint_log_density,p.glint_roughness,p.f0);
}
