// One quadratic bough, thirteen shoots, six alternating leaves per shoot.
// root_width.w is radius for wood, maximum half-width for blades.
struct CanopyRow { root_width: vec4f, delta: vec4f, bend: vec4f, across: vec4f }
@group(1) @binding(0) var<storage,read_write> Canopy: array<CanopyRow>;
fn grow_hash(i:u32) -> f32 {
    var h = (i+17u)*747796405u+2891336453u;
    h = ((h>>((h>>28u)+4u))^h)*277803737u;
    return f32(((h>>22u)^h)>>8u)/16777216.0;
}
fn on_branch(r:CanopyRow,t:f32) -> vec3f { return r.root_width.xyz+r.delta.xyz*t+r.bend.xyz*(t*(1.0-t)); }
fn bough() -> CanopyRow {
    return CanopyRow(vec4f(-1.28,0.57,-0.16,0.046),vec4f(2.53,-0.085,-0.18,0),
        vec4f(0,0.84,0.20,0),vec4f(0));
}
fn shoot(i:u32) -> CanopyRow {
    let anchor = array<f32,13>(0.035,0.14,0.245,0.33,0.44,0.55,0.66,0.78,0.93,0.11,0.40,0.62,0.88)[i];
    let span = array<vec3f,13>(vec3f(0.41,-0.56,0.24),vec3f(0.54,0.18,-0.28),
        vec3f(0.35,-0.48,0.48),vec3f(-0.13,0.40,0.19),vec3f(0.32,-0.37,0.18),
        vec3f(0.51,0.36,-0.29),vec3f(0.43,-0.45,0.32),vec3f(0.48,0.31,0.21),
        vec3f(-0.07,-0.53,0.28),vec3f(0.50,-0.36,-0.47),vec3f(0.33,0.03,-0.48),
        vec3f(0.50,-0.30,-0.46),vec3f(0.42,-0.12,-0.54))[i];
    return CanopyRow(vec4f(on_branch(bough(),anchor),0.014),vec4f(span,0),
        vec4f(-0.062,0.12,0.072,0),vec4f(0));
}
@compute @workgroup_size(32)
fn grow(@builtin(global_invocation_id) gid:vec3u) {
    let id=gid.x;
    if id>=arrayLength(&Canopy) { return; }
    if id==0u { Canopy[id]=bough(); return; }
    if id<=13u { Canopy[id]=shoot(id-1u); return; }
    let leaf=id-14u;
    let twig=shoot(leaf/6u);
    let order=leaf%6u;
    let t=0.15+0.16*f32(order);
    let root=on_branch(twig,t);
    let side=select(-1.0,1.0,order%2u==0u);
    let heading=normalize(twig.delta.xy);
    let perpendicular=vec2f(-heading.y,heading.x);
    let seed=leaf+10u;
    let youth=grow_hash(seed);
    var dir=normalize(vec3f(heading*(0.55+0.35*youth)+perpendicular*side*(0.46+0.56*grow_hash(seed+70u)),
        (grow_hash(seed+80u)-0.30)*0.85));
    var len=(0.24+0.23*grow_hash(seed+30u))*mix(1.04,0.76,t*t);
    var width=len*(0.145+0.099*youth);
    var roll=(grow_hash(seed+40u)-0.5)*2.68;
    let underside=select(1.0,-1.0,grow_hash(seed+60u)<0.27);
    if leaf==17u {
        dir=normalize(vec3f(0.78,-0.68,0.14)); len=0.73; width=0.152; roll=-0.32;
    }
    let wanted=vec3f(sin(roll),0.42,cos(roll))*select(underside,1.0,leaf==17u);
    let across=normalize(cross(dir,wanted));
    let bend=vec3f(0.085*side,0.14+0.24*youth,0.15-0.15*youth);
    Canopy[id]=CanopyRow(vec4f(root,width),vec4f(dir*len,youth),vec4f(bend,0.16+0.55*youth),
        vec4f(across,side));
}
