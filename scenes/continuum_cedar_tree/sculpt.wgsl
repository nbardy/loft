const BOLE = 1u;
const BRANCH = 2u;
const STUMP = 3u;
const SOIL = 4u;
const FLOOR = 5u;
const HIT_M = .00012;
const BRANCH_START = vec3f(.29,1.78,.11);
const BRANCH_AXIS = vec3f(.77959269,.42343940,.46193147);
const BRANCH_END = .958;
const STUMP_ORIGIN = vec3f(-1.39,.032,.32);
const STUMP_AXIS = vec3f(-.11902013,.99183442,.04562276);
const STUMP_END = .53;

struct StemSite {
    side: f32, cap: f32, top: f32, xy: vec2f, v: f32, chart_radius: f32, frame: mat3x3f,
}

fn cylinder_frame(axis: vec3f) -> mat3x3f {
    let side = normalize(cross(axis,vec3f(0,0,1)));
    return mat3x3f(side,axis,cross(side,axis));
}

fn bole_center(y: f32) -> vec2f {
    return vec2f(.085*sin(.98*y)-.026*y,.062*sin(.82*y+.4)-.024);
}

fn root_fin(n: vec2f,dir: vec2f,y: f32,height: f32,reach: f32) -> f32 {
    let taper = saturate(1.-y/height);
    let edge = saturate((dot(n,dir)-.45)/.55);
    return reach*taper*taper*edge*edge*edge*edge;
}

fn bole_site(p: vec3f) -> StemSite {
    let y = p.y;
    let xy = p.xz-bole_center(y);
    let r = length(xy);
    let n = select(vec2f(0,1),xy/max(r,1e-6),r>1e-6);
    let a = atan2(n.x,n.y);
    // Root fins carry unequal reaches and heights through the collar. The
    // continuously narrowing bole keeps its slow lean above the root flare.
    let roots = max(max(root_fin(n,vec2f(.398,.917),y,1.17,.50),
                        root_fin(n,vec2f(-.788,.616),y,1.31,.66)),
                    max(root_fin(n,vec2f(.962,-.274),y,.87,.61),
                        max(root_fin(n,vec2f(-.673,-.740),y,.95,.42),
                            root_fin(n,vec2f(.235,-.972),y,1.05,.49))));
    let radius = .704-.061*clamp(y,0.,4.75)+.16*(1.-smoothstep(0.,1.27,y))
        +.038*sin(3.*a-.69*y)+.016*sin(7.*a+1.07*y)+roots;
    // Interior angular variation is immaterial to the zero set and steps.
    // Blend to a radial core to give the axis a continuous extension.
    let radius_safe = mix(.36,radius,smoothstep(.055,.36,r));
    return StemSite(r-radius_safe,max(y-4.75,-y-.24),y-4.75,xy,y,CHART_RADII[0],
        mat3x3f(vec3f(1,0,0),vec3f(0,1,0),vec3f(0,0,1)));
}

fn limb_site(p: vec3f,id: u32) -> StemSite {
    let stump = id==STUMP;
    let basis = cylinder_frame(select(BRANCH_AXIS,STUMP_AXIS,stump));
    let q = transpose(basis)*(p-select(BRANCH_START,STUMP_ORIGIN,stump));
    let len = select(BRANCH_END,STUMP_END,stump);
    let t = saturate(q.y/len);
    let xy = q.xz-select(vec2f(.072,-.019),vec2f(.029,-.013),stump)*t*t;
    let r = length(xy);
    let n = select(vec2f(0,1),xy/max(r,1e-6),r>1e-6);
    let a = atan2(n.x,n.y);
    let r_base = select(.295-.092*t,.327-.057*t,stump);
    let collar = select(.033,.097,stump)*(1.-smoothstep(0.,select(.72,.69,stump),t));
    let radius = r_base+collar+.009*sin(3.*a+.8*t)+.006*sin(5.*a-1.4*t);
    let radius_safe = mix(.10,radius,smoothstep(.025,.10,r));
    // A plane across the actual branch axis cuts both wood and bark.
    return StemSite(r-radius_safe,max(q.y-len,-q.y-select(.20,.29,stump)),q.y-len,xy,q.y,
        CHART_RADII[id-1u],basis);
}

fn stem_uv(site: StemSite) -> vec2f {
    let xy = select(vec2f(0,1),site.xy,dot(site.xy,site.xy)>1e-12);
    return vec2f(site.chart_radius*atan2(xy.x,xy.y),site.v);
}

fn carved_side(site: StemSite,id: u32,carve: bool) -> f32 {
    // Cuts can move a surface inward by at most 38 mm. Keep the central
    // core and far air cheap, while evaluating around the entire CSG collar.
    if !carve || site.side < -.044 || site.side > .19 { return site.side; }
    let limb_gain = select(.69,1.,id==BOLE);
    return site.side+limb_gain*cedar_cut(stem_uv(site),TURN*site.chart_radius,site.side,id);
}

fn join_wood(a: f32,b: f32) -> f32 {
    let h = max(.17-abs(a-b),0.);
    return min(a,b)-h*h/(4.*.17);
}

fn soil_distance(p: vec3f) -> f32 {
    // Layered duff has a broad irregular lip, rounded into a shallow bed.
    let xz = p.xz-vec2f(-.055,.044);
    let q = xz*vec2f(.476,.748);
    let edge = (length(q)-1.)*1.23+.029*sin(5.7*p.x+3.9*p.z)+.022*sin(8.1*p.z-2.4*p.x);
    let hill = .061*sin(1.57*p.x+.7)*cos(2.53*p.z-.14)
        +.027*sin(6.3*p.x+3.8*p.z)*sin(5.2*p.z-1.6*p.x)
        +.011*sin(17.5*p.x+9.1*p.z)*cos(13.7*p.z-8.1*p.x);
    let height = p.y-.026-hill+.046*smoothstep(.62,1.02,length(q));
    let cross_section = vec2f(edge,max(height,-p.y-.222))+.064;
    return length(max(cross_section,vec2f(0)))+min(max(cross_section.x,cross_section.y),0.)-.064;
}

struct SceneField { value: f32, step_m: f32, id: u32 }

fn scene_field(p: vec3f,carve: bool) -> SceneField {
    let a = bole_site(p);
    let b = limb_site(p,BRANCH);
    let c = limb_site(p,STUMP);
    let bole = max(a.cap,carved_side(a,BOLE,carve));
    let branch = max(b.cap,carved_side(b,BRANCH,carve));
    let stump = max(c.cap,carved_side(c,STUMP,carve));
    let tree = join_wood(bole,branch);
    let soil = soil_distance(p);
    let wood = min(tree,stump);
    let value = min(wood,soil);
    var id = select(BRANCH,BOLE,bole<=branch);
    if stump<tree { id=STUMP; }
    if soil<wood { id=SOIL; }

    // For the active shell, |dB/dr|=1 and |dB/da|<2.40 m including
    // the widest root. The core extension is bounded by 9.0, including
    // the radial blend and the living-axis drift. Branch/stump and the
    // smooth union stay inside this bound. Cut-lane x slope is <=2.60
    // times .128/pitch (<=1 on these stems), and y drift is <.77.
    // The Cut's .30 shear in side adds at most .78|grad B|; combining
    // the periodic angle chart (r>=.30 in all active cuts except limbs,
    // r>=.105 there) gives a padded 25 m/m bound. Above the roots and
    // inside the active shell the tighter bound is restricted to y>1.35.
    let base_tree = join_wood(max(a.cap,a.side),max(b.cap,b.side));
    let base_stump = max(c.cap,c.side);
    let generic_tree = max(base_tree/9.,tree/select(9.,25.,carve));
    let generic_stump = max(base_stump/9.,stump/select(9.,25.,carve));
    let r_bole = length(a.xy);
    let r_branch = length(b.xy);
    let r_stump = length(c.xy);
    // These local bounds omit the steep interior core extension. Restrict
    // each step to its valid region. The .84 factor covers axial centre
    // motion (maximum transverse Jacobian norm <= 1.19).
    let flank = .84*max(0.,min(r_bole-.46,r_branch-.11));
    let stump_shell = .84*max(0.,r_stump-.12);
    let side_tree = min(flank,max(base_tree/4.7,tree/select(4.7,13.4,carve)));
    let upper_tree = min(max(0.,p.y-1.35),max(base_tree/4.1,tree/select(4.1,13.8,carve)));
    let side_stump = min(stump_shell,max(base_stump/1.6,stump/select(1.6,11.,carve)));
    let step_wood = min(max(generic_tree,max(side_tree,upper_tree)),max(generic_stump,side_stump));
    return SceneField(value,min(step_wood,soil/1.9),id);
}

fn scene_value(p: vec3f,carve: bool,id: u32) -> f32 {
    if id==SOIL { return soil_distance(p); }
    if id==STUMP {
        let c = limb_site(p,STUMP);
        return max(c.cap,carved_side(c,STUMP,carve));
    }
    let a = bole_site(p);
    let b = limb_site(p,BRANCH);
    return join_wood(max(a.cap,carved_side(a,BOLE,carve)),
                     max(b.cap,carved_side(b,BRANCH,carve)));
}

fn scene_normal(p: vec3f,carve: bool,id: u32) -> vec3f {
    let e = vec2f(.00028,0);
    let g = vec3f(
        scene_value(p+e.xyy,carve,id)-scene_value(p-e.xyy,carve,id),
        scene_value(p+e.yxy,carve,id)-scene_value(p-e.yxy,carve,id),
        scene_value(p+e.yyx,carve,id)-scene_value(p-e.yyx,carve,id));
    return normalize(g);
}
