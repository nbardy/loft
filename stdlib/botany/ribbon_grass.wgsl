// Submerged rosettes and fans, +Y up, metres and seconds. Triangle lists
// are two sided. span is a bound on the arc length of a single blade.
// Supply an upward-facing bed normal and a positive span. The mean current
// is (-.039,0,.156) m/s. Roots, tissue coordinates, age and colour stay
// fixed as t advances.
const ribbon_grass_vertices = 4608u;
struct RibbonGrassVertex {
    p: vec3f, n: vec3f, uv: vec2f, age: f32, tone: f32,
}
struct RibbonGrassLeaf {
    albedo: vec3f, transmission: vec3f, rough: f32, vein: f32,
    slope: vec2f, // optional relief in the increasing u and v directions
}

const rg_up = vec3f(0,1,0);
const rg_downstream = vec3f(-.242535625,0,.9701425);
const rg_crossflow = vec3f(.9701425,0,.242535625);

fn rg_random(seed: u32) -> f32 {
    var a = seed*747796405u+2891336453u;
    a = ((a>>((a>>28u)+4u))^a)*277803737u;
    return f32(((a>>22u)^a)>>8u)/16777216.;
}

struct rg_Section { p: vec3f, across: vec3f }

// The shortest rotation taking the bed normal to the tangent carries
// the transverse axis too. The support constraint keeps the pole behind
// the bed. No world-up cross product to flip on an upright blade.
fn rg_section(centre: vec3f, d: vec3f, bed: vec3f, side: vec3f,
              u: f32, s: f32, radius: f32, roll: f32,
              age: f32, tone: f32, broad: bool) -> rg_Section {
    let axis = side-(bed+d)*(dot(side,d)/(1.+dot(bed,d)));
    let b = axis*cos(roll)+cross(axis,d)*sin(roll);
    let top = cross(b,d);
    let a = abs(u);
    var half_width = radius*(.41+.59*smoothstep(0.,.18,s))*(1.-.974*s*s*s*s);
    var fold = .23+.22*(1.-s);
    var pleat = 0.;
    var curl = .044;
    if broad {
        // A narrow petiole opens into a corrugated lamina. The cubic
        // lifts the first pair of columns and sinks the second pair.
        let open = smoothstep(.136,.471,s);
        let wave = sin((19.2+5.8*age)*s+5.2*tone+1.36*sign(u));
        let notch = 1.-smoothstep(.003,.087,abs(s-.46-.37*tone));
        let loss = .28*age*age*notch*f32((u>0.)==(tone>.51));
        half_width = radius*(.046+.954*open)*(1.-.983*s*s*s)
                     *(1.+open*(.081*wave-loss));
        fold = .43-.206*open;
        pleat = (1.2+.66*tone)*open;
        curl = (.064+.153*wave)*open;
    }
    let h = a*(fold+pleat*(1.-a)*(.5-a)+a*curl);
    let slope = sign(u)*(fold+pleat*(.5-3.*a*(1.-a))+2.*a*curl);
    return rg_Section(centre+half_width*(u*b+h*top),b+slope*top);
}

// Eight broad blades with six cells across, or three overlapping fans of
// eight narrow blades with two cells across. Both have 16 equal links.
fn ribbon_grass_vertex(i: u32, seed: u32, root: vec3f, n: vec3f, span: f32,
                       t: f32, broad: bool) -> RibbonGrassVertex {
    let cols = select(2u,6u,broad);
    let blade = i/(96u*cols);
    let cell = i/6u;
    let k = i%6u;
    let col = cell%cols+u32(k==1u || k==2u || k==4u);
    let row = (cell/cols)%16u+u32(k==2u || k>=4u);
    let uv = vec2f(f32(col)/f32(cols),f32(row)/16.);
    let key = seed+3917u*(blade+1u);
    let age = (f32(blade%8u)+.09+.819*rg_random(key))/8.;
    let tone = .44*rg_random(seed+29u)+.56*rg_random(key+1u);
    let arc = span*(.68+.31*rg_random(key+2u))*(.71+.29*smoothstep(0.,.38,age));
    let breadth = rg_random(key+3u);
    let radius = arc*select(.008+.009*breadth,.127+.053*breadth,broad);
    let fan = f32(blade/8u)-1.;
    let bearing = select(.59*fan+3.14159265*f32(blade%2u),2.39996323*f32(blade),broad);
    let az = 6.28318531*rg_random(seed+41u)+bearing+.388*(rg_random(key+4u)-.5);
    let ray = vec3f(cos(az),0,sin(az));
    let bed = normalize(n);
    let spoke = ray-(bed+rg_up)*(dot(ray,bed)/(1.+bed.y));
    let side = cross(spoke,bed);
    let foot = select(span*(.022*age*spoke+.009*fan*side),.021*span*age*spoke,broad);
    var centre = select(foot,vec3f(0),blade==0u);
    let spread = age*(.61+.47*rg_random(key+5u))*select(.81,1.,broad);
    let launch = bed*(1.-.42*age)+.26*rg_up+(.08+spread)*spoke;
    let tip = rg_up*(.92-.34*age)+ray*(.06+.84*spread);
    let bow = age*select(.63,1.,broad)*(.29*spoke-.31*rg_up);
    let lift = normalize(bed+rg_up);
    let twist = (rg_random(key+6u)-.5)*select(3.86,2.07,broad);
    let roll = .52*(rg_random(key+7u)-.5)+select(1.048,0.,broad);
    let drag = .34+.41*rg_random(key+8u)+select(.18,0.,broad);
    // Eddies travel with the mean flow. A downstream blade responds
    // later. Tissue along one blade trails its base by 2.5 radians/m.
    let phase = 1.17*t-7.276*dot(root,rg_downstream)+1.31*dot(root,rg_crossflow)
                +.57*(rg_random(key+9u)-.5);
    let surge = .084*sin(.693*t-4.31*dot(root,rg_downstream)-2.96*dot(root,rg_crossflow));
    let lag = arc*(2.5/16.);
    let rot = mat2x2f(cos(lag),-sin(lag),sin(lag),cos(lag));
    var eddy = vec2f(cos(phase),sin(phase));
    var before = vec3f(0.);
    var after = vec3f(0.);
    var here: rg_Section;
    // Integrate unit chords. Under changing drag the midrib cannot
    // stretch, and no time-dependent term reaches the root or first link.
    // Only the requested section and its neighbours need full geometry.
    for (var j=0u; j<=min(row+1u,16u); j++) {
        let s = f32(j)/16.;
        let flow = rg_downstream*(drag+surge+.206*eddy.y)
                   +rg_crossflow*(.19*eddy.x+.149*eddy.y*eddy.x);
        var dir = mix(launch,tip,s)+4.*s*(1.-s)*bow+s*flow;
        dir += lift*max(.26-dot(dir,lift),0.);
        dir += bed*max(.048-dot(dir,bed),0.);
        let d = normalize(dir);
        if j+1u>=row {
            let angle = roll+s*(twist+.325*eddy.y);
            let cut = rg_section(centre,d,bed,side,2.*uv.x-1.,s,radius,angle,age,tone,broad);
            if j==row { here = cut; }
            if j==max(1u,row)-1u { before = cut.p; }
            if j==min(16u,row+1u) { after = cut.p; }
        }
        centre += (arc/16.)*d;
        eddy = rot*eddy;
    }
    let normal = normalize(cross(here.across,after-before));
    return RibbonGrassVertex(root+here.p,normal,uv,age,tone);
}

// Integrate the triangular cross section over one pixel. Return coverage
// and the slope for a ridge whose rise equals its half width. The slope
// is the difference of the two endpoint heights divided by the footprint.
fn rg_ridge(x: f32, r: f32, pixel: f32, periodic: bool) -> vec2f {
    let w = clamp(pixel,.001,select(2.,1.,periodic));
    let v = x+vec2f(-.5,.5)*w;
    let k = select(vec2f(0),floor(v+.5),periodic);
    let q = clamp((v-k)/r,vec2f(-1),vec2f(1));
    let area = k+q*(1.-.5*abs(q));
    return vec2f(saturate((r/w)*(area.y-area.x)),(r/w)*(abs(q.x)-abs(q.y)));
}

// Chlorotic islands in tissue space. Filter the two scales independently.
fn rg_stain(uv: vec2f, du: vec2f, cells: vec2f, seed: u32) -> f32 {
    let fw = du*cells;
    let retain = 1.-smoothstep(.29,1.11,max(fw.x,fw.y));
    if retain<=0. { return 0.; }
    let p = uv*cells;
    let ij = vec2u(floor(p));
    let h = seed+ij.x*359u+ij.y*7901u;
    let a = smoothstep(vec2f(0),vec2f(1),fract(p));
    let v0 = mix(rg_random(h),rg_random(h+359u),a.x);
    let v1 = mix(rg_random(h+7901u),rg_random(h+8260u),a.x);
    return retain*(mix(v0,v1,a.y)-.5);
}

// Pass fwidth(uv) as du. For a view-facing normal and unit UV axes
// shade normalize(N-U*slope.x-V*slope.y). Both faces have raised ribs.
// Coefficients are linear. Apply the water path outside this material.
fn ribbon_grass_leaf(uv: vec2f, age: f32, tone: f32, du: vec2f,
                     underside: bool, broad: bool) -> RibbonGrassLeaf {
    let x = 2.*uv.x-1.;
    let a = abs(x);
    let s = uv.y;
    let key = 443u*u32(round(255.*tone))+967u*u32(round(255.*age));
    let shape = select(vec2f(1.4,14.),vec2f(4.2,11.),broad);
    let blot = rg_stain(uv,du,shape,key);
    let speck = rg_stain(uv,du,shape*vec2f(3.51,5.34),key+57u);
    let blade = select(1.,smoothstep(.142,.369,s),broad);
    let radius = select(.216-.07*s,.074-.047*s,broad);
    let mid = rg_ridge(x,radius,2.*du.x,false);
    var veins: vec3f;
    if broad {
        // Alternate left and right secondary veins, sweeping towards
        // the apex. Finer strands turn across them near the margin.
        let count = 9.7+4.3*tone;
        let phase = count*(s-a*(.256-.096*a))+.15*sign(x)+.133*sin(13.*s+tone);
        let grad = vec2f(2.*count*sign(x)*(.192*a-.256),count+1.729*cos(13.*s+tone));
        let lateral = rg_ridge(phase,.099-.053*a,dot(abs(grad),du),true);
        let mesh = rg_ridge(9.5*x-3.7*s+.14*sin(35.*s),.052,19.*du.x+8.6*du.y,true);
        let band_normal = normalize(grad*vec2f(3.86,1.));
        let network = vec3f(lateral.x,.138*lateral.y*band_normal)
                      +vec3f(.33*mesh.x,.049*mesh.y,0.);
        veins = network*(.73-.28*a)*smoothstep(.016,.08,a);
    } else {
        let lines = 3.3+2.1*tone;
        let fibre = rg_ridge(lines*x,.17,2.*lines*du.x,true);
        veins = vec3f(.49*fibre.x,.083*fibre.y,0.);
    }
    let rib = vec3f(mid.x,.19*mid.y,0.)+(1.-mid.x)*veins;
    let vein = mix(1.,saturate(rib.x),blade);
    let slope = rib.yz*blade*select(1.,1.25,underside);
    let young = 1.-smoothstep(.08,.65,age);
    let worn = smoothstep(.54,.91,age);
    let ragged = smoothstep(.817,1.,a)+.85*smoothstep(.84,1.,s);
    let spot = smoothstep(.216,.395,speck+.382*blot+.119*worn+.052*ragged);
    let rust = saturate((.31+.69*age)*spot+.43*worn*ragged)*blade;
    let dark = select(vec3f(.064,.164,.016),vec3f(.019,.084,.026),broad);
    let light = select(vec3f(.201,.347,.037),vec3f(.087,.209,.058),broad);
    let green = mix(dark,light,saturate(.61*tone+.53*young+.13*s));
    let lamina = green*(.834+.282*s+.45*blot+.283*speck);
    let sap = select(vec3f(.288,.382,.084),vec3f(.194,.277,.095),broad);
    let pigment = mix(lamina,sap,.64*vein);
    let side = mix(pigment,vec3f(.202,.293,.116),.172*f32(underside));
    let stain = mix(vec3f(.249,.134,.031),vec3f(.069,.024,.008),spot);
    let albedo = mix(side,stain,rust);

    // Effective absorbing path in mm. A shared vascular bundle thickens
    // the path on both sides, with reciprocal transmission underwater.
    let mm = select(.167,.229,broad)+.052*age+.038*blot+.241*vein+.174*rust;
    let sigma = mix(vec3f(5.87,2.92,9.74),vec3f(4.16,6.62,10.7),rust);
    let transmission = .497*exp(-sigma*mm);
    let rough = .382+.117*age+.131*rust+.028*f32(underside)+.057*blot;
    return RibbonGrassLeaf(albedo,transmission,rough,vein,slope);
}
